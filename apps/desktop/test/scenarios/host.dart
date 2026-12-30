// Where scenarios run the app. MemoryHost: Flutter's test engine, no window, test time. The real Windows app can
// be another AppHost: scenarios don't change.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:expense_desktop/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:storage/storage.dart';

abstract class AppHost {
  /// The database of the running app.
  ExpenseDatabase get db;

  Future<void> start(WidgetTester tester, File database);

  /// Lets database work and frames run.
  Future<void> settle(WidgetTester tester);

  /// Runs [work] (files, database) on real time.
  Future<T> outside<T>(WidgetTester tester, Future<T> Function() work);

  /// Removes the app, lets its streams end, then closes the database. In another order the test never ends.
  Future<void> stop(WidgetTester tester);
}

/// The host scenarios use.
AppHost host = MemoryHost();

class MemoryHost implements AppHost {
  ExpenseDatabase? _db;

  @override
  ExpenseDatabase get db => _db!;

  @override
  Future<void> start(WidgetTester tester, File database) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = _db = ExpenseDatabase(NativeDatabase(database));
    // As the app does before its first screen.
    await outside(tester, () => ImportService(db).refreshAutomaticCategories());
    await tester.pumpWidget(appFor(db));
    await settle(tester);
  }

  // Database work runs on real time, widgets on test time: alternate both.
  @override
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  @override
  Future<T> outside<T>(WidgetTester tester, Future<T> Function() work) async {
    late T result;
    // runAsync reports an error of [work] by itself and returns null: a result that may be null is kept apart.
    await tester.runAsync(() async => result = await work());
    return result;
  }

  @override
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await outside(tester, db.close);
    _db = null;
  }
}
