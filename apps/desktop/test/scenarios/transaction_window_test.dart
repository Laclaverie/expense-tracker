// The transaction window: what is chosen shows at once, Save writes it, Cancel leaves the line as it was.
// 2026-12-30: the window kept the old category on screen, and wrote the new one before Save.
@TestOn('windows')
library;

import 'package:core/core.dart' show TransactionKind;
import 'package:expense_desktop/widgets/category_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'driver.dart';

const _shop = 'Simons';
final _day = DateTime(2026, 9, 18);
const _before = 'shopping.clothing';
const _after = 'food.restaurants';

void main() => transactionWindowScenarios();

void transactionWindowScenarios() {
  Future<void> openWindow(AppDriver app) async {
    await app.open(AppPage.transactions);
    await app.openTransaction(_shop, date: _day);
    app.showsCategory(_before);
  }

  scenario('a picked category shows at once and is written by Save only', (app) async {
    await openWindow(app);
    await app.pickCategory(_after);
    app.showsCategory(_after);
    await app.savedCategory(_shop, _before, date: _day);
    await app.save();
    app.windowOpen(false);
    await app.savedCategory(_shop, _after, date: _day);
  });

  scenario('Cancel drops the category, the type and the note', (app) async {
    await openWindow(app);
    await app.pickCategory(_after);
    await app.pickKind(TransactionKind.refund);
    await app.type(app.l.note, 'team lunch');
    await app.cancel();
    app.windowOpen(false);
    final t = (await app.saved(_shop, date: _day)).txn;
    expect((t.categoryId, t.kind, t.note), (_before, 'expense', null));
  });

  scenario('a picked type shows, the window stays open, Save writes it with the note', (app) async {
    await openWindow(app);
    await app.pickKind(TransactionKind.refund);
    app.windowOpen(true);
    final kinds = app.inWindow(find.byType(DropdownButton<TransactionKind>));
    expect(app.tester.widget<DropdownButton<TransactionKind>>(kinds).value, TransactionKind.refund);
    await app.type(app.l.note, 'returned');
    await app.save();
    final t = (await app.saved(_shop, date: _day)).txn;
    expect((t.categoryId, t.kind, t.note), (_before, 'refund', 'returned'));
  });

  scenario('"Always use this category" waits for Save too', (app) async {
    Future<String?> remembered() async => (await app.saved(_shop, date: _day)).merchant!.categoryId;
    await openWindow(app);
    await app.pickCategory(_after, remember: true);
    expect(await remembered(), _before);
    await app.save();
    expect(await remembered(), _after);
  });

  scenario('Split starts from the category just picked', (app) async {
    await openWindow(app);
    await app.pickCategory(_after);
    await app.press(app.l.split);
    app.showsText(app.l.splitTitle);
    app.showsCategory(_after);
  });

  scenario('the chip of a split line replaces the window by the split editor', (app) async {
    final line = await app.saved(_shop, date: _day);
    await app.outside(() => app.repo.setSplits(line.txn.id, [(_before, 5000), (_after, line.txn.amount.abs() - 5000)]));
    await app.open(AppPage.transactions);
    await app.openTransaction(_shop, date: _day);
    await app.tester.tap(app.inWindow(find.byType(CategoryChip)));
    await app.settle();
    app.showsText(app.l.splitTitle);
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'no outdated window left underneath');
  });
}
