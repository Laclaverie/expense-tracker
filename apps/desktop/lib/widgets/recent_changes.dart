import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:storage/storage.dart';

import '../l10n/app_localizations.dart';
import '../style.dart';

/// The last category choices made by hand (review queue, transactions list),
/// newest first, each with an undo button: a wrong choice, or a wrong
/// "Always use this category for …" that changed many lines, goes back as it
/// was. Lines changed again since keep the later choice.
class RecentChanges extends StatelessWidget {
  const RecentChanges({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final repo = context.read<ExpenseRepository>();
    return StreamBuilder<List<CategoryChange>>(
      stream: repo.watchCategoryChanges(),
      builder: (context, snapshot) {
        final changes = snapshot.data ?? const <CategoryChange>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Row(
                children: [
                  const Icon(Icons.history, size: 20),
                  const SizedBox(width: 8),
                  Text(l.recentChanges, style: t.titleMedium),
                ],
              ),
            ),
            if (changes.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  l.recentChangesEmpty,
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 8),
                  children: [for (final c in changes) _ChangeTile(c)],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ChangeTile extends StatelessWidget {
  const _ChangeTile(this.c);

  final CategoryChange c;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final index = context.watch<CategoryIndex>();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final t = Theme.of(context).textTheme;
    final what = c.isConfirm
        ? l.changeConfirmed(index.name(context, c.lineCategoryId))
        : '→ ${index.name(context, c.categoryId)}';
    final details = [
      '${shortDate(context, c.date)} · ${money(context, c.amount, c.currency)}',
      if (!c.isConfirm && c.lineCount == 1) l.changeWas(index.name(context, c.previousCategoryId)),
      if (c.lineCount > 1) l.changeMoreLines(c.lineCount - 1),
      if (c.remembered) l.changeRemembered,
    ];
    return ListTile(
      dense: true,
      title: Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(what, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(details.join(' · '), style: t.bodySmall?.copyWith(color: muted)),
        ],
      ),
      trailing: TextButton(onPressed: () => _undo(context), child: Text(l.undo)),
    );
  }

  Future<void> _undo(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final restored = await context.read<ExpenseRepository>().undoCategoryChange(c.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(restored == 0 ? l.undoneNone : l.undoneCount(restored))));
  }
}

/// Opens [RecentChanges] in a dialog (narrow windows, where the review page
/// has no room for it beside the list).
Future<void> showRecentChanges(BuildContext context) => showDialog<void>(
  context: context,
  builder: (d) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420, maxHeight: 640),
      child: const RecentChanges(),
    ),
  ),
);
