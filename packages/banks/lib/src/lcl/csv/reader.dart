import 'package:banks/plugin.dart';

/// LCL current-account CSV export (`T_cpte_<agency>_<account>_du_<start>_au_<end>.csv`):
/// no header, semicolon-separated, dates `DD/MM/YYYY`, amounts with a decimal
/// comma and 0 to 2 decimals (`-12,3`, `40`), days oldest first. One account
/// per file.
///
/// The first and the last line hold a balance, 4 columns:
/// `date;balance;;<agency> <account>` (`01/01/2026;1234,56;;01234 012345A`):
/// the balance on the export's first day, before its lines, and on its last
/// day, after them. Every other line, 8 columns:
///
/// | col | content                                                        |
/// |-----|----------------------------------------------------------------|
/// | 1   | date the bank booked the line                                  |
/// | 2   | amount, money out < 0                                          |
/// | 3   | type: `Virement`, `Carte`, `Prélèvement`, `Retrait DAB` or empty |
/// | 4   | empty                                                          |
/// | 5   | description (most money out)                                   |
/// | 6   | description (most money in, also ATM withdrawals, card refunds) |
/// | 7–8 | LCL's own category (`9` / `Divers`, `Liquide`): ignored         |
///
/// Exactly one of columns 5 and 6 is filled. Card lines read
/// `CB  <merchant, 16 characters> DD/MM/YY` (the purchase date).
///
/// Check: opening balance + every line = closing balance.

final _date = RegExp(r'^\d{2}/\d{2}/\d{4}$');
final _amount = RegExp(r'^(-)?(\d+)(?:,(\d{1,2}))?$');
final _accountNumber = RegExp(r'^\d{5} \d{6}[A-Z]$');

/// Cents of an LCL amount (`-12,3` → -1230); null when [text] isn't one.
int? lclCents(String text) {
  final m = _amount.firstMatch(text.trim());
  if (m == null) return null;
  final cents = int.parse(m[2]!) * 100 + int.parse((m[3] ?? '0').padRight(2, '0'));
  return m[1] == null ? cents : -cents;
}

List<String> _fields(String line) => line.split(';');

bool _isBalanceLine(List<String> f) =>
    f.length == 4 &&
    _date.hasMatch(f[0]) &&
    lclCents(f[1]) != null &&
    f[2].isEmpty &&
    _accountNumber.hasMatch(f[3].trim());

/// Whether [input] is an LCL account export: balance lines first and last, 8
/// columns in between.
bool isLclCsv(TextInput input) {
  if (input.fileType != 'csv') return false;
  final lines = input.lines;
  if (lines.length < 2) return false;
  if (!_isBalanceLine(_fields(lines.first)) || !_isBalanceLine(_fields(lines.last))) return false;
  return lines.length == 2 || _fields(lines[1]).length == 8;
}

DateTime _parseDate(String s, int line) =>
    parseCsvDate(s) ?? (throw FormatException('LCL CSV line $line: date expected in column 1'));

int _parseCents(String s, int line) =>
    lclCents(s) ?? (throw FormatException('LCL CSV line $line: amount expected in column 2'));

/// `CB  ACME CORP        31/12/25`: merchant, purchase date (`DD/MM/YY`).
final _card = RegExp(r'^CB\s+(.*?)\s+(\d{2})/(\d{2})/(\d{2})$');

/// Transfer and debit prefixes before the counterparty's name.
final _prefix = RegExp(
  r'^(?:VIR SEPA|VIR INST(?: Wero)?|VIR\.PERMANENT|PRLV SEPA|VIREMENT|VIRMT)\s+',
  caseSensitive: false,
);

