# Desktop scenarios Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Editing flows of the desktop app are checked by scenarios made of commands, run before each push, without an AI and never on GitHub.

**Architecture:** An `AppDriver` over Flutter's `WidgetTester` runs the whole app (`appFor`) on a copy of the made-up couple's database. Scenarios are tagged `scenario`: a `pre-push` hook runs them, the GitHub workflow excludes them. An `AppHost` hides whether the app runs in memory or as the real Windows app.

**Tech Stack:** Flutter 3.50.3, `flutter_test`, drift, `packages/demo`, PowerShell, git hooks, later `integration_test`.

**Spec:** `docs/superpowers/specs/2026-12-30-desktop-scenarios-design.md`

## Global Constraints

- Flutter: the one `tools\find-flutter.ps1` prints. Others on PATH are older and fail.
- Made-up data only. Never open `%APPDATA%\dev.lasagna\expense-tracker` or a real statement.
- Steps find a control by its label and press it; never call its callback, never use coordinates.
- Pages and categories are given by id; labels come from the ARB strings and category names. App in English.
- Scenarios never run on GitHub. Never `git push --no-verify`. Push only when the owner asks.
- `dart format -l 120`, `flutter analyze --fatal-infos` clean. Conventional commit messages.
- Stop only processes the task started; the owner's release app may be open.
- Existing behaviour: a scenario that passes at once must be seen failing once, by breaking the app code it protects locally and restoring it with `git diff` empty on `lib/` afterwards. A real bug: own commit; unclear expected behaviour: ask the owner.

## Review Focus

1. Cancel looks fine, then a late write lands: `saved…` lets the app settle before it reads. Pinned in Task 1.
2. Two lines of the same merchant: `openTransaction` without a date must fail, not pick one. Pinned in Task 1.
3. First push of a new branch, deleted branch, or nothing new to push: the hook must not crash or test for nothing. Pinned in Task 2.
4. Pushing with uncommitted changes, or a branch that is not checked out: what is tested is not what is pushed; the hook says so. Pinned in Task 2.
5. Hook started by git exports `GIT_DIR`, which makes `flutter` read this repository as its own: cleared first. Pinned in Task 2.

## Files

| File | Responsibility |
|---|---|
| `apps/desktop/test/scenarios/host.dart` | `AppHost`, `MemoryHost`: start and stop the app, let time pass |
| `apps/desktop/test/scenarios/driver.dart` | `scenario()`, `AppDriver`, `AppPage` |
| `apps/desktop/test/scenarios/data.dart` | the filled database, copied per scenario |
| `apps/desktop/test/scenarios/<flow>_test.dart` | one flow; `main()` only calls a public `<flow>Scenarios()` so Task 10 can reuse it |
| `apps/desktop/dart_test.yaml` | declares the tag |
| `.githooks/pre-push`, `tools/pre-push.ps1` | the hook, its decision and run |
| `apps/desktop/integration_test/app_test.dart`, `tools/test-app.ps1`, `test-app.bat` | the real Windows app (Tasks 9–10) |

---

### Task 1: Driver, with the transaction window moved to it

**Files:**
- Create: `host.dart`, `driver.dart`, `data.dart`, `driver_test.dart`, `transaction_window_test.dart` in `apps/desktop/test/scenarios/`; `apps/desktop/dart_test.yaml`
- Delete: `apps/desktop/test/transaction_details_test.dart`, once its 6 cases pass on the driver

**Interfaces — produces:**

```dart
// host.dart
abstract class AppHost {
  Future<void> start(WidgetTester tester, File database);
  Future<void> settle(WidgetTester tester);           // lets database work and frames run
  Future<T> outside<T>(WidgetTester tester, Future<T> Function() work); // real I/O: runAsync in memory
  Future<void> stop(WidgetTester tester);             // removes the app, settles, THEN closes the database
  ExpenseDatabase get db;
}
AppHost host = MemoryHost();

// data.dart
typedef ScenarioData = ({File database, List<String> heldBackCsvs});
Future<ScenarioData> freshData(); // fills once per test file (fillShowcaseDatabase, couple), then copies

// driver.dart
void scenario(String name, Future<void> Function(AppDriver app) body); // testWidgets(tags: 'scenario')
enum AppPage { dashboard, statistics, transactions, review, targets, import, accounts, categories }
class AppDriver {
  late final ExpenseRepository repo;
  Future<void> open(AppPage page);
  Future<void> openTransaction(String merchant, {DateTime? date}); // searches, opens the only match
  Future<void> openPicker();                                       // the category chip of the open window
  Future<void> pickCategory(String id, {bool remember = false});   // openPicker, search its name, press its chip
  Future<void> pickKind(TransactionKind kind);
  Future<void> type(String fieldLabel, String text);
  Future<void> press(String label);     // in the top window when one is open
  Future<void> save();
  Future<void> cancel();
  void showsCategory(String id);        // in the top window
  void showsText(String text);
  void windowOpen(bool open);
  Finder inWindow(Finder f);            // inside the top AlertDialog
  Future<TxnView> saved(String merchant, {DateTime? date});
  Future<void> savedCategory(String merchant, String id, {DateTime? date});
  Future<void> waitFor(Finder f, String what); // up to 10 s, then TestFailure naming `what`
}
```

