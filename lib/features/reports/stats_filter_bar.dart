import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../../data/database.dart';

/// Stats filters (GitHub #257): narrow money in and out to some accounts or
/// tags. Two chips, each opening a list to tick; a third clears both. Shown
/// on the Stats hub and atop Cash flow, Spending and Money in — the views
/// [statsFilterProvider] reaches.
class StatsFilterBar extends ConsumerWidget {
  const StatsFilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final filter = ref.watch(statsFilterProvider);
    final accounts = ref.watch(statsFilterAccountsProvider);
    final tags = ref.watch(everydayTagsProvider);

    String accountLabel() {
      final ids = filter.accountIds;
      if (ids.isEmpty) return tr('All accounts');
      if (ids.length == 1) {
        for (final a in accounts) {
          if (a.id == ids.first) return a.name;
        }
      }
      return tr('{0} accounts', ['${ids.length}']);
    }

    String tagLabel() {
      final ids = filter.tagIds;
      if (ids.isEmpty) return tr('All tags');
      if (ids.length == 1) {
        for (final t in tags) {
          if (t.id == ids.first) return t.name;
        }
      }
      return tr('{0} tags', ['${ids.length}']);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilterChip(
              key: const Key('statsFilterAccounts'),
              avatar: const AppIcon(Icons.account_balance_outlined, size: 18),
              label: Text(accountLabel()),
              selected: filter.accountIds.isNotEmpty,
              showCheckmark: false,
              onSelected: (_) => _pick(
                context,
                ref,
                title: tr('Show these accounts'),
                options: [for (final a in accounts) (id: a.id, name: a.name)],
                picked: filter.accountIds,
                onDone: (ids) => ref.read(statsFilterProvider.notifier).state =
                    ref.read(statsFilterProvider).copyWith(accountIds: ids),
              ),
            ),
            if (tags.isNotEmpty || filter.tagIds.isNotEmpty)
              FilterChip(
                key: const Key('statsFilterTags'),
                avatar: const AppIcon(Icons.sell_outlined, size: 18),
                label: Text(tagLabel()),
                selected: filter.tagIds.isNotEmpty,
                showCheckmark: false,
                onSelected: (_) => _pick(
                  context,
                  ref,
                  title: tr('Show these tags'),
                  options: [for (final t in tags) (id: t.id, name: t.name)],
                  picked: filter.tagIds,
                  onDone: (ids) => ref.read(statsFilterProvider.notifier).state =
                      ref.read(statsFilterProvider).copyWith(tagIds: ids),
                ),
              ),
            if (!filter.isEmpty)
              ActionChip(
                key: const Key('statsFilterClear'),
                avatar: const AppIcon(Icons.close_rounded, size: 18),
                label: const Tr('Clear'),
                onPressed: () => ref.read(statsFilterProvider.notifier).state =
                    const StatsFilter(),
              ),
          ],
        ),
        if (!filter.isEmpty) ...[
          const SizedBox(height: 6),
          Tr(
            'Money in and out here counts only what you picked.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required List<({int id, String name})> options,
    required Set<int> picked,
    required ValueChanged<Set<int>> onDone,
  }) async {
    final result = await showAppSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _PickSheet(title: title, options: options, initial: picked),
    );
    if (result != null) onDone(result);
  }
}

/// Accounts money moves through — not a debit card or UPI handle, which
/// count as the bank they draw from.
final statsFilterAccountsProvider = Provider<List<AccountRow>>((ref) => [
  for (final a in ref.watch(accountsProvider).valueOrNull ?? const [])
    if (a.linkedAccountId == null) a,
]);

class _PickSheet extends StatefulWidget {
  const _PickSheet({
    required this.title,
    required this.options,
    required this.initial,
  });

  final String title;
  final List<({int id, String name})> options;
  final Set<int> initial;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  late final Set<int> _picked = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                widget.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final o in widget.options)
                    CheckboxListTile(
                      key: Key('statsFilterOption-${o.id}'),
                      value: _picked.contains(o.id),
                      title: Text(o.name),
                      onChanged: (on) => setState(
                        () => on == true
                            ? _picked.add(o.id)
                            : _picked.remove(o.id),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, <int>{}),
                    child: const Tr('Show all'),
                  ),
                  const Spacer(),
                  FilledButton(
                    key: const Key('statsFilterDone'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: () => Navigator.pop(context, _picked),
                    child: const Tr('Done'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
