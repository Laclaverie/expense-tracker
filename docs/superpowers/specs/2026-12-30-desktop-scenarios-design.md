# Desktop scenarios — design

Date: 2026-12-30. Status: approved by the owner, with one change: scenarios run before each push,
never on the GitHub runner.

## Why

Most time is lost on bugs found after a build. Example: the transaction window kept showing the old category after
a new one was picked, and Cancel did not undo it. The smoke test opened that page without an error, so it passed.

The owner wants regressions caught by plain code: scenarios made of commands, run without an AI, without tokens,
without screen coordinates.

## Goals

- An editing flow that shows a wrong value, or saves on Cancel, fails a test before the build.
- A scenario reads like what a person does, and is written in a few lines.
- Every scenario runs before a push from the developer's machine, without a window. Never on the GitHub runner.
- The same scenarios can run on the real Windows app before a release.
- A UI bug or feature starts with a failing scenario.

Not goals: comparing screenshots pixel by pixel (font and Flutter updates give false alarms); judging looks;
driving Windows' own file dialogs; the phone app (same style, later); a scenario for every screen.

Would make this a failure: scenarios that fail at random, or that must all change when one screen changes.

## Approaches

| | Trade-off | |
|---|---|---|
| **A. Scenarios on Flutter's test engine** | In-process, finds controls by label, reads the database; does not cover the Windows shell by itself (part 4 does) | **Picked by the owner** |
| B. External tool (Ranorex…) | Tests the real window, but lives outside the code, and Flutter draws its own controls: fragile to find from outside | No |
| C. Commands straight to the repository | Fastest, but blind to the screen: in the bug above the database was right | Not alone |

Steps find a control by its label and press it. They never call its callback: a covered or disabled button must
fail the scenario.

## 1. The driver

`apps/desktop/test/scenarios/driver.dart`: `scenario(name, body)` and the `AppDriver` it gives to the body.

```dart
scenario('Cancel keeps the category', (app) async {
  await app.open(AppPage.transactions);
  await app.openTransaction('Canadian Tire');
  await app.pickCategory('food.restaurants');
  app.showsCategory('food.restaurants');
  await app.cancel();
  await app.savedCategory('Canadian Tire', 'housing.supplies');
});
```

`scenario` does the setup that each window test copies today:

- window 1440 × 900, Segoe UI loaded, clock fixed to `demoToday` and put back afterwards;
- a fresh database per scenario (below), the whole app (`appFor`), in English;
- after the body: no exception, no `ErrorWidget`; then the app is removed and settled **before** the database
  closes. Without that order the test hangs with no message (learned on 2026-12-30).

Rules for steps:

- Categories and pages are given by id; the driver turns them into the label shown, from the ARB strings and
  `CategoryIndex`. A reworded label breaks no scenario.
- A step that finds zero or several matching controls fails with its own name and what it looked for. When a list
  has several lines for a merchant, `openTransaction` takes the date too.
- A step waits until what it needs is there, up to a limit, then fails. No fixed sleep in scenarios.
- Widget `Key`s are added to the app only where a label cannot identify a control.
- `shows…` checks the screen; `saved…` reads the database. Scenarios that edit something use both.

## 2. Data

The `couple` persona through `fillShowcaseDatabase`: made-up, same every time, and it holds back a card statement
as CSV files, which the import scenario needs. Filled once per test file into a temporary file, then copied for each
scenario, so scenarios share nothing and stay quick. Never real data, never the real database folder.

## 3. First scenarios

One file per flow in `apps/desktop/test/scenarios/`.

| Flow | Checks |
|---|---|
| Transaction window | the 6 tests of `transaction_details_test.dart`, moved to the driver |
| Split | parts and remainder shown; Save blocked until they add up; Cancel; remove a split |
| Review | pick, bulk change with its confirmation, undo gives back the earlier state |
| Targets | add, edit, Cancel, delete; the bar shows the new amount |
| Cash expense | Save blocked until complete; Cancel; the line appears in the wallet |
| Categories & rules | rename a category and see it in Transactions; add and delete a rule; forget a merchant |
| Import | hand over the held-back CSVs: new lines counted; the same files again add nothing |

These cover flows that exist, so most should pass at once. To prove a scenario can fail, break the behaviour it
protects locally, see it fail, and restore it. A real bug found on the way gets its own commit; one whose right
behaviour is unclear goes to the owner first.

`screens_smoke_test.dart` stays (every page, two window sizes). Its edits move here only if a scenario covers them.

## 4. The same scenarios on the real Windows app

`apps/desktop/integration_test/`, with Flutter's `integration_test` (new dev dependency, part of the SDK), started
by `tools\test-app.ps1` (and a `.bat`). It covers what memory runs miss: real window, native libraries, encrypted
database file.

- Same scenario bodies; only the setup differs (real time instead of test time, encrypted temporary file with the
  public demo password). The driver hides that difference.
- One more scenario, only here: start on the password screen, a wrong password is refused, the right one opens.
- Run by hand before `package-desktop.bat` and releases: too slow for each push. Never on GitHub.
- It must refuse the real database folder, and stop only the app it started.

**First step of this part is a trial:** one scenario running this way on this machine, with the owner's own release
app open. If `integration_test` cannot do it, stop and report; the other parts do not depend on it.

## 5. Before each push, never on GitHub

- A tracked `pre-push` git hook runs the in-memory scenarios and refuses the push when one fails. It runs only
  when the pushed commits touch what scenarios exercise (desktop app, the packages it uses, dependency files); a
  documentation or phone-only push is not slowed down.
- Scenarios carry the tag `scenario`. The GitHub workflow excludes that tag; the other tests still run there.
  `test-all.bat` on a developer's machine includes them.
- Git does not install tracked hooks by itself: `setup.bat` turns them on (`core.hooksPath`), and `CONTRIBUTING.md`
  gives the one command to do it by hand.
- The hook uses the Flutter pinned in `.flutter-version`, and says how to install it when it is missing.
- It tests the files as they are on disk, and says so when they differ from what is pushed (uncommitted
  changes, another branch).
- Accepted consequence: GitHub cannot catch a broken scenario in someone else's pull request, or after
  `git push --no-verify`. Run `test-all.bat` on the branch before merging. Agents never use `--no-verify`.

## 6. Working rule

Added to `CLAUDE.md` and `CONTRIBUTING.md`:

- Logic, parsers, migrations and UI behaviour: write the test first and see it fail. A UI bug starts with a
  scenario that reproduces it.
- Looks only (spacing, colour): no scenario; smoke test and one look at the result.
- `ui-probe` is for judging how something looks, not for finding regressions.

Also: `CLAUDE.md` lists the hang above as a gotcha, and `docs/12-done.md` gets its line.

## Order

1. Driver and data, with the transaction window moved to it.
2. Tag, GitHub exclusion and pre-push hook.
3. The other flows, one commit each.
4. Working rule.
5. Trial on the real app, then the rest of part 4.

## Left to the builder

Step names, the waiting limit, how the driver hides the two clocks, how files are split. Target: scenarios add at
most about a minute to a push; measure it, and report it if it is more.

## Next, separate design

`reviewer` agent, quick check of changed packages, `CLAUDE.md` split per folder, planning by feature size.
