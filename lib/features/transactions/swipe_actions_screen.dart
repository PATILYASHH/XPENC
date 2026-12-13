import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import 'tx_swipe_action.dart';

String swipeActionLabel(TxSwipeAction a) => switch (a) {
  TxSwipeAction.none => tr('Nothing'),
  TxSwipeAction.delete => tr('Delete'),
  TxSwipeAction.edit => tr('Edit'),
  TxSwipeAction.duplicate => tr('Duplicate'),
  TxSwipeAction.template => tr('Save as template'),
  TxSwipeAction.share => tr('Share'),
};

IconData swipeActionIcon(TxSwipeAction a) => switch (a) {
  TxSwipeAction.none => Icons.block_rounded,
  TxSwipeAction.delete => Icons.delete_outline_rounded,
  TxSwipeAction.edit => Icons.edit_outlined,
  TxSwipeAction.duplicate => Icons.copy_rounded,
  TxSwipeAction.template => Icons.bookmark_add_outlined,
  TxSwipeAction.share => Icons.ios_share_rounded,
};

/// The colour behind an action as the swipe reveals it.
Color swipeActionColor(BuildContext context, TxSwipeAction a) {
  final cs = Theme.of(context).colorScheme;
  return switch (a) {
    TxSwipeAction.delete => AppColors.expense,
    TxSwipeAction.edit => cs.primary,
    TxSwipeAction.duplicate => AppColors.income,
    TxSwipeAction.template => cs.tertiary,
    TxSwipeAction.share => cs.secondary,
    TxSwipeAction.none => cs.surfaceContainerHighest,
  };
}

/// Settings ▸ Advanced Features ▸ Swipe actions (GitHub #243): what swiping
/// a transaction in the list does, each way.
class SwipeActionsScreen extends ConsumerWidget {
  const SwipeActionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final actions = ref.watch(txSwipeActionsProvider);
    final custom =
        ref.watch(settingsProvider).valueOrNull?.txSwipeActions != null;

    Future<void> save(TxSwipeActions next) =>
        ref.read(dbProvider).setTxSwipeActions(next);

    Widget side({
      required String heading,
      required String key,
      required TxSwipeAction value,
      required ValueChanged<TxSwipeAction> onPick,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(
          heading,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        AppCard(
          child: Column(
            children: [
              for (final a in TxSwipeAction.values)
                AppListTile(
                  key: ValueKey('swipe-$key-${a.name}'),
                  leading: AppIcon(swipeActionIcon(a)),
                  title: Text(swipeActionLabel(a)),
                  trailing: a == value
                      ? AppIcon(
                          Icons.check_rounded,
                          color: theme.colorScheme.primary,
                        )
                      : null,
                  selected: a == value,
                  onTap: () => onPick(a),
                ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Swipe actions'),
        actions: [
          if (custom)
            TextButton(
              key: const ValueKey('swipe-reset'),
              onPressed: () => ref.read(dbProvider).setTxSwipeActions(null),
              child: const Tr('Reset'),
            ),
        ],
      ),
      body: ListView(
        // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          Tr(
            'What swiping a transaction in the list does. Holding one still '
            'shows every action.',
            style: muted?.copyWith(height: 1.5),
          ),
          side(
            heading: tr('Swipe left'),
            key: 'left',
            value: actions.left,
            onPick: (a) => save((left: a, right: actions.right)),
          ),
          side(
            heading: tr('Swipe right'),
            key: 'right',
            value: actions.right,
            onPick: (a) => save((left: actions.left, right: a)),
          ),
        ],
      ),
    );
  }
}
