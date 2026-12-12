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

  // No official LCL help page; written from the owner's export (December 2026).
  @override
  ExportGuide get exportGuide => const ExportGuide(
    fileType: 'csv',
    stepsFr: [
      'Connectez-vous à votre espace LCL sur un ordinateur (lcl.fr).',
      "Ouvrez votre compte courant et affichez l'historique des opérations.",
      "Exportez l'historique au format CSV (pas OFX), sur la période la plus longue proposée.",
      'Glissez le fichier téléchargé ici, sur la page Importer.',
    ],
    stepsEn: [
      'Sign in to your LCL space on a computer (lcl.fr).',
      'Open your current account and show the transaction history.',
      'Export the history as CSV (not OFX), over the longest period offered.',
      'Drop the downloaded file here, on the Import page.',
    ],
    notesFr:
        'Le fichier CSV porte le solde du premier et du dernier jour : il est vérifié à l’import. Téléchargez de '
        'nouveau quand vous voulez : les lignes déjà importées sont reconnues.',
    notesEn:
        'The CSV file carries the balance of its first and last day: it is checked on import. Download again '
        'whenever you like: lines already imported are recognized.',
  );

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