`scenario` also does: window 1440 × 900, Segoe UI, `appClock` fixed to `demoToday` at noon and restored, no exception and no `ErrorWidget` at the end. The settle loop, font loading and `finish` order come from `transaction_details_test.dart`.

- [ ] **Step 1: Write `driver_test.dart`**

```dart
scenario('an ambiguous merchant fails and says so', (app) async {
  await app.open(AppPage.transactions);
  await expectLater(app.openTransaction('Netflix'),
      throwsA(isA<TestFailure>().having((f) => f.message, 'message', contains('Netflix'))));
});
scenario('a missing control fails with its name', (app) async {
  await expectLater(app.press('No such button'),
      throwsA(isA<TestFailure>().having((f) => f.message, 'message', contains('No such button'))));
});
scenario('saved reads after a write still under way', (app) async {
  final v = await app.saved('Simons', date: DateTime(2026, 9, 18));
  unawaited(app.repo.setCategory(v.txn.id, 'food.restaurants'));
  expect((await app.saved('Simons', date: DateTime(2026, 9, 18))).txn.categoryId, 'food.restaurants');
});
test('each scenario gets its own copy', () async {
  expect((await freshData()).database.path, isNot((await freshData()).database.path));
});
```

- [ ] **Step 2:** From `apps/desktop`, run `flutter test test/scenarios/driver_test.dart`. Expected: does not compile, `scenario` undefined.
- [ ] **Step 3:** Implement the three files with the signatures above, and `dart_test.yaml` with `tags: {scenario: }`. Close the filled database before copying it (WAL).
- [ ] **Step 4:** Same command. Expected: 4 pass, and the process ends by itself.
- [ ] **Step 5: Write `transaction_window_test.dart`** (`transactionWindowScenarios()`), on Simons, 2026-09-18, `shopping.clothing`, `expense`, no note:

| Scenario | Checks |
|---|---|
| a picked category shows at once and is written by Save only | `showsCategory('food.restaurants')`; saved is `shopping.clothing` before Save, `food.restaurants` after |
| Cancel drops category, type and note | saved category, kind, note = `shopping.clothing`, `expense`, null |
| a picked type shows, the window stays open, Save writes it with the note | `refund`, `'returned'` |
| "Always use this category" waits for Save | merchant's remembered category `shopping.clothing` before Save, `food.restaurants` after |
| Split starts from the category just picked | split editor open, shows `food.restaurants` |
| the chip of a split line replaces the window | after `repo.setSplits`, exactly one `AlertDialog` |

- [ ] **Step 6:** Prove they catch the original bug: `git show 2154463:apps/desktop/lib/screens/transactions.dart > lib/screens/transactions.dart`, run the file, expect all 6 to fail; `git restore lib/screens/transactions.dart`, run again, expect 6 to pass.
- [ ] **Step 7:** Delete the old test. Run `flutter analyze --fatal-infos` and `flutter test test/scenarios`. Commit `test(desktop): scenario driver; transaction window scenarios`.

### Task 2: Before each push, never on GitHub

**Files:**
- Create: `.githooks/pre-push`, `tools/pre-push.ps1`
- Modify: `tools/test-all.ps1`, `.github/workflows/ci.yml`, `tools/setup.ps1`, `CONTRIBUTING.md` (Setup, Workflow)

**Interfaces — produces:** `tools\test-all.ps1 -SkipScenarios`; `tools\pre-push.ps1 [-DryRun]`, reading git's lines `<local ref> <local sha> <remote ref> <remote sha>` on stdin. `-DryRun` prints `RUN` or `SKIP: <reason>` and any `NOTE:` line, and runs nothing.

