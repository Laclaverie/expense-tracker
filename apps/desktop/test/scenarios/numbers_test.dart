// Figures that were once wrong on screen while every page opened without an error (2026-11-01, B35).
@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'driver.dart';

void main() => numbersScenarios();

void numbersScenarios() {
  // The rent, on an account statement ending Sept 30, looked stopped once a card export reached Oct 20.
  scenario('the rent stays an active payment after a more recent card import', (app) async {
    await app.importFiles();
    await app.open(AppPage.statistics);
    await app.press(app.l.tabRecurring);
    final rent = find.text('Martin Lavoie');
    await app.waitFor(rent, 'the rent');
    // Stopped payments are listed greyed.
    expect(
      find.ancestor(of: rent, matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1)),
      findsNothing,
    );
  });

  scenario('the income of a month without its account statement says "incomplete"', (app) async {
    await app.importFiles();
    await app.open(AppPage.dashboard);
    await app.showMonth(DateTime(2026, 10));
    app.showsText('Income in October 2026');
    expect(find.text(app.l.incomplete), findsOneWidget);
    await app.showMonth(DateTime(2026, 8));
    expect(find.text(app.l.incomplete), findsNothing);
  });

  scenario('Transactions lists every month; picking one narrows to it', (app) async {
    await app.open(AppPage.transactions);
    final all = (await app.savedLines()).where((v) => v.account.type != 'cash').length;
    app.showsText(app.l.transactionCount(all));
    await app.showMonth(DateTime(2026, 8));
    final august = (await app.savedLines()).where(
      (v) => v.account.type != 'cash' && v.txn.date.year == 2026 && v.txn.date.month == 8,
    );
    app.showsText(app.l.transactionCount(august.length));
  });
}
