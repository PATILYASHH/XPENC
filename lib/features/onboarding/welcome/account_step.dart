import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/currency.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/money.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../data/tables.dart' show AccountType;
import 'welcome_draft.dart';
import 'welcome_flow.dart';
import 'welcome_motion.dart';

/// Lets the flow's own Next and Skip reach the half-typed account.
class AccountFormController {
  final name = TextEditingController();
  final amount = TextEditingController();

  /// Keeps what's typed as an account; false when it can't be kept yet.
  bool Function()? _commit;

  bool commit() => _commit?.call() ?? true;

  void clear() {
    name.clear();
    amount.clear();
  }

  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

/// Page 5: the accounts. One small form whose card fills in as it's typed;
/// each account added joins the row under it. Skippable.
class AccountStep extends StatefulWidget {
  const AccountStep({
    required this.draft,
    required this.form,
    required this.onChanged,
    super.key,
  });

  final WelcomeDraft draft;
  final AccountFormController form;
  final VoidCallback onChanged;

  @override
  State<AccountStep> createState() => _AccountStepState();
}

class _AccountStepState extends State<AccountStep> {
  static const _types = [AccountType.bank, AccountType.cash, AccountType.card];

  /// One per account of a type, so two banks don't look alike.
  static const _colors = <AccountType, List<int>>{
    AccountType.cash: [0xFF16A34A],
    AccountType.bank: [0xFF2563EB, 0xFF0D9488, 0xFF4F46E5, 0xFF0EA5E9],
    AccountType.card: [0xFF7C3AED, 0xFFE11D48, 0xFFF97316, 0xFF475569],
  };

  AccountType _type = AccountType.bank;
  String? _problem;

  TextEditingController get _name => widget.form.name;
  TextEditingController get _amount => widget.form.amount;

  Currency get _currency => widget.draft.currency ?? kDefaultCurrency;

  bool get _cash => _type == AccountType.cash;

  int get _color {
    final all = _colors[_type]!;
    final used = widget.draft.accounts.where((a) => a.type == _type).length;
    return all[used % all.length];
  }

  /// Never negative; null when what's typed isn't an amount.
  Money? get _typed => _amount.text.trim().isEmpty
      ? const Money.zero()
      : Money.tryParseTyped(_amount.text)?.abs;

  @override
  void initState() {
    super.initState();
    widget.form._commit = _keepIfFilled;
    _name.addListener(_retype);
    _amount.addListener(_retype);
  }

  @override
  void dispose() {
    _name.removeListener(_retype);
    _amount.removeListener(_retype);
    if (widget.form._commit == _keepIfFilled) widget.form._commit = null;
    super.dispose();
  }

  void _retype() => setState(() => _problem = null);

  bool _keepIfFilled() {
    final untouched = _name.text.trim().isEmpty && _amount.text.trim().isEmpty;
    return untouched || _add();
  }

  bool _add() {
    final name = _cash ? tr('Cash') : _name.text.trim();
    final amount = _typed;
    if (name.isEmpty || amount == null) {
      setState(
        () => _problem = name.isEmpty
            ? tr('Give the account a name.')
            : tr("That isn't an amount."),
      );
      return false;
    }
    final accounts = widget.draft.accounts;
    // There's one Cash account; typing it again corrects it.
    if (_cash) accounts.removeWhere((a) => a.type == AccountType.cash);
    accounts.add(
      DraftAccount(type: _type, name: name, amount: amount, color: _color),
    );
    HapticFeedback.mediumImpact();
    widget.form.clear();
    widget.onChanged();
    return true;
  }

  static IconData iconOf(AccountType type) => switch (type) {
    AccountType.cash => Icons.payments_rounded,
    AccountType.card => Icons.credit_card_rounded,
    _ => Icons.account_balance_rounded,
  };