- [ ] **Step 1:** Write `pre-push.ps1`. Decision, per line: local sha all zeros → skip (branch deleted); remote sha all zeros, or not known locally → files changed since `git merge-base <local sha> origin/main`; otherwise `git diff --name-only <remote sha> <local sha>`. Run when a changed file, other than `*.md`, is under `apps/desktop/`, `packages/`, `.githooks/`, or is `pubspec.yaml`, `pubspec.lock`, `.flutter-version`, `tools/pre-push.ps1`. `NOTE:` when `git status --porcelain` is not empty or the pushed sha is not `HEAD`.
- [ ] **Step 2:** The run: after its git calls, remove `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE`, `GIT_PREFIX` from the environment; take Flutter from `find-flutter.ps1` (none: exit 1, "run setup.bat"); run `flutter test --tags scenario test/scenarios` in `apps/desktop`; print the duration; exit with its code.
- [ ] **Step 3:** `.githooks/pre-push`: `#!/bin/sh`, then `exec powershell -NoProfile -ExecutionPolicy Bypass -File "$(git rev-parse --show-toplevel)/tools/pre-push.ps1"`. Mark it executable: `git update-index --add --chmod=+x .githooks/pre-push`.
- [ ] **Step 4: Check the decision** by piping lines to `-DryRun` (`Z` = 40 zeros, `H` = `git rev-parse HEAD`):

| Input | Expected |
|---|---|
| `(delete) Z refs/heads/x <H>` | `SKIP` |
| `refs/heads/x <H> refs/heads/x <H>` | `SKIP` |
| `refs/heads/x <H> refs/heads/x Z` (new branch) | `RUN` |
| `refs/heads/x 36178e2 refs/heads/x 94678df` (docs only) | `SKIP`, with a `NOTE:` (not `HEAD`) |
| nothing | `SKIP` |

- [ ] **Step 5:** `test-all.ps1`: with `-SkipScenarios`, desktop runs `flutter test --exclude-tags scenario`. `ci.yml` calls it with `-SkipScenarios`, and a comment says why. Check: `flutter test --exclude-tags scenario` in `apps/desktop` lists no file name from `test/scenarios` as run.
- [ ] **Step 6:** `setup.ps1`: when `.git` exists and `core.hooksPath` is unset, `git config core.hooksPath .githooks`; another value is left alone, with a message; `-DryRun` only reports. `CONTRIBUTING.md` gives the same command.
- [ ] **Step 7: Try the hook for real, without GitHub:** `git init --bare <scratch>/remote.git`, turn the hook on, `git push <scratch>/remote.git HEAD:refs/heads/try`. Expected: scenarios run, push accepted. Break `_save` in `transactions.dart` locally, push to `refs/heads/try2`: expected refused, plus the uncommitted-changes note. Restore.
- [ ] **Step 8:** Commit `ci: scenarios run before each push, never on GitHub`.

### Tasks 3–8: The other flows

Each: one file `apps/desktop/test/scenarios/<name>_test.dart` with `<name>Scenarios()`, steps added to `AppDriver` only when a second scenario needs them. Same steps for each: **(1)** write the scenarios; **(2)** run the file; **(3)** break the app code named below, see the scenario fail, restore; **(4)** analyze, run `test/scenarios`, commit `test(desktop): <flow> scenarios`.

### Task 3: `split`

On IGA, 2026-09-15, 67.88 $, `food.groceries`.

- [ ] Parts 40.00 `food.groceries` + `housing.supplies`: the second amount fills with `27.88`, remaining `0`; Save writes splits `-4000` / `-2788`.
- [ ] A part without a category: Save is disabled (`FilledButton.onPressed` null). With three parts that do not add up: disabled, remaining is not 0.
- [ ] Cancel: no split saved. "Remove split" on a split line: splits empty again.
- [ ] Break: `_remaining == 0` removed from `_valid` in `split_editor.dart`.

### Task 4: `review`

`AppDriver` gains `Future<void> importHeldBack()`: hands `heldBackCsvs` to `ImportScreenState.importPaths` as `test/demo/stops.dart` does. Review is empty before it.

- [ ] After the import, picking a category on a line's chip (saved at once) takes it out of the queue; `needsReview` false.
- [ ] Bulk: select two lines, pick a category: the question shows, Cancel changes nothing; again with Confirm, both are saved.
- [ ] Undo in "Recently categorized" gives both lines their earlier category and puts them back in the queue.
- [ ] Break: the confirmation in `review.dart` ignored (treat Cancel as Confirm).

### Task 5: `targets`

