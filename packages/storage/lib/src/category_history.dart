import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';

/// Changes kept in the history; older ones are deleted.
const categoryHistoryKept = 50;

/// One category choice made by hand, as the history lists it.
class CategoryChange {
  const CategoryChange({
    required this.id,
    required this.at,
    required this.action,
    required this.categoryId,
    required this.remembered,
    required this.lineCount,
    required this.label,
    required this.amount,
    required this.date,
    required this.currency,
    required this.previousCategoryId,
    required this.lineCategoryId,
  });

  final int id;
  final DateTime at;

  /// `set` (a category picked) or `confirm` (the suggestion accepted).
  final String action;

  /// The category picked (null for `confirm`).
  final String? categoryId;

  /// "Always use this category for …" was ticked.
  final bool remembered;

  /// Transactions it changed.
  final int lineCount;

  /// Merchant name, else the description, of its first transaction.
  final String label;

  /// Amount (cents), date and currency of its first transaction.
  final int amount;
  final DateTime date;
  final String currency;

  /// Category of its first transaction before the change.
  final String? previousCategoryId;

  /// Category of its first transaction after the change (what was accepted).
  final String? lineCategoryId;

  bool get isConfirm => action == 'confirm';
}

typedef _State = ({String? categoryId, String confidence, bool needsReview});

/// Runs [write] (a hand-made category change of the transactions [txnIds])
/// and records what it changed, inside one database transaction: each line's
/// category, confidence, review state and splits before, and the category and
/// confidence after. Lines [write] left as they were are not recorded; nothing
/// is recorded when it changed nothing. [merchantId]: the merchant whose
/// remembered category [write] sets to [categoryId].
Future<T> recordCategoryChange<T>(
  ExpenseDatabase db, {
  required String action,
  required List<String> txnIds,
  String? categoryId,
  int? merchantId,
  required Future<T> Function() write,
}) => db.transaction(() async {
  Future<Map<String, _State>> states() async => {
    for (final t in await (db.select(db.transactions)..where((t) => t.id.isIn(txnIds))).get())
      t.id: (categoryId: t.categoryId, confidence: t.confidence, needsReview: t.needsReview),
  };
  final before = await states();
  final splits = <String, List<List<Object>>>{};
  for (final s in await (db.select(db.splits)..where((s) => s.transactionId.isIn(txnIds))).get()) {
    splits.putIfAbsent(s.transactionId, () => []).add([s.categoryId, s.amount]);
  }
  final merchantBefore = merchantId == null
      ? null
      : (await (db.select(db.merchants)..where((m) => m.id.equals(merchantId))).getSingleOrNull())?.categoryId;

  final result = await write();

  final after = await states();
  final splitsAfter = {
    for (final s in await (db.select(db.splits)..where((s) => s.transactionId.isIn(txnIds))).get()) s.transactionId,
  };
  bool splitsRemoved(String id) => splits.containsKey(id) && !splitsAfter.contains(id);
  final changed = [
    for (final MapEntry(key: id, value: b) in before.entries)
      if (after[id] case final a? when a != b || splitsRemoved(id)) (id, b, a),
  ];
  // Only removed splits are restored by an undo.
  splits.removeWhere((id, _) => !splitsRemoved(id));
  final merchantChanged = merchantId != null && merchantBefore != categoryId;
  if (changed.isEmpty && !merchantChanged) return result;
  final change = await db
      .into(db.categoryChanges)
      .insert(
        CategoryChangesCompanion.insert(
          at: DateTime.now(),
          action: action,
          categoryId: Value(categoryId),
          merchantId: Value(merchantChanged ? merchantId : null),
          merchantPreviousCategoryId: Value(merchantChanged ? merchantBefore : null),
        ),
      );
  await db.batch((b) {
    for (final (id, before, after) in changed) {
      b.insert(
        db.categoryChangeLines,
        CategoryChangeLinesCompanion.insert(
          changeId: change,
          transactionId: id,
          previousCategoryId: Value(before.categoryId),
          previousConfidence: before.confidence,
          previousNeedsReview: before.needsReview,
          previousSplits: Value(splits[id] == null ? null : jsonEncode(splits[id])),
          categoryId: Value(after.categoryId),
          confidence: after.confidence,
        ),
      );
    }
  });
  await db.customStatement(
    'DELETE FROM category_changes WHERE id NOT IN (SELECT id FROM category_changes ORDER BY id DESC LIMIT ?)',
    [categoryHistoryKept],
  );
  return result;
});

