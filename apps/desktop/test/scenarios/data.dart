// The database scenarios start from: the made-up couple of packages/demo, reviewed, with the last card statement
// held back as CSV exports. Filled once per test file, then copied: scenarios share nothing.
import 'dart:io';

import 'package:demo/demo.dart';
import 'package:demo/src/showcase.dart';
import 'package:drift/native.dart';
import 'package:storage/storage.dart';

typedef ScenarioData = ({File database, List<String> heldBackCsvs});

ScenarioData? _filled;
Directory? _root;
int _copies = 0;

/// A fresh copy of the scenario data in a temporary folder.
Future<ScenarioData> freshData() async {
  final filled = _filled ??= await _fill();
  final folder = Directory('${_root!.path}/${++_copies}')..createSync();
  File copy(String path) => File(path).copySync('${folder.path}/${File(path).uri.pathSegments.last}');
  return (database: copy(filled.database.path), heldBackCsvs: [for (final csv in filled.heldBackCsvs) copy(csv).path]);
}

/// Deletes every copy; called once the test file is done.
void deleteScenarioData() {
  try {
    _root?.deleteSync(recursive: true);
  } on FileSystemException {
    // Still held for a moment on Windows: it is the temporary folder.
  }
  _root = null;
  _filled = null;
}

Future<ScenarioData> _fill() async {
  final root = _root = Directory.systemTemp.createTempSync('expenses-scenarios-');
  final file = File('${root.path}/expenses.sqlite');
  final db = ExpenseDatabase(NativeDatabase(file));
  final csvs = await fillShowcaseDatabase(db, couple);
  // Closed before it is copied: nothing left in a journal next to it.
  await db.close();
  return (
    database: file,
    heldBackCsvs: [
      for (final MapEntry(key: name, value: text) in csvs.entries)
        (File('${root.path}/$name')..writeAsStringSync(text)).path,
    ],
  );
}
