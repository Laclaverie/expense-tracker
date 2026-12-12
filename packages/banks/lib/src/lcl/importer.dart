import 'package:banks/plugin.dart';

import 'csv/anonymizer.dart';
import 'csv/reader.dart';

/// LCL (France): current account, from the CSV export of the account's
/// transactions (`csv/`). The OFX export holds the same lines plus a `FITID`
/// but no opening balance, so the CSV, which checks itself, is the one read.
class LclImporter extends BankImporter {
  const LclImporter();

  @override
  String get institution => 'lcl';

  @override
  String get displayName => 'LCL';

  @override
  String get country => 'FR';

  static const account = StatementFormat(
    id: 'lcl-account',
    labelFr: 'compte LCL',
    labelEn: 'LCL account',
    accountType: AccountType.checking,
    fileTypes: {'csv'},
  );

  @override
  List<StatementFormat> get formats => const [account];

  @override
  List<LineRule> get lineRules => lclCsvRules;

  @override
  String? detect(StatementInput input) => switch (input) {
    TextInput() when isLclCsv(input) => account.id,
    _ => null,
  };

  @override
  ImportedStatement read(StatementInput input) => switch (input) {
    TextInput() => readLclCsv(input),
    PdfInput() => throw const FormatException('LCL: PDF statements are not supported yet'),
  };

  @override
  StatementInput anonymize(StatementInput input, {Iterable<String> extra = const []}) => switch (input) {
    TextInput() => anonymizeLclCsv(input, extra: extra),
    PdfInput() => throw const FormatException('LCL: PDF statements are not supported yet'),
  };
}
