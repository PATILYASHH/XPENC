import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/l10n/l10n.dart';
import '../../data/database.dart';
import '../../data/investments_db.dart';
import '../../data/providers.dart';
import 'investments_math.dart';

// ── Providers ───────────────────────────────────────────────────────────────

final investmentGroupsProvider = StreamProvider<List<InvestmentGroupRow>>(
  (ref) => ref.watch(dbProvider).watchInvestmentGroups(),
);

final holdingsProvider = StreamProvider<List<HoldingRow>>(
  (ref) => ref.watch(dbProvider).watchHoldings(),
);

final holdingEventsProvider = StreamProvider<List<HoldingEventRow>>(
  (ref) => ref.watch(dbProvider).watchHoldingEvents(),
);

// ── Shared bits ─────────────────────────────────────────────────────────────

const investmentColors = <int>[
  0xFF2563EB,
  0xFF16A34A,
  0xFFF59E0B,
  0xFF9333EA,
  0xFFDC2626,
  0xFF0891B2,
  0xFFDB2777,
  0xFF65A30D,
];

const investmentIcons = <String>[
  'stocks',
  'profit',
  'bitcoin',
  'jewelry',
  'savings',
  'bank',
  'apartment',
  'dollar',
  'coins',
  'flag',
];

/// Ready-made groups for someone starting out — any name works.
const investmentGroupPresets = <(String, String, int)>[
  ('Stocks', 'stocks', 0xFF2563EB),
  ('Crypto', 'bitcoin', 0xFFF59E0B),
  ('Mutual funds', 'profit', 0xFF16A34A),
  ('Gold', 'jewelry', 0xFFCA8A04),
  ('US stocks', 'dollar', 0xFF9333EA),
];

/// Green for profit, red for loss, plain for nothing either way.
Color pnlColor(Money m, ColorScheme cs) => m.isPositive
    ? AppColors.income
    : m.isNegative
    ? AppColors.expense
    : cs.onSurfaceVariant;

/// `+₹1,240` / `-₹310`.
String signedMoney(Money m) =>
    '${m.isNegative ? '-' : (m.isPositive ? '+' : '')}${MoneyFormat.symbol(m.abs)}';

double? parseUnits(String text) {
  final t = text.trim().replaceAll(',', '');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v == null || !v.isFinite ? null : v;
}

final _unitsFormatter = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'));

Widget _unitsField({
  Key? key,
  required TextEditingController controller,
  required String label,
  String? hint,
  String? prefix,
  String? helper,
  bool autofocus = false,
  ValueChanged<String>? onChanged,
}) => TextField(
  key: key,
  controller: controller,
  autofocus: autofocus,
  keyboardType: const TextInputType.numberWithOptions(decimal: true),
  inputFormatters: [_unitsFormatter],
  onChanged: onChanged,
  decoration: InputDecoration(
    labelText: label,
    hintText: hint,
    prefixText: prefix,
    helperText: helper,
  ),
);

Future<T?> _sheet<T>(BuildContext context, Widget child) => showAppSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (_) => child,
);

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 4,
        bottom:
            MediaQuery.of(context).padding.bottom +
            MediaQuery.of(context).viewInsets.bottom +
            20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

void _error(BuildContext context, Object e) {
  final message = e is ArgumentError
      ? (e.message?.toString() ?? tr('Could not save.'))
      : tr('Could not save.');
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onChanged, this.label});

  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return OutlinedButton.icon(
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date.isAfter(now) ? now : date,
          firstDate: DateTime(1980),
          lastDate: now,
        );
        if (picked == null) return;
        final today =
            picked.year == now.year &&
            picked.month == now.month &&
            picked.day == now.day;
        onChanged(today ? now : picked);
      },
      icon: const AppIcon(Icons.event_outlined, size: 18),
      label: Text(
        '${label ?? tr('Date')}: ${DateFormat('d MMM yyyy').format(date)}',
      ),
    );
  }
}

// ── Group ───────────────────────────────────────────────────────────────────

/// New group, or edit [existing]. Pops the group's id.
Future<int?> showInvestmentGroupSheet(
  BuildContext context, {
  InvestmentGroupRow? existing,
}) => _sheet<int>(context, _GroupSheet(existing: existing));

class _GroupSheet extends ConsumerStatefulWidget {
  const _GroupSheet({this.existing});

  final InvestmentGroupRow? existing;

