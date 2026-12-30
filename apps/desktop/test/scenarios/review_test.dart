// The review queue: bulk choices ask first, undo gives everything back, a click's feedback shows at once.
@TestOn('windows')
library;

import 'package:drift/drift.dart' show Value;
import 'package:expense_desktop/widgets/category_chip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage/storage.dart';

import 'driver.dart';
import 'host.dart';

const _simons = 'Simons';
const _netflix = 'Netflix';
const _picked = 'food.restaurants';

void main() => reviewScenarios();

void reviewScenarios() {
  /// Puts the last [lines] lines of [merchant] back in the queue, as the categorizer's guess. Returns their ids.
  Future<List<String>> toReview(AppDriver app, String merchant, {int lines = 1}) async {
    final ids = [
      for (final v in (await app.savedLines()).where((v) => v.displayName == merchant).take(lines)) v.txn.id,
    ];
    expect(ids, hasLength(lines));
    final update = host.db.update(host.db.transactions)..where((t) => t.id.isIn(ids));
    await app.outside(
      () => update.write(const TransactionsCompanion(needsReview: Value(true), confidence: Value('keyword'))),
    );
    return ids;
  }

  Finder card(String merchant) => find.ancestor(of: find.text(merchant), matching: find.byType(Card));

  Future<Map<String, (String?, bool)>> stored(AppDriver app, List<String> ids) async => {
    for (final v in await app.savedLines())
      if (ids.contains(v.txn.id)) v.txn.id: (v.txn.categoryId, v.txn.needsReview),
  };

  Future<void> undoNewest(AppDriver app) async {
    await app.tester.tap(find.widgetWithText(TextButton, app.l.undo).first);
    await app.settle();
  }

  /// Selects both lines and picks a category for them, up to the question.
  Future<void> bulkPick(AppDriver app) async {
    for (final merchant in [_simons, _netflix]) {
      await app.tap(find.descendant(of: card(merchant), matching: find.byType(Checkbox)), 'checkbox of $merchant');
    }
    app.showsText(app.l.selectedCount(2));
    await app.press(app.l.chooseCategory);
    await app.chooseCategory(_picked);
    app.showsText(app.l.bulkSetQuestion(app.categoryName(_picked), 2));
  }

  scenario('a bulk change is written after its question only, and undone as a whole', (app) async {
    final ids = [...await toReview(app, _simons), ...await toReview(app, _netflix)];
    final before = await stored(app, ids);
    await app.open(AppPage.review);
    await bulkPick(app);
    await app.cancel();
    expect(await stored(app, ids), before, reason: 'Cancel changes nothing');

    await app.press(app.l.chooseCategory);
    await app.chooseCategory(_picked);
    await app.press(app.l.confirm);
    expect((await stored(app, ids)).values, everyElement((_picked, false)));
    app.showsText(app.l.reviewEmpty);

    await undoNewest(app);
    expect(await stored(app, ids), before);
    expect(card(_simons), findsOneWidget, reason: 'back in the queue');
  });

  scenario('undoing a bulk change keeps a later choice', (app) async {
    final simons = (await toReview(app, _simons)).single, netflix = (await toReview(app, _netflix)).single;
    final before = await stored(app, [netflix]);
    await app.open(AppPage.review);
    await bulkPick(app);
    await app.press(app.l.confirm);
    await app.outside(() => app.repo.setCategory(simons, 'food.coffee'));
    await app.settle();
    // Newest first: the later choice, then the bulk change.
    await app.tester.tap(find.widgetWithText(TextButton, app.l.undo).at(1));
    await app.settle();
    expect(await stored(app, [simons]), {simons: ('food.coffee', false)});
    expect(await stored(app, [netflix]), before);
  });

  scenario('"Always use this category" clears the merchant from the queue, undo brings every line back', (app) async {
    final ids = await toReview(app, _netflix, lines: 3);
    final before = await stored(app, ids);
    await app.open(AppPage.review);
    expect(card(_netflix), findsNWidgets(3));
    // Ticked by default here: a choice made in review is remembered.
    await app.tap(
      find.descendant(of: card(_netflix).first, matching: find.byType(CategoryChip)),
      'category of the first line',
    );
    await app.chooseCategory(_picked);
    expect((await stored(app, ids)).values, everyElement((_picked, false)));
    expect((await app.savedMerchant(_netflix)).categoryId, _picked);

    await undoNewest(app);
    expect(await stored(app, ids), before);
    expect((await app.savedMerchant(_netflix)).categoryId, 'subscriptions.streaming');
  });

  // 2026-11-08: "Copied" waited 12 s behind the start-up reminder.
  scenario('copying a name says so at once, over the start-up reminder', (app) async {
    app.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(
      () => app.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await toReview(app, _simons);
    await app.open(AppPage.review);
    app.showsText('to download —');
    await app.pressIcon(app.l.copyForSearch);
    app.showsText('Copied: SIMONS');
    app.showsNoText('to download —');
  });
}