The couple has groceries 850 $, restaurants 250 $, everything 4 000 $, all monthly.

- [ ] Edit restaurants to `300`: page shows `$300.00`, stored 30000. Same edit with Cancel: 25000.
- [ ] Add a weekly `food.coffee` target of `20`: shown, stored 2000 with period `week`. Save is disabled while the amount is empty.
- [ ] Delete it: gone from the page and the database.
- [ ] Break: `saveTarget` given `widget.existing?.amount ?? _cents!`.

### Task 6: `cash_expense`

- [ ] Save is disabled with only an amount, enabled with amount and category.
- [ ] 12.50 `food.coffee` at `Acme Cafe`: stored `-1250` in the CAD cash wallet; visible in Transactions once the cash scope is chosen.
- [ ] Cancel: no line stored.
- [ ] Break: `_category == null` removed from the Save condition in `accounts.dart`.

### Task 7: `categories_rules`

- [ ] Rename `food.restaurants` to `Dining out` (English name): shown on this page and on a Bistro Du Parc line in Transactions. With Cancel: unchanged.
- [ ] Add rule `ACME` → `shopping.online`: listed, stored. Cancel at the category step: no rule. Delete: gone.
- [ ] Forget Simons: no longer listed; its merchant row has no category; its past lines keep `shopping.clothing`.
- [ ] Break: `renameCategory` called with the old English name in `categories.dart`.

### Task 8: `import`

- [ ] `importHeldBack()`: both files succeed; the page's counts equal the lines added to the database (total before and after).
- [ ] The same files again: "Already imported", no line added.
- [ ] A held-back file with an unknown first column (copy changed in the scenario): refused, no line added.
- [ ] Break: `alreadyImported` shown as a success with new lines in `import_screen.dart`.
- [ ] Remove from `screens_smoke_test.dart` only the edits Tasks 4 and 7 now cover. Then measure `flutter test --tags scenario`: report the time to the owner if it is over 60 s.

### Task 9: Trial on the real Windows app

**Files:** Modify `apps/desktop/pubspec.yaml` (dev dependency `integration_test: {sdk: flutter}`), `pubspec.lock`. Create `apps/desktop/integration_test/app_test.dart`.

**Interfaces — produces:** `WindowsHost implements AppHost` in `integration_test/windows_host.dart`: `outside` runs the work directly, `settle` pumps on real time, the database is an encrypted temporary file opened with `demoPassword`. `app_test.dart` sets `host = WindowsHost()`.

- [ ] **Step 1:** Run only `transactionWindowScenarios()`: `flutter test integration_test/app_test.dart -d windows`. Do it once with the owner's release app open, if it is; do not close it.
- [ ] **Step 2:** Check it passes, ends by itself, leaves no process, and that `flutter build windows --release --no-tree-shake-icons` still works (app closed) without the plugin breaking it.
- [ ] **Step 3: Decision.** Works: commit `test(desktop): scenarios on the real Windows app`. Does not: revert, report what failed, skip Task 10.

### Task 10: The rest of the real-app run

**Files:** Modify `app_test.dart`; create `integration_test/unlock_scenario.dart`, `tools/test-app.ps1`, `test-app.bat`; modify `docs/13-demo.md` only if a command it names changed.

- [ ] Run every `<flow>Scenarios()`.
- [ ] Unlock, through `UnlockGate` without a password: a wrong password shows the error and stays; `demoPassword` opens the dashboard.
- [ ] `test-app.ps1`: refuses to start when `EXPENSES_DB_DIR` is under `%APPDATA%\dev.lasagna` (same check as `ui-probe.ps1`), uses the pinned Flutter, returns its exit code. Check the refusal with a made-up path under that folder.
- [ ] Commit `test(desktop): all scenarios and the password screen on the real app`.

### Task 11: Working rule and docs

- [ ] `CLAUDE.md` and `CONTRIBUTING.md`: the three points of spec §6; how to write a scenario (one short example); scenarios run before each push, not on GitHub, so run `test-all.bat` before merging someone else's branch; never `--no-verify`.
- [ ] `CLAUDE.md` gotchas: a window test must remove the app before the database closes, or it hangs with no message.
- [ ] `docs/12-done.md`: one line. `docs/08-roadmap-open-questions.md`: decision "scenarios run before push, never on GitHub".
- [ ] `test-all.bat` passes. Commit `docs: test-first rule, desktop scenarios`.

Order: 1, 2, 3–8, 11, 9, 10 (the rule does not wait for the trial; Task 10 adds its command to the docs).