  @override
  ConsumerState<_GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends ConsumerState<_GroupSheet> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late int _color = widget.existing?.colorValue ?? investmentColors.first;
  late String _icon = widget.existing?.iconKey ?? investmentIcons.first;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final db = ref.read(dbProvider);
    final navigator = Navigator.of(context);
    try {
      final existing = widget.existing;
      if (existing == null) {
        final id = await db.addInvestmentGroup(
          name: _name.text,
          colorValue: _color,
          iconKey: _icon,
        );
        navigator.pop(id);
      } else {
        await db.updateInvestmentGroup(
          id: existing.id,
          name: _name.text,
          colorValue: _color,
          iconKey: _icon,
        );
        navigator.pop(existing.id);
      }
    } catch (e) {
      if (mounted) _error(context, e);
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing!;
    final navigator = Navigator.of(context);
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Delete "{0}"?', [existing.name])),
        content: const Tr(
          'Every holding in it and its price history go too. Your accounts '
          'are not touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Tr('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(dbProvider).deleteInvestmentGroup(existing.id);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final editing = widget.existing != null;
    return _SheetFrame(
      title: editing ? tr('Edit group') : tr('New group'),
      children: [
        TextField(
          key: const Key('investment-group-name'),
          controller: _name,
          autofocus: !editing,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: tr('Name'),
            hintText: tr('e.g. Indian stocks, Crypto, Mutual funds'),
            counterText: '',
          ),
        ),
        if (!editing) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (name, icon, color) in investmentGroupPresets)
                ActionChip(
                  label: Text(tr(name)),
                  avatar: AppIcon(AppIcons.resolve(icon), size: 16),
                  onPressed: () => setState(() {
                    _name.text = tr(name);
                    _icon = icon;
                    _color = color;
                  }),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final c in investmentColors)
              GestureDetector(
                onTap: () => setState(() => _color = c),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                    border: _color == c
                        ? Border.all(color: cs.onSurface, width: 2.5)
                        : null,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final k in investmentIcons)
              GestureDetector(
                onTap: () => setState(() => _icon = k),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _icon == k
                        ? Color(_color).withValues(alpha: 0.15)
                        : null,
                    border: Border.all(
                      color: _icon == k ? Color(_color) : cs.outline,
                      width: _icon == k ? 2 : 1,
                    ),
                  ),
                  child: AppIcon(
                    AppIcons.resolve(k),
                    color: _icon == k ? Color(_color) : cs.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('investment-group-save'),
          onPressed: _save,
          child: const Tr('Save'),
        ),
        if (editing) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _delete,
            style: TextButton.styleFrom(foregroundColor: cs.error),
            child: const Tr('Delete group'),
          ),
        ],
      ],
    );
  }
}

// ── Holding ─────────────────────────────────────────────────────────────────

/// Add a holding (into [groupId], if given), or edit [existing].
Future<void> showHoldingSheet(
  BuildContext context, {
  HoldingRow? existing,
  int? groupId,
}) => _sheet<void>(context, _HoldingSheet(existing: existing, groupId: groupId));

class _HoldingSheet extends ConsumerStatefulWidget {
  const _HoldingSheet({this.existing, this.groupId});

  final HoldingRow? existing;
  final int? groupId;

  @override
  ConsumerState<_HoldingSheet> createState() => _HoldingSheetState();
}

class _HoldingSheetState extends ConsumerState<_HoldingSheet> {
  late final HoldingRow? _h = widget.existing;
  late final _name = TextEditingController(text: _h?.name ?? '');
  late final _symbol = TextEditingController(text: _h?.symbol ?? '');
  late final _qty = TextEditingController(
    text: _h == null ? '' : formatUnits(_h.quantity),
  );
  late final _buy = TextEditingController(
    text: _h == null ? '' : formatUnits(_h.buyPrice),
  );
  final _current = TextEditingController();
  late final _note = TextEditingController(text: _h?.note ?? '');
  late int? _groupId = _h?.groupId ?? widget.groupId;
  late DateTime _boughtAt = _h?.boughtAt ?? DateTime.now();

