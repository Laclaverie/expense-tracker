import 'package:banks/banks.dart' show detectStatement;
import 'package:banks/lcl.dart';
import 'package:banks/plugin.dart';
import 'package:test/test.dart';

/// Made-up LCL export: balance lines first and last (4 columns), 8 columns in
/// between, oldest first. 1000,00 + lines = 1734,77.
const _export = '''
01/09/2026;1000,00;;01234 012345A
02/09/2026;-12,3;Carte;;CB  ACME CORP        31/08/26;;9;Divers
03/09/2026;2000;Virement;;;VIREMENT ACME CORP;;
04/09/2026;-40;Virement;;VIR INST Wero PERSONNE01;;;
05/09/2026;15,5;Virement;;;VIR INST Wero PERSONNE02;;
06/09/2026;-60,00;Retrait DAB;;;CB RETRAIT DU 05/09/26 ACME;;Liquide
07/09/2026;-2,5;Virement;;COTISATION MENSUELLE CARTE 0000;;;
08/09/2026;-1,25;;;ASSURANCE MOYEN DE PAIEMENT;;;
09/09/2026;-19,99;Virement;;PRLV SEPA ACME MOBILE;;;
10/09/2026;-500;Virement;;VIR SEPA PERSONNE03;;;
11/09/2026;-300;Virement;;VIR SEPA IMPOTS;;;
12/09/2026;12,3;;;;CB  ACME CORP        31/08/26;;
13/09/2026;-50;Virement;;VIR.PERMANENT PERSONNE04;;;
14/09/2026;-9,99;Prélèvement;;TENUE DE COMPTE;;;
15/09/2026;-2;;;FORFAIT LCL ACME;;;
16/09/2026;5;;;;LCL CREDIT SATISFACTION;;
17/09/2026;-300;Virement;;VIR SEPA PERSONNE03;;;
30/09/2026;1734,77;;01234 012345A
''';

TextInput _csv(String text, {String type = 'csv'}) => TextInput('x.$type', text, fileType: type);

