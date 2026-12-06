import 'package:banks/banks.dart';
import 'package:banks/desjardins.dart';
import 'package:core/core.dart';
import 'package:demo/demo.dart';
import 'package:drift/native.dart';
import 'package:storage/storage.dart';
import 'package:test/test.dart';

/// The couple's account lines as AccèsD exports in French and in English (the
/// export follows the browser's language): both read the same, and importing
/// one after the other counts every line once. Regression test for the
/// December 2026 English export that the French rules left unknown.
void main() {
  final life = liveHousehold(persona: personas['couple']!);
  final from = DateTime.utc(lifeEnd.year - 1, lifeEnd.month), to = lifeEnd;
  final french = writeAccountCsv(life, from, to);
  final english = writeAccountCsv(life, from, to, language: ExportLanguage.english);

  ImportedStatement read(String text) => readStatement(TextInput('export.csv', text, fileType: 'csv'));

  (int, int, int) totals(ImportedStatement s) => (
    s.lines.where((l) => l.kind.countsAsSpending).fold(0, (a, l) => a - l.amount),
    s.lines.where((l) => l.kind == TransactionKind.income).fold(0, (a, l) => a + l.amount),
    s.lines.where((l) => l.kind == TransactionKind.transfer).length,
  );

  test('both languages: recognized, every check holds, no unknown line', () {
    for (final text in [french, english]) {
      expect(detectCsv(TextInput('export.csv', text, fileType: 'csv')), DesjardinsCsv.account);
      final s = read(text);
      expect(s.failedChecks, isEmpty);
      expect(s.checkCount, greaterThan(100));
      expect(s.warnings, isEmpty);
    }
  });

  test('English reads as French: same accounts, kinds, categories and totals', () {
    final fr = read(french), en = read(english);
    expect([for (final a in en.accounts) (a.ref, a.type)], [for (final a in fr.accounts) (a.ref, a.type)]);
    expect(
      [for (final l in en.lines) (l.accountRef, l.date, l.amount, l.kind, l.categoryHint, l.isPerson)],
      [for (final l in fr.lines) (l.accountRef, l.date, l.amount, l.kind, l.categoryHint, l.isPerson)],
    );
    expect(totals(en), totals(fr));
    // The card payments and transfers between own accounts are not spending.
    expect(en.lines.where((l) => l.categoryHint == 'excluded.card_payment'), isNotEmpty);
    expect(en.lines.where((l) => l.categoryHint?.startsWith('excluded.') ?? false).map((l) => l.kind).toSet(), {
      TransactionKind.transfer,
    });
  });

  test('imported in French then English (and back): every line once', () async {
    for (final (first, second) in [(french, english), (english, french)]) {
      final db = ExpenseDatabase(NativeDatabase.memory());
      final importer = ImportService(db);
      Future<ImportResult> import(String text, String hash) =>
          importer.importStatement(read(text), fileHash: hash, fileName: '$hash.csv', fileType: 'csv');
      final a = await import(first, 'first');
      final b = await import(second, 'second');
      expect(a.newCount, read(first).lines.length);
      expect((b.newCount, b.duplicateCount, b.unmatchedCount), (0, read(second).lines.length, 0));
      final accounts = await db.select(db.accounts).get();
      expect(accounts.map((x) => x.ref).toSet(), {'EOP', 'ET 1', 'ET 2', 'cash-CAD'});
      // ATM withdrawals credit the cash wallet once, not once per language.
      final cash = accounts.firstWhere((x) => x.ref == 'cash-CAD').id;
      final credits = await (db.select(db.transactions)..where((t) => t.accountId.equals(cash))).get();
      expect(credits, hasLength(read(first).lines.where((l) => l.categoryHint == 'excluded.cash_withdrawal').length));
      await db.close();
    }
  });

  test('the freelancer\'s client deposits have no known export wording: not invented', () {
    expect(
      () => writeAccountCsv(liveHousehold(persona: personas['freelancer']!), from, to),
      throwsA(isA<ArgumentError>()),
    );
  });
}
