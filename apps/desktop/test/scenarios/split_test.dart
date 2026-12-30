// Splitting a line: parts must add up before Save, Cancel writes nothing.
@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'driver.dart';

const _shop = 'IGA'; // 67.88 $
final _day = DateTime(2026, 9, 15);

void main() => splitScenarios();

void splitScenarios() {
  Future<void> openSplit(AppDriver app) async {
    await app.open(AppPage.transactions);
    await app.openTransaction(_shop, date: _day);
    await app.press(app.l.split);
    app.showsText(app.l.splitTitle);
  }

  Finder amount(AppDriver app, int part) => app.inWindow(find.byType(TextField)).at(part);

  Future<void> enter(AppDriver app, int part, String text) async {
    await app.tester.enterText(amount(app, part), text);
    await app.settle();
  }

  bool canSave(AppDriver app) =>
      app.tester.widget<FilledButton>(app.inWindow(find.widgetWithText(FilledButton, app.l.save))).enabled;

  Future<List<(String, int)>> parts(AppDriver app) async => [
    for (final s in (await app.saved(_shop, date: _day)).splits) (s.categoryId, s.amount),
  ];

  scenario('the second part takes the rest; Save writes both', (app) async {
    await openSplit(app);
    await enter(app, 0, '40.00');
    expect(app.tester.widget<TextField>(amount(app, 1)).controller!.text, '27.88');
    expect(canSave(app), isFalse, reason: 'the second part has no category');
    await app.press(app.l.chooseCategory);
    await app.chooseCategory('housing.supplies');
    app.showsCategory('housing.supplies');
    await app.save();
    expect(await parts(app), [('food.groceries', -4000), ('housing.supplies', -2788)]);
  });

  scenario('parts that do not add up cannot be saved; Cancel writes nothing', (app) async {
    await openSplit(app);
    await enter(app, 0, '40.00');
    await app.press(app.l.chooseCategory);
    await app.chooseCategory('housing.supplies');
    await app.press(app.l.splitAddPart);
    await app.press(app.l.chooseCategory);
    await app.chooseCategory('food.coffee');
    await enter(app, 2, '5.00');
    expect(canSave(app), isFalse);
    await enter(app, 1, '22.88');
    expect(canSave(app), isTrue);
    await app.cancel();
    expect(await parts(app), isEmpty);
  });

  scenario('Remove split gives the line back whole', (app) async {
    final line = await app.saved(_shop, date: _day);
    await app.outside(() => app.repo.setSplits(line.txn.id, [('food.groceries', 4000), ('housing.supplies', 2788)]));
    await app.open(AppPage.transactions);
    await app.openTransaction(_shop, date: _day);
    await app.press(app.l.split);
    await app.press(app.l.splitRemove);
    final after = await app.saved(_shop, date: _day);
    expect(after.splits, isEmpty);
    expect(after.txn.categoryId, 'food.groceries');
  });
}
