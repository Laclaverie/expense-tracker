// Targets: what is saved is what the page shows; Cancel and an empty amount change nothing.
@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'driver.dart';
import 'host.dart';

const _restaurants = 'food.restaurants'; // 250 $ a month in the made-up data
const _coffee = 'food.coffee';

void main() => targetsScenarios();

void targetsScenarios() {
  Future<List<(String, int)>> stored(AppDriver app, String category) async {
    await app.settle();
    final rows = await app.outside(() => host.db.select(host.db.targets).get());
    return [
      for (final t in rows)
        if (t.categoryId == category) (t.period, t.amount),
    ];
  }

  Finder card(AppDriver app, String category) =>
      find.ancestor(of: find.text(app.categoryName(category)), matching: find.byType(Card));

  Finder inCard(AppDriver app, String category, Finder f) => find.descendant(of: card(app, category), matching: f);

  scenario('a new amount shows and is stored by Save, not by Cancel', (app) async {
    await app.open(AppPage.targets);
    final edit = inCard(app, _restaurants, find.byTooltip(app.l.edit));
    await app.tap(edit, 'edit restaurants');
    await app.type(app.l.amount, '300');
    await app.cancel();
    expect(inCard(app, _restaurants, find.textContaining(r'of $250.00')), findsOneWidget);
    expect(await stored(app, _restaurants), [('month', 25000)]);

    await app.tap(edit, 'edit restaurants');
    await app.type(app.l.amount, '300');
    await app.save();
    expect(inCard(app, _restaurants, find.textContaining(r'of $300.00')), findsOneWidget);
    expect(await stored(app, _restaurants), [('month', 30000)]);
  });

  scenario('a weekly target is added, then deleted', (app) async {
    await app.open(AppPage.targets);
    await app.press(app.l.addTarget);
    expect(app.canSave, isFalse, reason: 'no amount yet');
    await app.press(app.l.allSpending);
    await app.chooseCategory(_coffee);
    app.showsCategory(_coffee);
    await app.press(app.l.period_week);
    await app.type(app.l.amount, '20');
    await app.save();
    expect(await stored(app, _coffee), [('week', 2000)]);
    await app.scrollTo(card(app, _coffee), 'coffee target');
    expect(inCard(app, _coffee, find.text(app.l.period_week)), findsOneWidget);
    expect(inCard(app, _coffee, find.textContaining(r'of $20.00')), findsOneWidget);

    await app.tap(inCard(app, _coffee, find.byTooltip(app.l.delete)), 'delete coffee');
    expect(card(app, _coffee), findsNothing);
    expect(await stored(app, _coffee), isEmpty);
    expect(await stored(app, _restaurants), [('month', 25000)], reason: 'the others stay');
  });
}