/// Undoes change [id]: each line still as the change left it (same category
/// and confidence, out of review, no split added since) gets back its
/// category, confidence, review state and splits; the merchant gets back its
/// remembered category if it still has the one the change gave it. Lines
/// changed again since keep the later choice. Returns the lines restored
/// (0 when the change is unknown or already undone).
Future<int> undoCategoryChangeOf(ExpenseDatabase db, int id) => db.transaction(() async {
  final change = await (db.select(db.categoryChanges)..where((c) => c.id.equals(id))).getSingleOrNull();
  if (change == null || change.undoneAt != null) return 0;
  final lines = await (db.select(db.categoryChangeLines)..where((l) => l.changeId.equals(id))).get();
  final ids = [for (final l in lines) l.transactionId];
  final current = {for (final t in await (db.select(db.transactions)..where((t) => t.id.isIn(ids))).get()) t.id: t};
  final withSplits = {
    for (final s in await (db.select(db.splits)..where((s) => s.transactionId.isIn(ids))).get()) s.transactionId,
  };
  var restored = 0;
  final now = DateTime.now();
  for (final l in lines) {
    final t = current[l.transactionId];
    if (t == null || t.categoryId != l.categoryId || t.confidence != l.confidence || t.needsReview) continue;
    if (withSplits.contains(t.id)) continue;
    await (db.update(db.transactions)..where((x) => x.id.equals(t.id))).write(
      TransactionsCompanion(
        categoryId: Value(l.previousCategoryId),
        confidence: Value(l.previousConfidence),
        needsReview: Value(l.previousNeedsReview),
        updatedAt: Value(now),
      ),
    );
    if (l.previousSplits case final json?) {
      for (final part in jsonDecode(json) as List) {
        final [category as String, cents as int] = part as List;
        await db
            .into(db.splits)
            .insert(SplitsCompanion.insert(transactionId: t.id, categoryId: category, amount: cents));
      }
    }
    restored++;
  }
  if (change.merchantId case final merchant?) {
    await (db.update(db.merchants)..where(
          (m) =>
              m.id.equals(merchant) &
              (change.categoryId == null ? m.categoryId.isNull() : m.categoryId.equals(change.categoryId!)),
        ))
        .write(MerchantsCompanion(categoryId: Value(change.merchantPreviousCategoryId)));
  }
  await (db.update(
    db.categoryChanges,
  )..where((c) => c.id.equals(id))).write(CategoryChangesCompanion(undoneAt: Value(now)));
  return restored;
});

/// The [limit] latest changes not undone, newest first.
Stream<List<CategoryChange>> watchCategoryChangesOf(ExpenseDatabase db, {int limit = 10}) => db
    .customSelect(
      'SELECT c.id, c.at, c.action, c.category_id, c.merchant_id, '
      '(SELECT COUNT(*) FROM category_change_lines l WHERE l.change_id = c.id) AS n, '
      'f.previous_category_id, f.category_id AS line_category_id, t.description, t.amount, t.date, a.currency, m.name AS merchant '
      'FROM category_changes c '
      'JOIN category_change_lines f ON f.id = (SELECT MIN(id) FROM category_change_lines WHERE change_id = c.id) '
      'JOIN transactions t ON t.id = f.transaction_id '
      'JOIN accounts a ON a.id = t.account_id '
      'LEFT JOIN merchants m ON m.id = t.merchant_id '
      'WHERE c.undone_at IS NULL ORDER BY c.id DESC LIMIT ?',
      variables: [Variable.withInt(limit)],
      readsFrom: {db.categoryChanges, db.categoryChangeLines, db.transactions, db.merchants, db.accounts},
    )
    .watch()
    .map(
      (rows) => [
        for (final r in rows)
          CategoryChange(
            id: r.read<int>('id'),
            at: db.typeMapping.read(DriftSqlType.dateTime, r.data['at'])!,
            action: r.read<String>('action'),
            categoryId: r.readNullable<String>('category_id'),
            remembered: r.readNullable<int>('merchant_id') != null,
            lineCount: r.read<int>('n'),
            label: r.readNullable<String>('merchant') ?? r.read<String>('description'),
            amount: r.read<int>('amount'),
            date: db.typeMapping.read(DriftSqlType.dateTime, r.data['date'])!,
            currency: r.read<String>('currency'),
            previousCategoryId: r.readNullable<String>('previous_category_id'),
            lineCategoryId: r.readNullable<String>('line_category_id'),
          ),
      ],
    );
