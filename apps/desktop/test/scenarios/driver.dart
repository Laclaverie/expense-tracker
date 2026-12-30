// Scenarios: what a person does in the app, as commands. Steps find a control by its label and press it, like a
// person; they never call its callback, so a covered or disabled button fails.
//
//   scenario('Cancel keeps the category', (app) async {
//     await app.open(AppPage.transactions);
//     await app.openTransaction('Simons', date: DateTime(2026, 9, 18));
//     await app.pickCategory('food.restaurants');
//     app.showsCategory('food.restaurants');
//     await app.cancel();
//     await app.savedCategory('Simons', 'shopping.clothing', date: DateTime(2026, 9, 18));
//   });
//
// Check both what the screen shows (shows…) and what is stored (saved…).
import 'dart:async';
import 'dart:io';

import 'package:core/core.dart' show TransactionKind, appClock;
import 'package:demo/src/showcase.dart' show demoToday;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:expense_desktop/app_state.dart';
import 'package:expense_desktop/l10n/app_localizations.dart';
import 'package:expense_desktop/screens/import_screen.dart';
import 'package:expense_desktop/style.dart';
import 'package:expense_desktop/widgets/category_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:storage/storage.dart';

import 'data.dart';
import 'host.dart';

var _prepared = false;

/// Once per test file: real UI font (the placeholder one overflows the shell), data deleted at the end.
void _prepare() {
  if (_prepared) return;
  _prepared = true;
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() async {
    final font = File('${Platform.environment['WINDIR'] ?? 'C:/Windows'}/Fonts/segoeui.ttf');
    if (!font.existsSync()) return;
    final loader = FontLoader('Roboto')..addFont(font.readAsBytes().then((b) => ByteData.view(b.buffer)));
    await loader.load();
  });
  tearDownAll(deleteScenarioData);
}

/// A scenario on the whole app and its own copy of the made-up couple's data, in English, on [demoToday].
void scenario(String name, Future<void> Function(AppDriver app) body) {
  _prepare();
  testWidgets(name, tags: 'scenario', (tester) async {
    final clock = appClock;
    appClock = () => DateTime(demoToday.year, demoToday.month, demoToday.day, 12);
    addTearDown(() => appClock = clock);
    // A press on a covered control is a failure, not a warning.
    WidgetController.hitTestWarningShouldBeFatal = true;
    addTearDown(() => WidgetController.hitTestWarningShouldBeFatal = false);

    final data = await host.outside(tester, freshData);
    await host.start(tester, data.database);
    final app = AppDriver._(tester, data);
    try {
      app._context.read<AppState>().locale = const Locale('en');
      await app.settle();
      await body(app);
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
    } finally {
      await host.stop(tester);
    }
  });
}

enum AppPage { dashboard, statistics, transactions, review, targets, import, accounts, categories }

class AppDriver {
  AppDriver._(this.tester, this.data) : repo = ExpenseRepository(host.db);

  final WidgetTester tester;
  final ScenarioData data;

  /// To prepare a scenario or read what is stored, never in place of a step.
  final ExpenseRepository repo;

  final AppLocalizations l = lookupAppLocalizations(const Locale('en'));

  static const _limit = 40;

  BuildContext get _context => tester.element(find.byType(Scaffold).first);

  String categoryName(String? id) => _context.read<CategoryIndex>().name(_context, id);

  Future<void> settle() => host.settle(tester);

  Future<T> outside<T>(Future<T> Function() work) => host.outside(tester, work);

  // ------------------------------------------------------------------- finding

  bool get _windowIsOpen => find.byType(AlertDialog).evaluate().isNotEmpty;

  /// [f] inside the top window.
  Finder inWindow(Finder f) => find.descendant(of: find.byType(AlertDialog).last, matching: f);

  /// [f] in the top window when one is open, else on the page.
  Finder here(Finder f) => _windowIsOpen ? inWindow(f) : f;

  /// Waits until [f] matches, then fails naming [what].
  Future<void> waitFor(Finder f, String what) async {
    for (var i = 0; i < _limit; i++) {
      if (f.evaluate().isNotEmpty) return;
      await settle();
    }
    fail('Not found: $what');
  }

  /// The only control [f] matches: none or several fails, naming [what].
  Future<Finder> _only(Finder f, String what) async {
    // A short wait: a control that must be there already is, or is about to be.
    for (var i = 0; i < 3 && f.evaluate().isEmpty; i++) {
      await settle();
    }
    final count = f.evaluate().length;
    if (count != 1) fail('$what: expected one, found $count');
    return f;
  }

