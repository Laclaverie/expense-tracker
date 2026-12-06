import '../life.dart';

/// Language of an AccèsD export: it follows the browser's language.
enum ExportLanguage { french, english }

/// The account lines of [from]..[to] (UTC days, inclusive) as one AccèsD
/// account export ("Télécharger les transactions"), in [language]. Layout:
/// `banks/lib/src/desjardins/csv/reader.dart` (16 columns, no header, empty
/// columns `""`, accounts one block each, days oldest first and the lines of a
/// day newest first, balance after the line).
///
/// Wording and account codes are those of two real exports of the same period
/// downloaded in French and in English, paired line by line (December 2026):
/// no accents in the French CSV, `PCA` / `TS01` for `EOP` / `ET01` in English.
/// A line type never seen in a real export throws [ArgumentError] (the
/// freelancer's client deposits): the demo must not invent the bank's wording.
String writeAccountCsv(Life life, DateTime from, DateTime to, {ExportLanguage language = ExportLanguage.french}) {
  final english = language == ExportLanguage.english;
  final balance = {...life.openings};
  for (final e in life.accountEntries) {
    if (e.date.isBefore(from)) balance[e.account] = balance[e.account]! + e.amount;
  }
  final out = StringBuffer();
  for (final account in ['EOP', 'ET 1', 'ET 2']) {
    final entries = [
      for (final e in life.accountEntries)
        if (e.account == account && !e.date.isBefore(from) && !e.date.isAfter(to)) e,
    ];
    final rows = <List<String>>[];
    for (final (n, e) in entries.indexed) {
      balance[account] = balance[account]! + e.amount;
      final cents = _amount(e.amount.abs());
      rows.add([
        'Caisse Desjardins du Plateau',
        '12345',
        _code(account, english),
        _date(e.date),
        (n + 1).toString().padLeft(5, '0'),
        _description(e.description, english),
        '""',
        if (e.amount < 0) ...[cents, '""'] else ...['""', cents],
        for (var c = 10; c <= 14; c++) '""',
        _amount(balance[account]!),
        '""',
      ]);
    }
    // Days oldest first, the lines of a day newest first.
    final days = <List<List<String>>>[];
    for (final r in rows) {
      if (days.isEmpty || days.last.last[3] != r[3]) days.add([]);
      days.last.add(r);
    }
    for (final d in days) {
      for (final r in d.reversed) {
        out.writeln(r.join(','));
      }
    }
  }
  return out.toString();
}

String _code(String account, bool english) => switch (account) {
  'EOP' => english ? 'PCA' : 'EOP',
  'ET 1' => english ? 'TS01' : 'ET01',
  'ET 2' => english ? 'TS02' : 'ET02',
  _ => throw ArgumentError('no export code for $account'),
};

/// The export's description of a line the household wrote as the PDF prints
/// it (`Achat / ACME`): (French, English) per line type.
String _description(String pdf, bool english) {
  String pick(String fr, String en) => english ? en : fr;
  String after(String prefix) => pdf.substring(prefix.length).trim();
  String own(String ref, String direction) {
    final code = ref.replaceAll(' ', '0');
    return switch ((direction, english)) {
      ('à', false) => 'a 1234567-${code.replaceAll('ET0', 'ET')}',
      ('à', true) => 'to 1234567-${code.replaceAll('ET0', 'TS')}',
      (_, false) => 'de 1234567-${code.replaceAll('ET0', 'ET')}',
      (_, true) => 'from 1234567-${code.replaceAll('ET0', 'TS').replaceAll('EOP', 'PCA')}',
    };
  }

  if (pdf.startsWith('Paie / ')) return pick('Paie /', 'Payroll /') + after('Paie / ');
  if (pdf.startsWith('Paiement facture - AccèsD Internet / ')) {
    return pick('Paiement facture - AccesD Internet /', 'Bill payment - AccesD - Internet /') +
        after('Paiement facture - AccèsD Internet / ');
  }
  if (pdf.startsWith('Virement envoyé à / ')) {
    return pick('Virement envoye a /', 'Money transfer sent to /') + after('Virement envoyé à / ');
  }
  if (pdf.startsWith('Annulation - Virement Interac à / ')) {
    return pick('Annulation - Virement Interac a /', 'Cancellation-Interac e-Transfer to /') +
        after('Annulation - Virement Interac à / ');
  }
  if (pdf.startsWith('Virement Interac à / ')) {
    return pick('Virement Interac a /', 'Interac e-Transfer to /') + after('Virement Interac à / ');
  }
  if (pdf.startsWith('Virement Interac de / ')) {
    return pick('Virement Interac de /', 'Interac e-Transfer from /') + after('Virement Interac de / ');
  }
  final transfer = RegExp(r'^Virement - AccèsD Internet / (à|de) (EOP|ET \d)$').firstMatch(pdf);
  if (transfer != null) {
    return pick('Virement - AccesD Internet /', 'Transfer - AccesD - Internet /') + own(transfer[2]!, transfer[1]!);
  }
  // The household's pre-authorized debits are insurance premiums.
  if (pdf.startsWith('Prélèvement / ')) return pick('Assurance /', 'Insurance /') + after('Prélèvement / ');
  if (pdf.startsWith('Retrait au GA / ')) {
    return pick('Retrait au GA /', 'Withdrawal on ATM /') + after('Retrait au GA / ');
  }
  if (pdf.startsWith('Dépôt direct / Remboursement impôt ')) {
    return "${pick("Remboursement d'impot /", 'Tax refund /')}${after('Dépôt direct / Remboursement impôt ')}";
  }
  if (pdf == "Frais fixes d'utilisation") return pick(pdf, 'Fixed service charges');
  if (pdf == 'Intérêt sur ET') return pick('Interet sur ET', 'Interest on TS');
  throw ArgumentError('no export wording known for "$pdf"');
}

String _date(DateTime d) => '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

String _amount(int cents) =>
    '${cents < 0 ? '-' : ''}${cents.abs() ~/ 100}.${(cents.abs() % 100).toString().padLeft(2, '0')}';
