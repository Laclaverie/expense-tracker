// The transaction window: what is chosen shows at once, Save writes it, Cancel leaves the line as it was.
import 'dart:io';

import 'package:core/core.dart' show TransactionKind;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:expense_desktop/main.dart';
import 'package:expense_desktop/widgets/category_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage/storage.dart';

import 'screens_smoke_test.dart' show demoDatabase;

const _shop = 'Acme Corp';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // Real UI font as the smoke test: the placeholder font overflows the shell.
  setUpAll(() async {
    final font = File('${Platform.environment['WINDIR'] ?? 'C:/Windows'}/Fonts/segoeui.ttf');
    if (!font.existsSync()) return;
    final loader = FontLoader('Roboto')..addFont(font.readAsBytes().then((b) => ByteData.view(b.buffer)));
    await loader.load();
  });

  late ExpenseDatabase db;
  late String txnId;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Drops the tree and lets drift's stream-closing timers run before the test ends.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Finder inWindow(Finder f) => find.descendant(of: find.byType(AlertDialog), matching: f);

  Future<Txn> stored(WidgetTester tester) async =>
      (await tester.runAsync(() => (db.select(db.transactions)..where((t) => t.id.equals(txnId))).getSingle()))!;

  /// Opens the window of a made-up groceries purchase from the Transactions page.
  Future<void> openWindow(WidgetTester tester, {bool split = false}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = (await tester.runAsync(demoDatabase))!;
    addTearDown(() => tester.runAsync(db.close));
    await tester.runAsync(() async {
      final repo = ExpenseRepository(db);
      final account = (await db.select(db.accounts).get()).firstWhere((a) => a.institution == 'desjardins');
      txnId = await repo.addManual(
        accountId: account.id,
        date: DateTime(2026, 10, 1),
        amount: 5000,
        categoryId: 'food.groceries',
        merchantName: _shop,
      );
      if (split) await repo.setSplits(txnId, [('food.groceries', 3000), ('food.restaurants', 2000)]);
    });
    await tester.pumpWidget(appFor(db));
    await settle(tester);
    await tester.tap(find.text('Transactions').first);
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, _shop);
    await settle(tester);
    await tester.tap(find.text(_shop).last);
    await settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
  }

  /// Opens the picker from the window and picks Restaurants.
  Future<void> pickRestaurants(WidgetTester tester, {bool remember = false}) async {
    await tester.tap(inWindow(find.byType(CategoryChip)));
    await settle(tester);
    if (remember) {
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
    }
    await tester.tap(find.widgetWithText(ChoiceChip, 'Restaurants').last);
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(inWindow(find.text(label)));
    await settle(tester);
  }

  testWidgets('a picked category shows at once and is written by Save only', (tester) async {
    await openWindow(tester);
    await pickRestaurants(tester);
    expect(inWindow(find.text('Restaurants')), findsOneWidget);
    expect(inWindow(find.text('Groceries')), findsNothing);
    expect((await stored(tester)).categoryId, 'food.groceries');

    await press(tester, 'Save');
    expect(find.byType(AlertDialog), findsNothing);
    expect((await stored(tester)).categoryId, 'food.restaurants');
    await finish(tester);
  });

  testWidgets('Cancel drops the category, the type and the note', (tester) async {
    await openWindow(tester);
    await pickRestaurants(tester);
    await tester.tap(inWindow(find.byType(DropdownButton<TransactionKind>)));
    await settle(tester);
    await tester.tap(find.text('Refund').last);
    await settle(tester);
    await tester.enterText(inWindow(find.byType(TextField)), 'team lunch');
    await press(tester, 'Cancel');

    final t = await stored(tester);
    expect((t.categoryId, t.kind, t.note), ('food.groceries', 'expense', null));
    await finish(tester);
  });

  testWidgets('a picked type shows, the window stays open, Save writes it with the note', (tester) async {
    await openWindow(tester);
    await tester.tap(inWindow(find.byType(DropdownButton<TransactionKind>)));
    await settle(tester);
    await tester.tap(find.text('Refund').last);
    await settle(tester);
    expect(
      tester.widget<DropdownButton<TransactionKind>>(inWindow(find.byType(DropdownButton<TransactionKind>))).value,
      TransactionKind.refund,
    );
    await tester.enterText(inWindow(find.byType(TextField)), 'returned');
    await press(tester, 'Save');

    final t = await stored(tester);
    expect((t.categoryId, t.kind, t.note), ('food.groceries', 'refund', 'returned'));
    await finish(tester);
  });

  testWidgets('"Always use this category" waits for Save too', (tester) async {
    Future<String?> remembered() async =>
        (await tester.runAsync(() async => (await db.select(db.merchants).get()).firstWhere((m) => m.name == _shop)))!
            .categoryId;

    await openWindow(tester);
    await pickRestaurants(tester, remember: true);
    expect(await remembered(), isNull);
    await press(tester, 'Save');
    expect(await remembered(), 'food.restaurants');
    await finish(tester);
  });

  testWidgets('Split starts from the category just picked', (tester) async {
    await openWindow(tester);
    await pickRestaurants(tester);
    await press(tester, 'Split');
    expect(find.textContaining('Split across categories'), findsOneWidget);
    expect(inWindow(find.text('Restaurants')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('the chip of a split line replaces the window by the split editor', (tester) async {
    await openWindow(tester, split: true);
    await tester.tap(inWindow(find.byType(CategoryChip)));
    await settle(tester);
    expect(find.textContaining('Split across categories'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'no outdated window left underneath');
    await finish(tester);
  });
}
