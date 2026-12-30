// Importing files: every new line once, nothing twice, nothing at all from a file that can't be read for sure.
@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'driver.dart';

void main() => importScenarios();

void importScenarios() {
  Future<int> count(AppDriver app) async => (await app.savedLines()).length;

  List<String> lines(String path) => File(path).readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();

  String write(AppDriver app, String name, List<String> content) =>
      (File('${app.data.database.parent.path}/$name')..writeAsStringSync('${content.join('\n')}\n')).path;

  scenario('new exports add each line once; the same files again add nothing', (app) async {
    final before = await count(app);
    final expected = [for (final csv in app.data.heldBackCsvs) ...lines(csv)].length;
    await app.importFiles();
    expect(await count(app), before + expected);
    app.showsText(' new · 0 already known');

    await app.importFiles();
    expect(await count(app), before + expected);
    app.showsText('Already imported');
  });

  // 2026-11-01: two exports ending the same day were called copies, with a button deleting one and its new lines.
  scenario('overlapping exports share their common lines and are not called copies', (app) async {
    final before = await count(app);
    final csv = app.data.heldBackCsvs.firstWhere((path) => lines(path).length > 10);
    final all = lines(csv);
    final recent = write(app, 'recent.csv', all.skip(all.length - 6).toList());
    await app.importFiles([recent]);
    expect(await count(app), before + 6);
    await app.importFiles([csv]);
    expect(await count(app), before + all.length);
    await app.scrollTo(find.text(app.l.noDuplicates), 'no copies found');
  });

  // 2026-12-06: an export in another language was read with the wrong meaning instead of being refused.
  scenario('a line of an unknown type refuses the whole file', (app) async {
    final before = await count(app);
    // A made-up account export: the balances hold, the second wording is unknown.
    String line(int n, String text, String out, String balance) =>
        '"Caisse","123456","EOP","2026/10/0$n",$n,"$text","",$out,"","","","","","",$balance,""';
    final file = write(app, 'unknown.csv', [
      line(1, 'Achat /ACME CORP', '10.00', '90.00'),
      line(2, 'Zzzzz /ACME CORP', '10.00', '80.00'),
    ]);
    await app.importFiles([file]);
    app.showsText('Nothing was written');
    expect(await count(app), before);
  });

  scenario('a file of no known bank is refused', (app) async {
    final before = await count(app);
    await app.importFiles([
      write(app, 'other.csv', ['a;b;c', '1;2;3']),
    ]);
    app.showsText(app.l.importUnknown('Desjardins'));
    app.showsNoText(' new · ');
    expect(await count(app), before);
  });
}
