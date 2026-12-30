// A cash expense typed by hand: complete before Save, in the cash wallet after it, nowhere after Cancel.
@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';

import 'driver.dart';

const _shop = 'Acme Cafe';

void main() => cashExpenseScenarios();

void cashExpenseScenarios() {
  Future<void> fill(AppDriver app) async {
    await app.open(AppPage.accounts);
    await app.press(app.l.addCashExpense);
    expect(app.canSave, isFalse, reason: 'empty');
    await app.type(app.l.amount, '12.50');
    expect(app.canSave, isFalse, reason: 'no category');
    await app.press(app.l.chooseCategory);
    await app.chooseCategory('food.coffee');
    app.showsCategory('food.coffee');
    expect(app.canSave, isTrue);
    await app.type(app.l.merchantOptional, _shop);
    await app.type(app.l.note, 'with Sam');
  }

  scenario('Save writes it in the cash wallet, where Transactions lists it', (app) async {
    await fill(app);
    await app.save();
    app.windowOpen(false);
    final v = await app.saved(_shop, date: DateTime(2026, 10, 24));
    expect((v.account.type, v.account.currency), ('cash', 'CAD'));
    expect((v.txn.amount, v.txn.kind, v.txn.categoryId, v.txn.note), (-1250, 'expense', 'food.coffee', 'with Sam'));

    await app.open(AppPage.transactions);
    expect(app.line(_shop), findsNothing, reason: 'the bank, not the wallet');
    await app.press(app.l.scopeCash('CAD'));
    expect(app.line(_shop, date: DateTime(2026, 10, 24)), findsOneWidget);
  });

  scenario('Cancel writes nothing', (app) async {
    final before = (await app.savedLines()).length;
    await fill(app);
    await app.cancel();
    app.windowOpen(false);
    expect((await app.savedLines()).length, before);
  });
}
