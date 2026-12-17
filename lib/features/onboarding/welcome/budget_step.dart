import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/money.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/tables.dart' show CategoryKind;
import 'account_step.dart' show amountChars;
import 'welcome_draft.dart';
import 'welcome_flow.dart';
import 'welcome_motion.dart';

/// Page 6: a monthly limit for the categories that matter. The ring fills
/// with each category's colour as its amount is typed. Skippable.
class BudgetStep extends ConsumerStatefulWidget {
  const BudgetStep({required this.draft, required this.onChanged, super.key});

  final WelcomeDraft draft;
  final VoidCallback onChanged;

  @override
  ConsumerState<BudgetStep> createState() => _BudgetStepState();
}

class _BudgetStepState extends ConsumerState<BudgetStep> {
  static const _few = 5;

  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final draft = widget.draft;
    final currency = draft.currency ?? kDefaultCurrency;
    final categories = [
      for (final c
          in ref.watch(categoriesProvider(CategoryKind.expense)).valueOrNull ??
              const <CategoryRow>[])
        if (c.parentId == null) c,
    ];
    final shown = _all ? categories : categories.take(_few).toList();

    return WelcomePage(
      title: tr('Set a monthly budget'),
      subtitle: tr(
        'Type a limit where you want one and leave the rest empty. You can '
        'skip this and set them later.',
      ),
      children: [
        _BudgetRing(
          slices: [
            for (final c in categories)
              (
                color: Color(c.colorValue),
                value: (draft.budgets[c.id] ?? const Money.zero()).paise,
              ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  MoneyFormat.symbolIn(draft.budgetTotal, currency),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
              Tr(
                'a month',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        for (final c in shown)
          _BudgetRow(
            key: ValueKey(c.id),
            category: c,
            currency: currency,
            initial: draft.budgets[c.id],
            onChanged: (m) {
              if (m == null || !m.isPositive) {
                draft.budgets.remove(c.id);
              } else {
                draft.budgets[c.id] = m;
              }
              widget.onChanged();
            },
          ),
        if (!_all && categories.length > _few)
          TextButton(
            onPressed: () => setState(() => _all = true),
            child: const Tr('More categories'),
          ),
      ],
    );
  }
}

class _BudgetRow extends StatefulWidget {
  const _BudgetRow({
    required this.category,
    required this.currency,
    required this.initial,
    required this.onChanged,
    super.key,
  });

  final CategoryRow category;
  final Currency currency;
  final Money? initial;
  final ValueChanged<Money?> onChanged;

  @override
  State<_BudgetRow> createState() => _BudgetRowState();
}

class _BudgetRowState extends State<_BudgetRow> {
  late final _amount = TextEditingController(
    text: widget.initial == null
        ? ''
        : widget.initial!.rupees
              .toStringAsFixed(2)
              .replaceFirst(RegExp(r'\.00$'), ''),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = Color(widget.category.colorValue);
    final on = _amount.text.trim().isNotEmpty;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4),
      decoration: BoxDecoration(
        color: welcomeCardColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: on ? color : cs.outline),
      ),
      child: Row(
        children: [
          AnimatedScale(
            scale: on ? 1.15 : 1,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutBack,
            child: KeyIcon(widget.category.iconKey, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              widget.category.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
          ),
          SizedBox(
            width: 132,
            child: TextField(
              key: Key('welcome-budget-${widget.category.name}'),
              controller: _amount,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [FilteringTextInputFormatter.allow(amountChars)],
              textInputAction: TextInputAction.next,
              onChanged: (text) {
                setState(() {});
                widget.onChanged(Money.tryParseTyped(text));
              },
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: kTabularFigures,
              ),
              decoration: InputDecoration(
                hintText: '${widget.currency.shownSymbol} 0',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 14,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

typedef _Slice = ({Color color, int value});

class _BudgetRing extends StatefulWidget {
  const _BudgetRing({required this.slices, required this.child});

  final List<_Slice> slices;
  final Widget child;

  @override
  State<_BudgetRing> createState() => _BudgetRingState();
}

class _BudgetRingState extends State<_BudgetRing>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    value: 1,
  );
  late List<double> _from = _shares(widget.slices);
  late List<double> _to = _from;

  static List<double> _shares(List<_Slice> slices) {
    final total = slices.fold(0, (sum, s) => sum + s.value);
    return [for (final s in slices) total == 0 ? 0.0 : s.value / total];
  }

  List<double> get _now {
    final t = Curves.easeOutCubic.transform(_move.value);
    return [
      for (var i = 0; i < _to.length; i++)
        (i < _from.length ? _from[i] : 0.0) * (1 - t) + _to[i] * t,
    ];
  }

  @override
  void didUpdateWidget(_BudgetRing old) {
    super.didUpdateWidget(old);
    // From wherever it has got to, so typing fast never makes it jump.
    _from = _now;
    _to = _shares(widget.slices);
    if (welcomeMotionOff(context)) {
      _move.value = 1;
    } else {
      _move.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: SizedBox.square(
        dimension: 176,
        child: AnimatedBuilder(
          animation: _move,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: widget.child,
            ),
          ),
          builder: (context, child) => CustomPaint(
            painter: _RingPainter(_now, [
              for (final s in widget.slices) s.color,
            ], cs.onSurface.withValues(alpha: 0.1)),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.shares, this.colors, this.track);

  final List<double> shares;
  final List<Color> colors;
  final Color track;

  static const _width = 16.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(_width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    // A sliver of track between slices, unless one slice is the whole ring.
    final gap = shares.where((s) => s > 0.001).length > 1 ? 0.035 : 0.0;
    var start = -math.pi / 2;
    for (var i = 0; i < shares.length; i++) {
      final sweep = shares[i] * 2 * math.pi;
      if (sweep > gap) {
        canvas.drawArc(
          rect,
          start + gap / 2,
          sweep - gap,
          false,
          paint..color = colors[i],
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => true;
}
