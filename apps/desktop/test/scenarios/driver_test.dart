// The scenario driver itself: it must fail loudly, never pick at random, and read what is really stored.
@TestOn('windows')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'data.dart';
import 'driver.dart';

Matcher _failsWith(String text) => throwsA(isA<TestFailure>().having((f) => f.message, 'message', contains(text)));

void main() {
  scenario('an ambiguous merchant fails and says so', (app) async {
    await app.open(AppPage.transactions);
    await expectLater(() => app.openTransaction('Netflix'), _failsWith('Netflix'));
  });

  scenario('a missing control fails with its name', (app) async {
    await expectLater(() => app.press('No such button'), _failsWith('No such button'));
  });

  scenario('a disabled button fails instead of doing nothing', (app) async {
    await app.open(AppPage.targets);
    await app.press('Add target');
    await expectLater(() => app.save(), _failsWith('disabled'));
    await app.cancel();
  });

  scenario('saved reads after a write still under way', (app) async {
    final day = DateTime(2026, 9, 18);
    final line = await app.saved('Simons', date: day);
    unawaited(app.repo.setCategory(line.txn.id, 'food.restaurants'));
    expect((await app.saved('Simons', date: day)).txn.categoryId, 'food.restaurants');
  });

  test('each scenario gets its own copy', tags: 'scenario', () async {
    expect((await freshData()).database.path, isNot((await freshData()).database.path));
  });
}
