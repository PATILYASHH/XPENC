import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/glass.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';

/// The ➕'s choice sheet (GitHub #125): type it in a few words (GitHub
/// #213), "start from scratch" or pick a saved template to prefill from. A
/// PC's ➕ always opens it, since a mouse has no double-tap. On a phone or
/// tablet a tap opens it when there are templates to pick from, and Add
/// straight away when there are none; a double-tap opens Type it (GitHub
/// #219).
///
/// [revealFrom] is the ➕ the sheet was opened from: the page picked grows
/// out of it, as a plain tap's does.
Future<void> openAddTransactionChoiceSheet(
  BuildContext context, {
  GlassRevealSpec? revealFrom,
}) async {
  // Taken before the sheet opens: under Glass the sheet grows out of the tab
  // bar and the ➕ that opened it leaves the tree, so [context] is gone by
  // the time a choice comes back — and checking it dropped every choice.
  // The router outlives both.
  final router = GoRouter.of(context);
  final result = await showAppSheet<_AddChoiceResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const _AddChoiceSheet(),
  );
  if (result == null) return;
  if (revealFrom != null) {
    GlassReveal.from(
      revealFrom.centre,
      radius: revealFrom.radius,
      color: revealFrom.color,
      icon: revealFrom.icon,
    );
  }
  router.push(switch (result) {
    _AddChoiceResult(typeIt: true) => '/type',
    _AddChoiceResult(templateId: null) => '/add',
    _AddChoiceResult(:final templateId, edit: true) =>
      '/add?editTemplate=$templateId',
    _AddChoiceResult(:final templateId) => '/add?template=$templateId',
  });
}

class _AddChoiceResult {
  const _AddChoiceResult.blank()
    : templateId = null,
      edit = false,
      typeIt = false;
  const _AddChoiceResult.template(int id)
    : templateId = id,
      edit = false,
      typeIt = false;

  /// Opens the template itself for editing (GitHub #205).
  const _AddChoiceResult.editTemplate(int id)
    : templateId = id,
      edit = true,
      typeIt = false;

  /// "34 supermarket" and it's saved (GitHub #213).
  const _AddChoiceResult.typeIt()
    : templateId = null,
      edit = false,
      typeIt = true;
  final int? templateId;
  final bool edit;
  final bool typeIt;
}

class _AddChoiceSheet extends ConsumerWidget {
  const _AddChoiceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // Inside a mode (a trip) only its own templates; outside, never them.
    final templates = ref.watch(shownTemplatesProvider);
    final categoryMap = ref.watch(categoryMapProvider);

    // DraggableScrollableSheet (not a plain Column) so a long template list
    // can be dragged up past its initial size and scrolled — a fixed-height
    // sheet left the tail of the list clipped behind the system/gesture nav
    // bar with no way to reach it (GitHub issue: templates hidden by bottom
    // nav).
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      minChildSize: 0.3,
      maxChildSize: 0.92,
      builder: (context, scrollController) => SafeArea(
        top: false,
        child: ListView(
          controller: scrollController,
          padding: const EdgeInsets.only(bottom: 8).plusNavBar(context),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Tr(
                  'New transaction',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            // First, so a few words never means hunting for a template.
            AppListTile(
              key: const Key('add-choice-type-it'),
              leading: const AppIcon(Icons.keyboard_alt_outlined),
              title: const Tr('Type it'),
              subtitle: const Tr('"34 supermarket" — saved in one go.'),
              onTap: () =>
                  Navigator.of(context).pop(const _AddChoiceResult.typeIt()),
            ),
            AppListTile(
              leading: const AppIcon(Icons.add_circle_outline_rounded),
              title: const Tr('Start from scratch'),
              subtitle: const Tr('A blank transaction.'),
              onTap: () =>
                  Navigator.of(context).pop(const _AddChoiceResult.blank()),
            ),
            if (templates.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'TEMPLATES',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ),
              for (final t in templates)
                AppListTile(
                  leading: AppIcon(
                    iconForTxType(t.type),
                    color: colorForTxType(t.type),
                  ),
                  title: Text(t.name),
                  subtitle: Text(templateSubtitle(t, categoryMap)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const AppIcon(Icons.edit_outlined),
                        tooltip: tr('Edit template'),
                        onPressed: () => Navigator.of(
                          context,
                        ).pop(_AddChoiceResult.editTemplate(t.id)),
                      ),
                      IconButton(
                        icon: const AppIcon(Icons.delete_outline_rounded),
                        tooltip: tr('Delete template'),
                        onPressed: () => confirmDeleteTemplate(context, ref, t),
                      ),
                    ],
                  ),
                  onTap: () => Navigator.of(
                    context,
                  ).pop(_AddChoiceResult.template(t.id)),
                ),
            ],
          ],
        ),
      ),
    );
  }

}

/// `₹99 · Food`: a template's amount and where it goes.
String templateSubtitle(
  TransactionTemplateRow t,
  Map<int, CategoryRow> categoryMap,
) {
  final amount = MoneyFormat.symbol(t.amount);
  final category = t.categoryId == null
      ? null
      : categoryMap[t.categoryId]?.name;
  final label = category ?? labelForTxType(t.type);
  return '$amount · $label';
}

/// Asks, then deletes template [t]. True once it's gone.
Future<bool> confirmDeleteTemplate(
  BuildContext context,
  WidgetRef ref,
  TransactionTemplateRow t,
) async {
  final db = ref.read(dbProvider);
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('Delete "{0}"?', [t.name])),
      content: const Tr(
        "This only removes the template — transactions already made from "
        "it are untouched.",
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Tr('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Tr('Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  await db.deleteTransactionTemplate(t.id);
  return true;
}
