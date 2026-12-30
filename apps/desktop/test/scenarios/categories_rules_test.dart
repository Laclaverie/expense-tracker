// Categories & rules: a new name shows everywhere, rules and remembered merchants come and go one at a time.
@TestOn('windows')
library;

import 'package:expense_desktop/widgets/category_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage/storage.dart';

import 'driver.dart';
import 'host.dart';

void main() => categoriesRulesScenarios();

void categoriesRulesScenarios() {
  Future<(String, String)> names(AppDriver app, String id) async {
    await app.settle();
    final rows = await app.outside(() => host.db.select(host.db.categories).get());
    final c = rows.singleWhere((c) => c.id == id);
    return (c.nameFr, c.nameEn);
  }

  Future<List<RuleRow>> rules(AppDriver app) async {
    await app.settle();
    return app.outside(() => host.db.select(host.db.rules).get());
  }

  Finder tile(String title) => find.ancestor(of: find.text(title), matching: find.byType(ListTile));

  scenario('a renamed category shows its new name in Transactions; Cancel keeps the old one', (app) async {
    const id = 'food.restaurants';
    await app.open(AppPage.categories);
    await app.press('Restaurants');
    await app.type(app.l.nameEn, 'Dining out');
    await app.cancel();
    expect(await names(app, id), ('Restaurants', 'Restaurants'));

    await app.press('Restaurants');
    await app.type(app.l.nameEn, 'Dining out');
    await app.save();
    expect(await names(app, id), ('Restaurants', 'Dining out'));
    expect(find.widgetWithText(ActionChip, 'Dining out'), findsOneWidget);

    await app.open(AppPage.transactions);
    await app.type(app.l.search, 'Bistro Du Parc');
    expect(find.widgetWithText(CategoryChip, 'Dining out'), findsWidgets);
    expect(find.widgetWithText(CategoryChip, 'Restaurants'), findsNothing);
  });

  scenario('a rule is added once its category is chosen, then deleted', (app) async {
    final summary = app.l.ruleSummary('ACME', app.categoryName('shopping.online'));
    Future<void> typeRule() async {
      await app.press(app.l.addRule);
      await app.type(app.l.ruleContains, 'ACME');
    }

    await app.open(AppPage.categories);
    await typeRule();
    await app.cancel();
    app.windowOpen(false);
    expect(await rules(app), isEmpty, reason: 'cancelled while typing');

    await typeRule();
    await app.press(app.l.chooseCategory);
    await app.cancel();
    app.windowOpen(false);
    expect(await rules(app), isEmpty, reason: 'cancelled while choosing the category');

    await typeRule();
    await app.press(app.l.chooseCategory);
    await app.chooseCategory('shopping.online');
    expect([for (final r in await rules(app)) (r.descriptionContains, r.categoryId)], [('ACME', 'shopping.online')]);
    expect(tile(summary), findsOneWidget);

    await app.tap(find.descendant(of: tile(summary), matching: find.byTooltip(app.l.delete)), 'delete the rule');
    expect(tile(summary), findsNothing);
    expect(await rules(app), isEmpty);
  });

  scenario('forgetting a merchant keeps its past lines and the other merchants', (app) async {
    final day = DateTime(2026, 9, 18);
    final simons = app.l.merchantRule('Simons', app.categoryName('shopping.clothing'));
    await app.open(AppPage.categories);
    await app.type(app.l.searchRules, 'simons');
    await app.tap(find.descendant(of: tile(simons), matching: find.byTooltip(app.l.delete)), 'forget Simons');
    expect(tile(simons), findsNothing);
    expect((await app.savedMerchant('Simons')).categoryId, isNull);
    await app.savedCategory('Simons', 'shopping.clothing', date: day);
    expect((await app.savedMerchant('Netflix')).categoryId, 'subscriptions.streaming');
  });
}