  String _labelOf(AccountType type) => switch (type) {
    AccountType.cash => tr('Cash'),
    AccountType.card => tr('Credit card'),
    _ => tr('Bank'),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accounts = widget.draft.accounts;
    final typedName = _name.text.trim();

    return WelcomePage(
      title: tr('Where is your money?'),
      subtitle: tr(
        'Add the accounts you use and what is in them today. You can skip '
        'this and add them later.',
      ),
      children: [
        _FlipCard(
          face: _type,
          child: _MoneyCard(
            icon: iconOf(_type),
            kind: _labelOf(_type),
            name: _cash
                ? tr('Cash in hand')
                : typedName.isEmpty
                ? tr('Account name')
                : typedName,
            caption: _type == AccountType.card
                ? tr('You owe')
                : tr('Balance today'),
            amount: MoneyFormat.symbolIn(
              _typed ?? const Money.zero(),
              _currency,
            ),
            color: Color(_color),
          ),
        ),
        const SizedBox(height: 18),
        SegmentedButton<AccountType>(
          showSelectedIcon: false,
          segments: [
            for (final t in _types)
              ButtonSegment(
                value: t,
                label: Text(
                  _labelOf(t),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          selected: {_type},
          onSelectionChanged: (s) => setState(() {
            _type = s.first;
            _problem = null;
          }),
        ),
        const SizedBox(height: 16),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _cash
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 12),
                  child: TextField(
                    key: const Key('welcome-account-name'),
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: tr('Account name'),
                      hintText: _type == AccountType.card
                          ? tr('e.g. my travel card')
                          : tr('e.g. my salary account'),
                    ),
                  ),
                ),
        ),
        TextField(
          key: const Key('welcome-account-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(amountChars)],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _keepIfFilled(),
          decoration: InputDecoration(
            labelText: _type == AccountType.card
                ? tr('What you owe on it')
                : tr('Balance today'),
            prefixText: '${_currency.shownSymbol} ',
            errorText: _problem,
          ),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          key: const Key('welcome-account-add'),
          onPressed: _add,
          icon: const AppIcon(Icons.add_rounded),
          label: const Tr('Add this account'),
        ),
        const SizedBox(height: 18),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final a in accounts)
                Enter(
                  key: ObjectKey(a),
                  from: const Offset(0, -60),
                  scale: 1.08,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsetsDirectional.only(start: 16),
                    decoration: BoxDecoration(
                      color: welcomeCardColor(context),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Row(
                      children: [
                        AppIcon(iconOf(a.type), color: Color(a.color)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            a.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          MoneyFormat.symbolIn(
                            a.type == AccountType.card ? -a.amount : a.amount,
                            _currency,
                          ),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Remove'),
                          onPressed: () {
                            accounts.remove(a);
                            widget.onChanged();
                          },
                          icon: const AppIcon(Icons.close_rounded, size: 20),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What an amount may be typed with, either mark as the decimal one.
final amountChars = RegExp('[0-9.,]');

class _MoneyCard extends StatelessWidget {
  const _MoneyCard({
    required this.icon,
    required this.kind,
    required this.name,
    required this.caption,
    required this.amount,
    required this.color,
  });

  final IconData icon;
  final String kind;
  final String name;
  final String caption;
  final String amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const ink = Colors.white;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          height: 184,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            // Darkened, so white text holds up on every account colour.
            color: Color.lerp(color, Colors.black, 0.28),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.3),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppIcon(icon, color: ink, size: 26),
                  const Spacer(),
                  Text(
                    kind,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: ink.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                caption,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: ink.withValues(alpha: 0.85),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  amount,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Turns the card right round when [face] changes, swapping what's on it
/// halfway, while it's edge-on. Typing changes the child but not [face], so
/// that only repaints it.
class _FlipCard extends StatefulWidget {
  const _FlipCard({required this.face, required this.child});

  final Object face;
  final Widget child;

  @override
  State<_FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<_FlipCard>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: 1,
  );
  late Widget _before = widget.child;

  @override
  void didUpdateWidget(_FlipCard old) {
    super.didUpdateWidget(old);
    if (old.face != widget.face && !welcomeMotionOff(context)) {
      _before = old.child;
      _turn.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _turn,
      builder: (context, _) {
        final t = Curves.easeInOutCubic.transform(_turn.value);
        final half = t < 0.5;
        final angle = (half ? t : t - 1) * math.pi;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle),
          child: half ? _before : widget.child,
        );
      },
    );
  }
}