/// The merchant or counterparty of a [description]: `CB  ACME CORP  31/12/25`
/// → `ACME CORP`; `PRLV SEPA ACME CORP -` → `ACME CORP`; `VIR INST Wero
/// PERSONNE01` → `PERSONNE01`; anything else: the whole description.
String lclCounterparty(String description) {
  final d = description.trim();
  if (d.startsWith(RegExp(r'CB RETRAIT', caseSensitive: false))) return d;
  final card = _card.firstMatch(d);
  if (card != null) return card[1]!.replaceAll(RegExp(r'\s+'), ' ');
  final p = _prefix.firstMatch(d);
  if (p == null) return d;
  final rest = d.substring(p.end).replaceAll(RegExp(r'\s+-$'), '').trim();
  return rest.isEmpty ? d : rest;
}

/// The purchase date a card line prints, when it is 0–60 days before [booked]
/// (a card is debited a few days after the purchase); else null.
DateTime? _purchaseDate(String description, DateTime booked) {
  final m = _card.firstMatch(description.trim());
  if (m == null) return null;
  final day = int.parse(m[2]!), month = int.parse(m[3]!), year = 2000 + int.parse(m[4]!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final d = DateTime.utc(year, month, day);
  if (d.month != month) return null;
  final days = booked.difference(d).inDays;
  return days >= 0 && days <= 60 ? d : null;
}

/// First word of [description] with letters → `X`/`x` and digits → `9`, after
/// the line type: names an unknown line in warnings without its content.
String _maskedHead(String type, String description) {
  final head = description.trim().split(RegExp(r'\s+')).first;
  final masked = head
      .replaceAll(RegExp(r'\p{Lu}', unicode: true), 'X')
      .replaceAll(RegExp(r'\p{Ll}', unicode: true), 'x')
      .replaceAll(RegExp(r'\d'), '9');
  return '(${type.isEmpty ? 'no type' : type}) $masked';
}

/// LCL lines by description (the type column is not reliable: card fees are
/// `Virement`). First matching row wins.
const lclCsvRules = [
  // ATM withdrawal (`CB RETRAIT DU 31/12/25 ACME`): the cash wallet is credited.
  LineRule(startsWith: 'CB RETRAIT', kind: TransactionKind.transfer, hint: 'excluded.cash_withdrawal'),
  // Card purchases, and card refunds (money in).
  LineRule(startsWith: 'CB ', direction: Direction.moneyOut, kind: TransactionKind.expense),
  LineRule(startsWith: 'CB ', direction: Direction.moneyIn, kind: TransactionKind.refund),
  // Bank fees: card, payment insurance, account keeping, package.
  LineRule(startsWith: 'COTISATION', kind: TransactionKind.fee, hint: 'finance.bank_fees'),
  LineRule(startsWith: 'ASSURANCE MOYEN DE PAIEMENT', kind: TransactionKind.fee, hint: 'finance.bank_fees'),
  LineRule(startsWith: 'TENUE DE COMPTE', kind: TransactionKind.fee, hint: 'finance.bank_fees'),
  LineRule(startsWith: 'FORFAIT ', kind: TransactionKind.fee, hint: 'finance.bank_fees'),
  LineRule(
    startsWith: 'LCL CREDIT',
    direction: Direction.moneyIn,
    kind: TransactionKind.refund,
    hint: 'finance.bank_fees',
  ),
  // Balance of a closed LCL account moved here.
  LineRule(startsWith: 'VIRMT DE SOLDE', kind: TransactionKind.transfer, hint: 'excluded.internal_transfer'),
  LineRule(
    startsWith: 'VIR SEPA IMPOT',
    direction: Direction.moneyOut,
    kind: TransactionKind.expense,
    hint: 'government.taxes',
  ),
  // Direct debits.
  LineRule(startsWith: 'PRLV SEPA', direction: Direction.moneyOut, kind: TransactionKind.expense),
  LineRule(startsWith: 'PRLV SEPA', direction: Direction.moneyIn, kind: TransactionKind.refund),
  // Wero: between people.
  LineRule(
    startsWith: 'VIR INST WERO',
    direction: Direction.moneyOut,
    kind: TransactionKind.expense,
    hint: 'people.sent',
    isPerson: true,
  ),
  LineRule(
    startsWith: 'VIR INST WERO',
    direction: Direction.moneyIn,
    kind: TransactionKind.income,
    hint: 'income.reimbursements',
    isPerson: true,
  ),
  // Other transfers (`VIR SEPA`, `VIR INST`, `VIR.PERMANENT`, `VIREMENT`): to a
  // person, a business or one's own account elsewhere — the export can't
  // tell, the owner sorts them in review.
  LineRule(startsWith: 'VIR', direction: Direction.moneyOut, kind: TransactionKind.expense),
  LineRule(startsWith: 'VIR', direction: Direction.moneyIn, kind: TransactionKind.income, hint: 'income.other'),
];

/// The account ref of an `<agency> <account>` number: `account-` + its last 4
/// digits (`01234 012345A` → `account-2345`).
String lclAccountRef(String number) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  return 'account-${digits.substring(digits.length - 4)}';
}