  @override
  void dispose() {
    for (final c in [_name, _symbol, _qty, _buy, _current, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _newGroup() async {
    final id = await showInvestmentGroupSheet(context);
    if (id != null && mounted) setState(() => _groupId = id);
  }

  Future<void> _save() async {
    final groupId = _groupId;
    if (groupId == null) {
      _error(context, ArgumentError(tr('Choose a group.')));
      return;
    }
    final qty = parseUnits(_qty.text);
    final buy = parseUnits(_buy.text);
    if (qty == null || buy == null) {
      _error(context, ArgumentError(tr('Enter the quantity and the price.')));
      return;
    }
    final db = ref.read(dbProvider);
    final navigator = Navigator.of(context);
    try {
      final h = _h;
      if (h == null) {
        await db.addHolding(
          groupId: groupId,
          name: _name.text,
          symbol: _symbol.text,
          quantity: qty,
          buyPrice: buy,
          currentPrice: parseUnits(_current.text),
          boughtAt: _boughtAt,
          note: _note.text,
        );
      } else {
        await db.updateHolding(
          id: h.id,
          groupId: groupId,
          name: _name.text,
          symbol: _symbol.text,
          quantity: qty,
          buyPrice: buy,
          note: _note.text,
        );
      }
      navigator.pop();
    } catch (e) {
      if (mounted) _error(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final groups = ref.watch(investmentGroupsProvider).valueOrNull ?? const [];
    final editing = _h != null;
    final qty = parseUnits(_qty.text);
    final buy = parseUnits(_buy.text);
    final current = parseUnits(_current.text) ?? buy;
    final invested = qty == null || buy == null ? null : moneyOf(qty, buy);
    final value = qty == null || current == null ? null : moneyOf(qty, current);
    final symbol = MoneyFormat.currency.symbol;

    return _SheetFrame(
      title: editing ? tr('Edit holding') : tr('Add a holding'),
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                key: ValueKey('holding-group-$_groupId-${groups.length}'),
                initialValue: groups.any((g) => g.id == _groupId)
                    ? _groupId
                    : null,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Group')),
                items: [
                  for (final g in groups)
                    DropdownMenuItem(value: g.id, child: Text(g.name)),
                ],
                onChanged: (v) => setState(() => _groupId = v),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: tr('New group'),
              onPressed: _newGroup,
              icon: const AppIcon(Icons.create_new_folder_outlined),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                key: const Key('holding-name'),
                controller: _name,
                autofocus: !editing,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: tr('Name'),
                  hintText: tr('e.g. Reliance, Bitcoin'),
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _symbol,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: tr('Symbol (optional)'),
                  hintText: 'BTC',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _unitsField(
                key: const Key('holding-qty'),
                controller: _qty,
                label: tr('Quantity'),
                hint: '10 or 0.0025',
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _unitsField(
                key: const Key('holding-buy'),
                controller: _buy,
                label: editing ? tr('Avg price paid') : tr('Price paid'),
                hint: tr('per unit'),
                prefix: symbol,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        if (!editing) ...[
          const SizedBox(height: 12),
          _unitsField(
            key: const Key('holding-current'),
            controller: _current,
            label: tr('Current price (optional)'),
            hint: tr('per unit — same as paid if left empty'),
            prefix: symbol,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          _DateField(
            date: _boughtAt,
            label: tr('Bought on'),
            onChanged: (d) => setState(() => _boughtAt = d),
          ),
        ] else ...[
          const SizedBox(height: 6),
          Tr(
            'For fixing a typo. Bought more or sold some? Use Buy or Sell on '
            'its page, so the history stays right.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
        if (invested != null) ...[
          const SizedBox(height: 12),
          Text(
            value == null || editing
                ? tr('Invested {0}', [MoneyFormat.symbol(invested)])
                : tr('Invested {0} · worth {1} · {2}', [
                    MoneyFormat.symbol(invested),
                    MoneyFormat.symbol(value),
                    signedMoney(value - invested),
                  ]),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: value == null || editing
                  ? cs.onSurfaceVariant
                  : pnlColor(value - invested, cs),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLines: 2,
          decoration: InputDecoration(labelText: tr('Note (optional)')),
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('holding-save'),
          onPressed: _save,
          child: const Tr('Save'),
        ),
      ],
    );
  }
}

// ── Price ───────────────────────────────────────────────────────────────────

Future<void> showHoldingPriceSheet(BuildContext context, HoldingRow h) =>
    _sheet<void>(context, _PriceSheet(holding: h));

class _PriceSheet extends ConsumerStatefulWidget {
  const _PriceSheet({required this.holding});

  final HoldingRow holding;

  @override
  ConsumerState<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends ConsumerState<_PriceSheet> {
  late final _price = TextEditingController(
    text: formatUnits(widget.holding.currentPrice),
  );

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final price = parseUnits(_price.text);
    if (price == null) {
      _error(context, ArgumentError(tr('Enter a price of zero or more.')));
      return;
    }
    final navigator = Navigator.of(context);
    try {
      await ref.read(dbProvider).updateHoldingPrice(widget.holding.id, price);
      navigator.pop();
    } catch (e) {
      if (mounted) _error(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final h = widget.holding;
    final price = parseUnits(_price.text);
    final value = price == null ? null : moneyOf(h.quantity, price);
    final pnl = value == null ? null : value - h.invested;
    return _SheetFrame(
      title: tr('Update price · {0}', [h.name]),
      children: [
        _unitsField(
          key: const Key('holding-new-price'),
          controller: _price,
          autofocus: true,
          label: tr('Price now, per unit'),
          prefix: MoneyFormat.currency.symbol,
          helper: tr('Last: {0} on {1}', [
            formatUnits(h.currentPrice),
            DateFormat('d MMM').format(h.priceUpdatedAt),
          ]),
          onChanged: (_) => setState(() {}),
        ),
        if (value != null && pnl != null) ...[
          const SizedBox(height: 12),
          Text(
            tr('Worth {0} · {1} ({2})', [
              MoneyFormat.symbol(value),
              signedMoney(pnl),
              formatPct(
                h.invested.isZero ? 0 : pnl.paise / h.invested.paise * 100,
              ),
            ]),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: pnlColor(pnl, cs),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('holding-price-save'),
          onPressed: _save,
          child: const Tr('Update'),
        ),
      ],
    );
  }
}

// ── Buy / sell ──────────────────────────────────────────────────────────────

Future<void> showHoldingTradeSheet(
  BuildContext context,
  HoldingRow h, {
  required bool sell,
}) => _sheet<void>(context, _TradeSheet(holding: h, sell: sell));

class _TradeSheet extends ConsumerStatefulWidget {
  const _TradeSheet({required this.holding, required this.sell});

  final HoldingRow holding;
  final bool sell;

  @override
  ConsumerState<_TradeSheet> createState() => _TradeSheetState();
}

class _TradeSheetState extends ConsumerState<_TradeSheet> {
  final _qty = TextEditingController();
  late final _price = TextEditingController(
    text: formatUnits(widget.holding.currentPrice),
  );
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final qty = parseUnits(_qty.text);
    final price = parseUnits(_price.text);
    if (qty == null || price == null) {
      _error(context, ArgumentError(tr('Enter the quantity and the price.')));
      return;
    }
    final db = ref.read(dbProvider);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (widget.sell) {
        final booked = await db.sellHolding(
          widget.holding.id,
          quantity: qty,
          price: price,
          at: _date,
        );
        navigator.pop();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                booked.isNegative
                    ? tr('Sold · {0} loss booked', [MoneyFormat.symbol(booked.abs)])
                    : tr('Sold · {0} profit booked', [MoneyFormat.symbol(booked)]),
              ),
            ),
          );
      } else {
        await db.buyMore(
          widget.holding.id,
          quantity: qty,
          price: price,
          at: _date,
        );
        navigator.pop();
      }
    } catch (e) {
      if (mounted) _error(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final h = widget.holding;
    final qty = parseUnits(_qty.text);
    final price = parseUnits(_price.text);
    String? preview;
    Color? previewColor;
    if (qty != null && price != null && qty > 0) {
      if (widget.sell) {
        final booked = Money(((price - h.buyPrice) * qty * 100).round());
        preview = tr('Gets {0} · {1} vs what you paid', [
          MoneyFormat.symbol(moneyOf(qty, price)),
          signedMoney(booked),
        ]);
        previewColor = pnlColor(booked, cs);
      } else {
        final total = h.quantity + qty;
        final avg = (h.quantity * h.buyPrice + qty * price) / total;
        preview = tr('Costs {0} · new average {1} for {2}', [
          MoneyFormat.symbol(moneyOf(qty, price)),
          formatUnits(avg),
          formatUnits(total),
        ]);
      }
    }

    return _SheetFrame(
      title: widget.sell
          ? tr('Sell · {0}', [h.name])
          : tr('Buy more · {0}', [h.name]),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _unitsField(
                key: const Key('trade-qty'),
                controller: _qty,
                autofocus: true,
                label: tr('Quantity'),
                helper: widget.sell
                    ? tr('You hold {0}', [formatUnits(h.quantity)])
                    : null,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _unitsField(
                key: const Key('trade-price'),
                controller: _price,
                label: tr('Price per unit'),
                prefix: MoneyFormat.currency.symbol,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        if (widget.sell)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () =>
                  setState(() => _qty.text = formatUnits(h.quantity)),
              child: const Tr('Sell all'),
            ),
          ),
        const SizedBox(height: 8),
        _DateField(date: _date, onChanged: (d) => setState(() => _date = d)),
        if (preview != null) ...[
          const SizedBox(height: 12),
          Text(
            preview,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: previewColor ?? cs.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 6),
        Tr(
          'Only updates this tracker. To move the money too, add a transfer '
          'from or to your account.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('trade-save'),
          onPressed: _save,
          child: Text(widget.sell ? tr('Sell') : tr('Buy')),
        ),
      ],
    );
  }
}
