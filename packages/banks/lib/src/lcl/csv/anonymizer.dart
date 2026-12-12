import 'package:banks/plugin.dart';

import 'reader.dart';

/// A copy of an LCL account export with personal data replaced, keeping
/// dates, amounts, balances, types and merchants so the reader behaves
/// exactly as on the original:
/// - account number → `00000 000000A`;
/// - card number in `COTISATION MENSUELLE CARTE 1234` → `0000`;
/// - transfer counterparties (`VIR SEPA`, `VIR INST`, `Wero`, `VIR.PERMANENT`,
///   `VIREMENT`) → `PERSONNE01`… (taxes and closed-account transfers kept);
/// - LCL's category columns emptied;
/// - long numbers, references and every word of [extra] masked.
///
/// The result is scanned for every secret found; a match throws
/// [AnonymizationLeak]. The copy must read to the same lines as the original.
TextInput anonymizeLclCsv(TextInput input, {Iterable<String> extra = const []}) {
  final original = readLclCsv(input);
  final secrets = {for (final e in extra) e.trim().toUpperCase()}..remove('');
  final people = <String, String>{};

  String clean(String text) {
    var t = text;
    for (final s in secrets) {
      t = t.replaceAll(RegExp(RegExp.escape(s), caseSensitive: false), 'X' * s.length);
    }
    return t.split(' ').map((w) => isLongNumber(w) || isReference(w) ? mask(w) : w).join(' ');
  }

  final transfer = RegExp(
    r'^(VIR SEPA |VIR INST Wero |VIR INST |VIR\.PERMANENT |VIREMENT )(.+)$',
    caseSensitive: false,
  );
  final card = RegExp(r'^(COTISATION MENSUELLE CARTE )(\d{4})$', caseSensitive: false);

  String description(String d) {
    final c = card.firstMatch(d);
    if (c != null) {
      secrets.add(c[2]!);
      return '${c[1]}0000';
    }
    final t = transfer.firstMatch(d);
    if (t != null && !RegExp(r'^IMPOT', caseSensitive: false).hasMatch(t[2]!)) {
      final name = t[2]!.trim();
      secrets.add(name.toUpperCase());
      final fake = people.putIfAbsent(name, () => 'PERSONNE${(people.length + 1).toString().padLeft(2, '0')}');
      return '${t[1]}$fake';
    }
    return clean(d);
  }

  final out = <String>[];
  for (final line in input.lines) {
    final f = line.split(';');
    if (f.length == 4) {
      final number = f[3].trim();
      secrets.addAll(number.split(' '));
      f[3] = '00000 000000A';
    } else {
      f[4] = f[4].isEmpty ? '' : description(f[4]);
      f[5] = f[5].isEmpty ? '' : description(f[5]);
      f[6] = '';
      f[7] = '';
    }
    out.add(f.join(';'));
  }

  final text = '${out.join('\r\n')}\r\n';
  secrets.removeWhere((s) => s.isEmpty || s == '0000' || s == '00000' || s == '000000A');
  verifyTextAnonymized(text, secrets);
  final copy = TextInput(input.fileName, text, fileType: input.fileType);
  final again = readLclCsv(copy);
  var same = again.lines.length == original.lines.length && again.failedChecks.length == original.failedChecks.length;
  for (var i = 0; same && i < again.lines.length; i++) {
    same =
        again.lines[i].date == original.lines[i].date &&
        again.lines[i].amount == original.lines[i].amount &&
        again.lines[i].kind == original.lines[i].kind;
  }
  if (!same) throw const FormatException('Anonymized copy reads differently from the original');
  return copy;
}