/// Reads an LCL account export (see the table above). Throws
/// [FormatException] on anything outside the known layout: a line with
/// another column count, both or no description, two accounts, a balance line
/// in the middle.
ImportedStatement readLclCsv(TextInput input) {
  if (!isLclCsv(input)) throw const FormatException('Not an LCL CSV export');
  final rows = [for (final l in input.lines) _fields(l)];
  final first = rows.first, last = rows.last;
  if (first[3].trim() != last[3].trim()) throw const FormatException('LCL CSV: two accounts in one file');
  final ref = lclAccountRef(first[3].trim());
  final openingDate = _parseDate(first[0], 1), closingDate = _parseDate(last[0], rows.length);
  final opening = _parseCents(first[1], 1), closing = _parseCents(last[1], rows.length);

  final classifier = LineClassifier(lclCsvRules);
  final lines = <ImportedLine>[];
  var sum = 0;
  for (var i = 1; i < rows.length - 1; i++) {
    final r = rows[i], line = i + 1;
    if (r.length != 8) throw FormatException('LCL CSV line $line: ${r.length} columns, 8 expected');
    if (r[3].trim().isNotEmpty) throw FormatException('LCL CSV line $line: column 4 holds a value (unknown layout)');
    final out = r[4].trim(), into = r[5].trim();
    if (out.isEmpty == into.isEmpty) throw FormatException('LCL CSV line $line: exactly one description expected');
    final description = out.isEmpty ? into : out;
    final booked = _parseDate(r[0], line);
    if (booked.isBefore(openingDate) || booked.isAfter(closingDate)) {
      throw FormatException('LCL CSV line $line: date outside the balance lines');
    }
    final amount = _parseCents(r[1], line);
    sum += amount;
    final type = r[2].trim();
    final c = classifier.classify(
      code: type.isEmpty ? null : type,
      description: description,
      amount: amount,
      unmatchedKey: _maskedHead(type, description),
    );
    final purchase = _purchaseDate(description, booked);
    lines.add(
      ImportedLine(
        accountRef: ref,
        date: purchase ?? booked,
        postedDate: purchase == null ? null : booked,
        amount: amount,
        description: description,
        code: type.isEmpty ? null : type,
        kind: c.kind,
        categoryHint: c.hint,
        merchantText: lclCounterparty(description),
        isPerson: c.isPerson,
      ),
    );
  }
  final failed = [if (opening + sum != closing) 'closing balance: expected ${formatLclCents(opening + sum)}'];
  final dates = [openingDate, for (final l in lines) l.date];
  return ImportedStatement(
    institution: 'lcl',
    format: 'lcl-account',
    periodStart: dates.reduce((a, b) => a.isBefore(b) ? a : b),
    periodEnd: closingDate,
    accounts: [
      ImportedAccount(
        ref: ref,
        name: 'Compte courant',
        type: AccountType.checking,
        currency: 'EUR',
        closingBalance: closing,
      ),
    ],
    lines: lines,
    failedChecks: failed,
    checkCount: 1,
    warnings: classifier.warnings,
  );
}

/// `-1234,5` style for failed-check messages: `-12,34`.
String formatLclCents(int cents) =>
    '${cents < 0 ? '-' : ''}${cents.abs() ~/ 100},${(cents.abs() % 100).toString().padLeft(2, '0')}';
