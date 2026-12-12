// History of category choices made by hand, and their undo.
import 'dart:io';

import 'package:banks/banks.dart';
import 'package:banks/testing.dart' show loadFixture;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:storage/storage.dart';
import 'package:test/test.dart';

const fixtures = '../banks/test/fixtures/desjardins';

void main() {
  late ExpenseDatabase db;
  late ExpenseRepository repo;

  setUp(() async {
    db = ExpenseDatabase(NativeDatabase.memory());
    repo = ExpenseRepository(db);
    final importer = ImportService(db);
    for (final name in ['desjardins-card-2026-08.synthetic.json', 'desjardins-card-2026-09.synthetic.json']) {
      await importer.importStatement(readStatement(loadFixture('$fixtures/$name')), fileHash: name, fileName: name);
    }
  });
  tearDown(() => db.close());

  Future<Txn> txn(String id) => (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
  Future<List<CategoryChange>> history() => repo.watchCategoryChanges().first;

  /// A merchant with several automatic expense lines, and one of them.
  Future<(Txn, List<Txn>)> merchantLines() async {
    final lines = await (db.select(
      db.transactions,
    )..where((t) => t.merchantId.isNotNull() & t.kind.equals('expense') & t.confidence.equals('user').not())).get();
    final byMerchant = <int, List<Txn>>{};
    for (final t in lines) {
      byMerchant.putIfAbsent(t.merchantId!, () => []).add(t);
    }
    final group = byMerchant.values.firstWhere((g) => g.length >= 3);
    return (group.first, group);
  }

  test('a category picked by hand is listed and undone: category, confidence and review state back', () async {
    final (line, _) = await merchantLines();
    await repo.setCategory(line.id, 'leisure.games');
    final changes = await history();
    expect(changes, hasLength(1));
    final c = changes.single;
    expect((c.action, c.categoryId, c.lineCount, c.remembered), ('set', 'leisure.games', 1, false));
    expect(c.previousCategoryId, line.categoryId);
    expect(c.amount, line.amount);
    expect(c.currency, 'CAD');

    expect(await repo.undoCategoryChange(c.id), 1);
    final back = await txn(line.id);
    expect((back.categoryId, back.confidence, back.needsReview), (line.categoryId, line.confidence, line.needsReview));
    expect(await history(), isEmpty, reason: 'an undone change leaves the list');
    expect(await repo.undoCategoryChange(c.id), 0, reason: 'undone once');
  });

  test('"always use this category": one change for every line of the merchant, merchant memory undone', () async {
    final (line, group) = await merchantLines();
    final merchantBefore = (await (db.select(
      db.merchants,
    )..where((m) => m.id.equals(line.merchantId!))).getSingle()).categoryId;
    final count = await repo.setCategory(line.id, 'leisure.games', rememberForMerchant: true);
    expect(count, group.length);
    final c = (await history()).single;
    expect((c.lineCount, c.remembered), (group.length, true));

    expect(await repo.undoCategoryChange(c.id), group.length);
    for (final t in group) {
      final back = await txn(t.id);
      expect((back.categoryId, back.confidence), (t.categoryId, t.confidence));
    }
    final merchant = await (db.select(db.merchants)..where((m) => m.id.equals(line.merchantId!))).getSingle();
    expect(merchant.categoryId, merchantBefore);
  });

  test('a later choice wins: undo leaves a line changed again since', () async {
    final (line, _) = await merchantLines();
    await repo.setCategory(line.id, 'leisure.games');
    await repo.setCategory(line.id, 'shopping.gifts');
    final [second, first] = await history();
    expect((second.categoryId, first.categoryId), ('shopping.gifts', 'leisure.games'));
    expect(await repo.undoCategoryChange(first.id), 0);
    expect((await txn(line.id)).categoryId, 'shopping.gifts');
    // Undoing the latest goes back to the first choice.
    expect(await repo.undoCategoryChange(second.id), 1);
    expect((await txn(line.id)).categoryId, 'leisure.games');
  });

  test('confirming puts lines back in review on undo; a confirm that changes nothing is not recorded', () async {
    final picked =
        await (db.select(db.transactions)
              ..where((t) => t.needsReview.equals(false) & t.categoryId.like('%.%'))
              ..limit(4))
            .get();
    await (db.update(db.transactions)..where((t) => t.id.isIn([for (final t in picked) t.id]))).write(
      const TransactionsCompanion(needsReview: Value(true)),
    );
    final review = await (db.select(db.transactions)..where((t) => t.id.isIn([for (final t in picked) t.id]))).get();
    expect(review, hasLength(4));
    await repo.confirmMany([for (final t in review) t.id]);
    final c = (await history()).single;
    expect((c.action, c.lineCount), ('confirm', review.length));
    await repo.confirmMany([for (final t in review) t.id]);
    expect(await history(), hasLength(1), reason: 'nothing changed the second time');

    expect(await repo.undoCategoryChange(c.id), review.length);
    for (final t in review) {
      expect((await txn(t.id)).needsReview, isTrue);
    }
  });

  test('splits removed by a category choice come back on undo', () async {
    final (line, _) = await merchantLines();
    final third = line.amount.abs() ~/ 3;
    await repo.setSplits(line.id, [('food.groceries', third), ('housing.supplies', line.amount.abs() - third)]);
    await repo.setCategory(line.id, 'leisure.games');
    expect(await (db.select(db.splits)..where((s) => s.transactionId.equals(line.id))).get(), isEmpty);
    await repo.undoCategoryChange((await history()).first.id);
    final splits = await (db.select(db.splits)..where((s) => s.transactionId.equals(line.id))).get();
    expect(
      {for (final s in splits) s.categoryId: s.amount},
      {'food.groceries': -third, 'housing.supplies': line.amount + third},
    );
  });

  test('bulk category is one change; only the last 50 changes are kept', () async {
    final lines = await (db.select(db.transactions)..where((t) => t.kind.equals('expense'))).get();
    await repo.setCategoryMany([for (final t in lines.take(5)) t.id], 'leisure.games');
    expect((await history()).single.lineCount, 5);
    for (var i = 0; i < categoryHistoryKept + 5; i++) {
      await repo.setCategory(lines[i % lines.length].id, i.isEven ? 'leisure.games' : 'shopping.gifts');
    }
    expect(await db.select(db.categoryChanges).get(), hasLength(categoryHistoryKept));
    expect(await repo.watchCategoryChanges().first, hasLength(10));
  });

  test('archiving a category moves it in the history too', () async {
    final (line, _) = await merchantLines();
    final id = await repo.addCategory(parentId: 'leisure', nameFr: 'Jeux de société');
    await repo.setCategory(line.id, id);
    await repo.archiveCategory(id, moveTo: 'leisure.games');
    final c = (await history()).single;
    expect(c.categoryId, 'leisure.games');
    expect(await repo.undoCategoryChange(c.id), 1);
    expect((await txn(line.id)).categoryId, line.categoryId);
  });

  test('a deleted statement takes its lines out of the history', () async {
    final (line, _) = await merchantLines();
    await repo.setCategory(line.id, 'leisure.games');
    await repo.deleteStatement(line.statementId!);
    expect(await history(), isEmpty);
    expect(await db.select(db.categoryChangeLines).get(), isEmpty);
  });

  test('opening a v10 database adds the history tables, empty', () async {
    final dir = Directory.systemTemp.createTempSync('expenses-history');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/expenses.sqlite');
    final old = ExpenseDatabase(NativeDatabase(file));
    await old.select(old.categories).get();
    await old.customStatement('DROP TABLE category_change_lines');
    await old.customStatement('DROP TABLE category_changes');
    await old.customStatement('PRAGMA user_version = 10');
    await old.close();

    final upgraded = ExpenseDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    expect(await upgraded.select(upgraded.categoryChanges).get(), isEmpty);
    expect(await upgraded.select(upgraded.categoryChangeLines).get(), isEmpty);
  });
}
