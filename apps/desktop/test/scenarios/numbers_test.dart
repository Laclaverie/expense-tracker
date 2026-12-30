// Figures that were once wrong on screen while every page opened without an error (2026-11-01, B35).
@TestOn('windows')
library;

import 'package:expense_desktop/screens/stats/charts.dart';
import 'package:fl_chart/fl_chart.dart';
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

  // 2026-12-30: the three below.
  scenario('the income of a month missing only its card statement is not called incomplete', (app) async {
    await app.open(AppPage.dashboard);
    app.showsText('Income in September 2026');
    app.showsText('incomplete : Mastercard only until Sep 20');
    expect(find.text(app.l.incomplete), findsNothing, reason: 'the account statement reaches Sep 30');
  });

  scenario('Trends draws the income of a month missing only its card statement', (app) async {
    await app.open(AppPage.statistics);
    await app.press(app.l.tabTrends);
    final title = find.text(app.l.chartIncomeSpending);
    await app.scrollTo(title, 'income and spending chart');
    final card = find.ancestor(of: title, matching: find.byType(ChartCard));
    final chart = app.tester.widget<LineChart>(find.descendant(of: card, matching: find.byType(LineChart))).data;
    final income = chart.lineBarsData[1].spots;
    // The last month is September 2026: card only until Sep 20, account complete. June has no account statement.
    final september = income.length - 1;
    expect(income[september].isNull(), isFalse, reason: 'September');
    expect(income[september].y, greaterThan(4000), reason: 'two pays');
    expect(income[september - 3].isNull(), isTrue, reason: 'June');

    // No savings rate for September: part of its spending is missing.
    String tooltip(int month) => chart.lineTouchData.touchTooltipData
        .getTooltipItems([for (final (i, bar) in chart.lineBarsData.indexed) LineBarSpot(bar, i, bar.spots[month])])
        .map((t) => t!.text)
        .join();
    expect(tooltip(september), allOf(contains('September 2026 (incomplete)'), isNot(contains(app.l.savingsRate))));
    expect(tooltip(september - 1), contains(app.l.savingsRate));
  });

  scenario('after an import, the app shows the month it brought', (app) async {
    await app.open(AppPage.dashboard);
    app.showsText('Income in September 2026');
    await app.importFiles();
    await app.open(AppPage.dashboard);
    app.showsText('Income in October 2026');
  });

  scenario('importing nothing new keeps the month being looked at', (app) async {
    await app.importFiles();
    await app.open(AppPage.dashboard);
    await app.showMonth(DateTime(2026, 7));
    await app.importFiles();
    await app.open(AppPage.dashboard);
    app.showsText('Income in July 2026');
  });

  scenario('a day without purchases between a statement and the next export leaves no gap', (app) async {
    await app.importFiles();
    await app.open(AppPage.dashboard);
    await app.showMonth(DateTime(2026, 9));
    app.showsNoText(app.l.incomplete);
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