void main() {
  const importer = LclImporter();

  test('amounts: decimal comma, 0 to 2 decimals', () {
    expect(lclCents('-12,3'), -1230);
    expect(lclCents('40'), 4000);
    expect(lclCents('1234,56'), 123456);
    expect(lclCents('-0,05'), -5);
    expect(lclCents('12.30'), isNull);
    expect(lclCents(''), isNull);
  });

  test('detect: the export, nothing else', () {
    expect(importer.detect(_csv(_export)), 'lcl-account');
    expect(detectStatement(_csv(_export))?.$2, 'lcl-account');
    expect(importer.detect(_csv(_export, type: 'txt')), isNull);
    expect(importer.detect(_csv('a;b;c')), isNull);
    expect(importer.detect(_csv(_export.split('\n').skip(1).join('\n'))), isNull, reason: 'no opening balance');
  });

  test('reads lines, checks opening + lines = closing, no warning', () {
    final s = importer.read(_csv(_export));
    expect(s.institution, 'lcl');
    expect(s.format, 'lcl-account');
    expect(s.checkCount, 1);
    expect(s.failedChecks, isEmpty);
    expect(s.warnings, isEmpty);
    expect(s.lines, hasLength(16));
    expect(s.accounts.single.ref, 'account-2345');
    expect(s.accounts.single.currency, 'EUR');
    expect(s.accounts.single.closingBalance, 173477);
    expect(s.periodStart, DateTime.utc(2026, 8, 31), reason: 'a purchase before the first day');
    expect(s.periodEnd, DateTime.utc(2026, 9, 30));
  });

  test('card lines: merchant and purchase date, booked date kept', () {
    final l = importer.read(_csv(_export)).lines.first;
    expect(l.merchantText, 'ACME CORP');
    expect(l.date, DateTime.utc(2026, 8, 31));
    expect(l.postedDate, DateTime.utc(2026, 9, 2));
    expect(l.amount, -1230);
    expect(l.kind, TransactionKind.expense);
    expect(l.code, 'Carte');
  });

  test('kinds and hints from the rules', () {
    final lines = importer.read(_csv(_export)).lines;
    final by = {for (final l in lines) l.description: l};
    expect(by['VIREMENT ACME CORP']!.kind, TransactionKind.income);
    expect(by['VIR INST Wero PERSONNE01']!.categoryHint, 'people.sent');
    expect(by['VIR INST Wero PERSONNE01']!.isPerson, isTrue);
    expect(by['VIR INST Wero PERSONNE01']!.merchantText, 'PERSONNE01');
    expect(by['VIR INST Wero PERSONNE02']!.categoryHint, 'income.reimbursements');
    expect(by['CB RETRAIT DU 05/09/26 ACME']!.categoryHint, 'excluded.cash_withdrawal');
    expect(by['CB RETRAIT DU 05/09/26 ACME']!.kind, TransactionKind.transfer);
    expect(by['COTISATION MENSUELLE CARTE 0000']!.kind, TransactionKind.fee);
    expect(by['ASSURANCE MOYEN DE PAIEMENT']!.kind, TransactionKind.fee);
    expect(by['PRLV SEPA ACME MOBILE']!.merchantText, 'ACME MOBILE');
    expect(by['VIR SEPA IMPOTS']!.categoryHint, 'government.taxes');
    expect(by['VIR.PERMANENT PERSONNE04']!.kind, TransactionKind.expense);
    expect(by['TENUE DE COMPTE']!.kind, TransactionKind.fee);
    expect(by['LCL CREDIT SATISFACTION']!.kind, TransactionKind.refund);
    expect(lines.where((l) => l.description.startsWith('CB  ')).map((l) => l.kind), [
      TransactionKind.expense,
      TransactionKind.refund,
    ]);
  });

  test('a wrong closing balance fails the check', () {
    final s = importer.read(_csv(_export.replaceFirst('30/09/2026;1734,77', '30/09/2026;1734,78')));
    expect(s.failedChecks, hasLength(1));
  });

  test('unknown lines are warnings without their content', () {
    final s = importer.read(_csv(_export.replaceFirst('VIR SEPA IMPOTS', 'ACME PERSONNE05')));
    expect(s.warnings.single, contains('(Virement) XXXX'));
    expect(s.warnings.single, isNot(contains('ACME')));
  });

  test('refuses layouts it does not know', () {
    String swap(String from, String to) => _export.replaceFirst(from, to);
    expect(() => importer.read(_csv(swap(';;9;Divers', ';;9'))), throwsFormatException);
    expect(() => importer.read(_csv(swap('VIR SEPA PERSONNE03;;;', 'VIR SEPA PERSONNE03;X;;'))), throwsFormatException);
    expect(
      () => importer.read(_csv(swap('30/09/2026;1734,77;;01234 012345A', '30/09/2026;1734,77;;01234 099999A'))),
      throwsFormatException,
    );
    expect(() => importer.read(_csv(swap('17/09/2026;-300', '17/10/2026;-300'))), throwsFormatException);
  });

  test('anonymized copy: people, account and card digits gone, same lines', () {
    // Made-up names that are not the copy's own `PERSONNE01`… placeholders.
    final input = _csv(_export.replaceAll('CARTE 0000', 'CARTE 4321').replaceAll('PERSONNE0', 'DUPONT'));
    final copy = importer.anonymize(input, extra: ['ACME MOBILE']) as TextInput;
    expect(copy.text, isNot(contains('012345A')));
    expect(copy.text, isNot(contains('4321')));
    expect(copy.text, isNot(contains('DUPONT')));
    expect('VIR SEPA PERSONNE04;'.allMatches(copy.text), hasLength(2), reason: 'one placeholder per person');
    expect(copy.text, isNot(contains('ACME MOBILE')));
    expect(copy.text, contains('VIR SEPA IMPOTS'));
    expect(copy.text, isNot(contains('Divers')));
    final a = importer.read(input), b = importer.read(copy);
    expect(b.failedChecks, isEmpty);
    expect(
      [for (final l in b.lines) (l.date, l.amount, l.kind)],
      [for (final l in a.lines) (l.date, l.amount, l.kind)],
    );
  });
}