  /// Presses the only control [f] matches; [what] names it in a failure.
  Future<void> tap(Finder f, String what) async {
    final one = await _only(f, what);
    final button = find.ancestor(of: one, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
    if (button.evaluate().isNotEmpty && !tester.widget<ButtonStyleButton>(button.first).enabled) {
      fail('$what is disabled');
    }
    await tester.ensureVisible(one);
    await tester.tap(one);
    await settle();
  }

  // --------------------------------------------------------------------- steps

  Future<void> open(AppPage page) async {
    final label = switch (page) {
      AppPage.dashboard => l.navDashboard,
      AppPage.statistics => l.navStats,
      AppPage.transactions => l.navTransactions,
      AppPage.review => l.navReview,
      AppPage.targets => l.navTargets,
      AppPage.import => l.navImport,
      AppPage.accounts => l.navAccounts,
      AppPage.categories => l.navCategories,
    };
    await tap(find.descendant(of: find.byType(NavigationRail), matching: find.text(label)), 'page "$label"');
  }

  /// The line of [merchant] (on [date]) in the list on screen.
  Finder line(String merchant, {DateTime? date}) {
    var row = find.ancestor(of: find.text(merchant), matching: find.byType(InkWell));
    if (date != null) {
      final day = shortDate(_context, date);
      row = find.ancestor(of: find.text(day), matching: row);
    }
    return row;
  }

  /// Searches [merchant] on the Transactions page and opens its line; several lines need a [date].
  Future<void> openTransaction(String merchant, {DateTime? date}) async {
    await tester.enterText(find.widgetWithText(TextField, l.search), merchant);
    await settle();
    await tap(line(merchant, date: date), 'line "$merchant"${date == null ? '' : ' on $date'}');
    windowOpen(true);
  }

  /// Presses the button, chip or item called [label], in the top window when one is open.
  Future<void> press(String label) => tap(here(find.text(label)), '"$label"');

  /// Presses the icon button whose tooltip is [tooltip].
  Future<void> pressIcon(String tooltip) => tap(here(find.byTooltip(tooltip)), 'button "$tooltip"');

  /// Scrolls the page down until [f] is built and in sight.
  Future<void> scrollTo(Finder f, String what) async {
    final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable));
    if (f.evaluate().isEmpty) await tester.scrollUntilVisible(f, 300, scrollable: list.first, maxScrolls: 60);
    await _only(f, what);
    await tester.ensureVisible(f);
    await settle();
  }

  Future<void> save() => press(l.save);

  Future<void> cancel() => press(l.cancel);

  Future<void> type(String fieldLabel, String text) async {
    final field = here(
      find.byWidgetPredicate(
        (w) => w is TextField && (w.decoration?.labelText == fieldLabel || w.decoration?.hintText == fieldLabel),
      ),
    );
    await tester.enterText(await _only(field, 'field "$fieldLabel"'), text);
    await settle();
  }

  /// Chooses [id] in the open category picker, by searching its name.
  Future<void> chooseCategory(String id, {bool remember = false}) async {
    expect(find.text(l.chooseCategory), findsWidgets, reason: 'the category picker is open');
    final name = categoryName(id);
    if (remember) await tap(inWindow(find.byType(CheckboxListTile)), '"always use this category"');
    await type(l.categorySearchHint, name);
    bool named(Widget label) => switch (label) {
      Text(:final data?) => data == name,
      Text(textSpan: TextSpan(:final text)) => text == name,
      _ => false,
    };
    await tap(inWindow(find.byWidgetPredicate((w) => w is ChoiceChip && named(w.label))), 'category "$name"');
  }

  /// Changes the category of the open transaction window.
  Future<void> pickCategory(String id, {bool remember = false}) async {
    await tap(inWindow(find.byType(CategoryChip)), 'category of the window');
    await chooseCategory(id, remember: remember);
  }

  Future<void> pickKind(TransactionKind kind) async {
    await tap(inWindow(find.byType(DropdownButton<TransactionKind>)), 'type of the window');
    // The closed list keeps its own copy of the item under the open one.
    await tester.tap(find.text(kindLabel(l, kind.name)).last);
    await settle();
  }

  /// Moves the top bar to [month].
  Future<void> showMonth(DateTime month) async {
    final state = _context.read<AppState>();
    int away() => (month.year - state.month.year) * 12 + month.month - state.month.month;
    for (var i = 0; i < 36 && away() != 0; i++) {
      await tap(find.byIcon(away() < 0 ? Icons.chevron_left : Icons.chevron_right), 'month arrow');
    }
    expect(away(), 0, reason: 'the top bar shows $month');
  }

  /// Drops [paths] (the held-back card exports by default) on the Import page.
  Future<void> importFiles([List<String>? paths]) async {
    await open(AppPage.import);
    final state = tester.state<ImportScreenState>(find.byType(ImportScreen));
    // Not awaited: the import waits on streams the widgets read on test time, so both clocks must move.
    var done = false;
    unawaited(state.importPaths(paths ?? data.heldBackCsvs).whenComplete(() => done = true));
    for (var i = 0; i < _limit && !done; i++) {
      await settle();
    }
    expect(done, isTrue, reason: 'import finished');
    await settle();
  }

  // -------------------------------------------------------------------- screen

  void windowOpen(bool open) => expect(_windowIsOpen, open, reason: open ? 'a window is open' : 'no window is open');

  void showsText(String text) => expect(here(find.textContaining(text)), findsWidgets);

  void showsNoText(String text) => expect(here(find.textContaining(text)), findsNothing);

  /// The top window shows category [id].
  void showsCategory(String id) =>
      expect(inWindow(find.text(categoryName(id))), findsOneWidget, reason: 'the window shows $id');

  /// Whether the Save button of the top window can be pressed.
  bool get canSave => tester.widget<FilledButton>(inWindow(find.widgetWithText(FilledButton, l.save))).enabled;

  // -------------------------------------------------------------------- stored

  /// The stored line of [merchant] (on [date]), once pending writes are done.
  Future<TxnView> saved(String merchant, {DateTime? date}) async {
    await settle();
    final lines = [
      for (final v in await savedLines())
        if (v.displayName == merchant)
          if (date == null || (v.txn.date.year, v.txn.date.month, v.txn.date.day) == (date.year, date.month, date.day))
            v,
    ];
    if (lines.length != 1) fail('stored line "$merchant": expected one, found ${lines.length}');
    return lines.single;
  }

  /// Every stored line.
  Future<List<TxnView>> savedLines() async {
    await settle();
    return outside(() => repo.watchTransactions(const TxnFilter()).first);
  }

  Future<void> savedCategory(String merchant, String id, {DateTime? date}) async =>
      expect((await saved(merchant, date: date)).txn.categoryId, id, reason: 'stored category of $merchant');

  Future<Merchant> savedMerchant(String name) async {
    await settle();
    return (await outside(() => host.db.select(host.db.merchants).get())).singleWhere((m) => m.name == name);
  }
}
