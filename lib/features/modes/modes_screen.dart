import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/tables.dart';
import '../../data/providers.dart';
import 'mode_cards.dart';
import 'mode_detail_screen.dart';
import 'mode_modules.dart';
import 'mode_widgets.dart';
import '../../core/l10n/l10n.dart';

/// More → Modes: every trip or event — the one that's ON, the planned ones
/// and the ones that are over.
class ModesScreen extends ConsumerWidget {
  const ModesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final modesAsync = ref.watch(modesProvider);
    final modes = modesAsync.valueOrNull ?? const <ModeRow>[];
    final completed = [
      for (final m in modes)
        if (m.status == ModeStatus.ended) m,
    ]..sort((a, b) => _endOf(b).compareTo(_endOf(a)));
    final sections = [
      (
        tr('ON'),
        [
          for (final m in modes)
            if (m.status == ModeStatus.active) m,
        ],
      ),
      (
        tr('PLANNED'),
        [
          for (final m in modes)
            if (m.status == ModeStatus.planned) m,
        ],
      ),
    ];

    final view = ref.watch(modesViewModeProvider);
    Widget layout(List<ModeRow> list) => switch (view) {
      ModesViewMode.grid => GridView(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          // The cover and padding, plus two lines of text at their size.
          mainAxisExtent: 90 + MediaQuery.textScalerOf(context).scale(42),
        ),
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [for (final m in list) ModeGridCard(mode: m)],
      ),
      ModesViewMode.cards => Column(
        children: [
          for (final m in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ModeBigCard(mode: m),
            ),
        ],
      ),
      ModesViewMode.list => Column(
        children: [
          for (final m in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ModeCard(mode: m),
            ),
        ],
      ),
    };

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppTopBar(
          bottom: TabBar(
            tabs: [
              Tab(text: tr('On & planned')),
              Tab(
                text: completed.isEmpty
                    ? tr('Completed')
                    : '${tr('Completed')} · ${completed.length}',
              ),
            ],
          ),
          title: const Tr('Trips & events'),
          actions: [
            PopupMenuButton<ModesViewMode>(
              tooltip: tr('View'),
              icon: AppIcon(_viewIcon(view)),
              onSelected: (v) => ref.read(dbProvider).setModesViewMode(v),
              itemBuilder: (_) => [
                for (final v in ModesViewMode.values)
                  CheckedPopupMenuItem(
                    value: v,
                    checked: v == view,
                    child: Text(_viewLabel(v)),
                  ),
              ],
            ),
            IconButton(
              icon: const AppIcon(Icons.add_rounded),
              tooltip: tr('New trip or event'),
              onPressed: () => showNewModeSheet(context),
            ),
          ],
        ),
        body: modesAsync.isLoading && modes.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(
                      20,
                      8,
                      20,
                      32,
                    ).plusNavBar(context),
                    children: [
                      if (modes.isEmpty)
                        const _Intro()
                      else if (completed.length == modes.length)
                        const _Quiet('Nothing on or planned right now.'),
                      for (final (title, list) in sections)
                        if (list.isNotEmpty) ...[
                          modeSectionLabel(theme, title),
                          layout(list),
                        ],
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: () => showNewModeSheet(context),
                        icon: const AppIcon(Icons.add_rounded),
                        label: const Tr('New trip or event'),
                      ),
                    ],
                  ),
                  ListView(
                    padding: const EdgeInsets.fromLTRB(
                      20,
                      16,
                      20,
                      32,
                    ).plusNavBar(context),
                    children: [
                      if (completed.isEmpty)
                        const _Quiet(
                          'Trips and events you complete are kept here, with their '
                          'full report.',
                        )
                      else
                        layout(completed),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  static DateTime _endOf(ModeRow m) => m.endedAt ?? m.endDate ?? m.createdAt;

  static IconData _viewIcon(ModesViewMode v) => switch (v) {
    ModesViewMode.cards => Icons.view_agenda_outlined,
    ModesViewMode.list => Icons.view_list_outlined,
    ModesViewMode.grid => Icons.grid_view_outlined,
  };

  static String _viewLabel(ModesViewMode v) => switch (v) {
    ModesViewMode.cards => tr('Cards'),
    ModesViewMode.list => tr('List'),
    ModesViewMode.grid => tr('Grid'),
  };
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 12),
    child: Text(
      tr(text),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _Intro extends StatelessWidget {
  const _Intro();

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
              'A mode for every trip',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Tr(
              'Switch a mode ON and the app focuses on it: everything you add '
              'joins it, tagged the way you set, from the accounts and '
              'categories you picked. Switch it off and it becomes one line '
              'in your everyday app that opens into the whole story.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends ConsumerWidget {
  const _ModeCard({required this.mode});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final summary = ref.watch(modeSummaryProvider(mode.id));
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 6,
            ),
            onTap: () => context.push('/mode/${mode.id}'),
            leading: ModeBadge(mode),
            title: Text(
              mode.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${modeStatusLine(mode, DateTime.now())} · '),
                  TextSpan(
                    text: modeSpentLabel(summary.spent),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: summary.spent.isZero ? null : AppColors.expense,
                    ),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: ModeSwitch(mode),
          ),
          if (canCompleteMode(mode, DateTime.now()))
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4),
                child: TextButton.icon(
                  onPressed: () => completeModeWithConfirm(context, ref, mode),
                  icon: const AppIcon(Icons.check_rounded, size: 18),
                  label: const Tr('Complete'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Start from a Trip, a Wedding, a Party… or Blank", then the editor.
Future<void> showNewModeSheet(BuildContext context) async {
  final preset = await showAppSheet<ModePreset>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Tr(
              'New trip or event',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final p in ModePreset.all)
            AppListTile(
              leading: CircleAvatar(
                backgroundColor: Color(p.colorValue),
                child: KeyIcon(p.iconKey, color: Colors.white, size: 20),
              ),
              title: Text(p.title),
              subtitle: Text(p.subtitle),
              onTap: () => Navigator.of(context).pop(p),
            ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
  if (preset == null || !context.mounted) return;
  await context.push('/more/modes/new?preset=${preset.key}');
}
