import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/group_split_math.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../persons/person_avatar.dart';
import 'mode_widgets.dart';
import '../../core/l10n/l10n.dart';

/// A trip's people (`/mode/:id/people`, GitHub #251): what the trip cost all
/// of you together, who paid what and whose part was what, then the fewest
/// payments that settle it — everyone against everyone, not just you
/// against each. Bills are split here with the trip's group.
class ModePeopleScreen extends ConsumerWidget {
  const ModePeopleScreen({required this.modeId, super.key});

  final int modeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mode = ref.watch(modeMapProvider)[modeId];
    if (mode == null) {
      return Scaffold(
        appBar: AppTopBar(title: const Tr('People & settle up')),
        body: Center(
          child: ref.watch(modesProvider).isLoading
              ? const CircularProgressIndicator()
              : const Tr('This mode no longer exists'),
        ),
      );
    }
    final groupId = mode.groupId;
    final people = ref.watch(modePeopleProvider(mode.id));
    final view = ref.watch(modeGroupViewProvider(mode.id));
    final settle = ref.watch(modeSettleProvider(mode.id));
    final persons = ref.watch(allPersonsByIdProvider);

    String nameOf(int? id) =>
        id == null ? tr('You') : persons[id]?.name ?? tr('Someone');

    // Me, then the trip's people, then anyone who left with money in it.
    final ids = <int?>[
      null,
      for (final p in people) p.id,
      for (final id in {...view.members.keys, ...settle.net.keys})
        if (id != null && !people.any((p) => p.id == id)) id,
    ];
    var maxPaid = 0;
    for (final s in view.members.values) {
      if (s.paid.paise > maxPaid) maxPaid = s.paid.paise;
    }
    final headCount = ids.length;

    return Scaffold(
      appBar: AppTopBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Tr('People & settle up'),
            Text(
              mode.name,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32).plusNavBar(context),
        children: [
          if (groupId == null || people.isEmpty)
            _NoPeople(modeId: mode.id)
          else ...[
            _TripCostCard(
              total: view.total,
              mine: view.members[null]?.share ?? const Money.zero(),
              headCount: headCount,
              colorValue: mode.colorValue,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () =>
                        context.push('/group/$groupId/add-expense'),
                    icon: const AppIcon(Icons.call_split_rounded),
                    label: const Tr('Split a bill'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => context.push('/group/$groupId/balances'),
                    icon: const AppIcon(Icons.account_tree_outlined),
                    label: const Tr('Every debt'),
                  ),
                ),
              ],
            ),
            modeSectionLabel(theme, tr('WHO PAID WHAT')),
            AppCard(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, id) in ids.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 64),
                    _MemberRow(
                      name: nameOf(id),
                      photoPath: id == null ? null : persons[id]?.photoPath,
                      isMe: id == null,
                      stat:
                          view.members[id] ??
                          (paid: const Money.zero(), share: const Money.zero()),
                      balance: settle.net[id] ?? const Money.zero(),
                      maxPaid: maxPaid,
                      onTap: id == null
                          ? null
                          : () => pushZoom(context, '/person/$id'),
                    ),
                  ],
                ],
              ),
            ),
            modeSectionLabel(theme, tr('SETTLE UP')),
            if (settle.plan.isEmpty)
              _Quiet(tr("Everyone's settled up."))
            else ...[
              AppCard(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (i, p) in settle.plan.indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: 16),
                      _PaymentRow(
                        from: nameOf(p.from),
                        to: nameOf(p.to),
                        amount: p.amount,
                        mine: p.from == null || p.to == null,
                        onTap: p.from == null || p.to == null
                            ? () =>
                                  pushZoom(context, '/person/${p.from ?? p.to}')
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Tr(
                  'The fewest payments that clear everything. Tap one of '
                  'yours to record it; the others settle between them.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            modeSectionLabel(theme, tr('SPLIT BILLS')),
            if (view.expenses.isEmpty)
              _Quiet(tr('No bills split yet. Tap Split a bill.'))
            else
              AppCard(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (i, e)
                        in (view.expenses.toList()
                              ..sort((a, b) => b.date.compareTo(a.date)))
                            .take(30)
                            .indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: 16),
                      AppListTile(
                        onTap: () => context.push('/group/$groupId'),
                        title: Text(
                          (e.note?.trim().isNotEmpty ?? false)
                              ? e.note!.trim()
                              : tr('Split bill'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${DateFormat('d MMM').format(e.date)} · '
                          '${tr('{0} paid', [nameOf(e.payerId)])}',
                        ),
                        trailing: MoneyText(
                          e.amount,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _NoPeople extends StatelessWidget {
  const _NoPeople({required this.modeId});

  final int modeId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tr(
              'Going with others?',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Tr(
              'Add who is coming and split bills with them — whoever pays. '
              'XPENC keeps who paid what and the fewest payments that '
              'settle it all.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: () => context.push('/mode/$modeId/edit'),
              icon: const AppIcon(Icons.person_add_alt_1_outlined),
              label: const Tr('Add people'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripCostCard extends StatelessWidget {
  const _TripCostCard({
    required this.total,
    required this.mine,
    required this.headCount,
    required this.colorValue,
  });

  final Money total;
  final Money mine;
  final int headCount;
  final int colorValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = Color(colorValue);
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.withValues(alpha: 0.18),
              color.withValues(alpha: 0.04),
            ],
          ),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tr(
              'The trip cost all of you',
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                total,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                plural(headCount, '1 person', '{0} people'),
                tr('{0} each on average', [
                  MoneyFormat.symbol(
                    Money(total.paise ~/ (headCount == 0 ? 1 : headCount)),
                  ),
                ]),
                tr('your part {0}', [MoneyFormat.symbol(mine)]),
              ].join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.name,
    required this.photoPath,
    required this.isMe,
    required this.stat,
    required this.balance,
    required this.maxPaid,
    this.onTap,
  });

  final String name;
  final String? photoPath;
  final bool isMe;
  final TripMemberStat stat;

  /// Where they stand now: `+` they get money back, `-` they owe.
  final Money balance;
  final int maxPaid;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = balance.isZero
        ? cs.onSurfaceVariant
        : balance.isPositive
        ? AppColors.income
        : AppColors.expense;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            isMe
                ? CircleAvatar(
                    radius: 18,
                    backgroundColor: cs.primaryContainer,
                    foregroundColor: cs.onPrimaryContainer,
                    child: const AppIcon(Icons.person_rounded, size: 20),
                  )
                : PersonAvatar(
                    name: name,
                    photoPath: photoPath,
                    radius: 18,
                    glow: false,
                  ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        balance.isZero
                            ? tr('Settled')
                            : balance.isPositive
                            ? tr('gets back {0}', [MoneyFormat.symbol(balance)])
                            : tr('owes {0}', [MoneyFormat.symbol(balance.abs)]),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: maxPaid == 0 ? 0 : stat.paid.paise / maxPaid,
                      minHeight: 6,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      isMe
                          ? 'Paid {0} · your part {1}'
                          : 'Paid {0} · their part {1}',
                      [
                        MoneyFormat.symbol(stat.paid),
                        MoneyFormat.symbol(stat.share),
                      ],
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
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

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.from,
    required this.to,
    required this.amount,
    required this.mine,
    this.onTap,
  });

  final String from;
  final String to;
  final Money amount;
  final bool mine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppListTile(
      onTap: onTap,
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: from,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const TextSpan(text: '  →  '),
            TextSpan(
              text: to,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: mine ? const Tr('Tap to record it') : null,
      trailing: MoneyText(
        amount,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
