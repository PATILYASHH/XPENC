import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/pin_pad.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import 'lock_screen_keypad.dart';
import '../../core/l10n/l10n.dart';

const _pinLengthOptions = [4, 5, 6];

enum _Step { verifyCurrent, enterNew, confirmNew }

/// What [SetPasscodeScreen] is setting.
enum PasscodeFlow {
  /// The PIN: set, or changed after the current one.
  pin,

  /// The duress PIN (GitHub #245): after the real PIN, a new one exactly as
  /// long as it and different from it.
  duress,
}

/// Set, change, or remove the passcode — or the duress PIN, with [flow].
/// [isRemoving] skips straight to clearing it once the current PIN
/// verifies — there's no "new PIN" step.
class SetPasscodeScreen extends ConsumerStatefulWidget {
  const SetPasscodeScreen({
    this.isRemoving = false,
    this.flow = PasscodeFlow.pin,
    this.thenEnableBiometric = false,
    super.key,
  });

  final bool isRemoving;
  final PasscodeFlow flow;

  /// Turn on fingerprint/face unlock once the PIN is saved — when that
  /// switch was what sent the user here (GitHub #245: it's shown before a
  /// PIN exists, and sets one up first).
  final bool thenEnableBiometric;

  @override
  ConsumerState<SetPasscodeScreen> createState() => _SetPasscodeScreenState();
}

class _SetPasscodeScreenState extends ConsumerState<SetPasscodeScreen> {
  late _Step _step;
  String _pin = '';
  String _newPinPending = '';
  bool _error = false;
  bool _checking = false;

  /// Why [_error] is up, when it's not the step's usual message.
  String? _errorText;

  bool get _duress => widget.flow == PasscodeFlow.duress;

  /// Bumped every time [_pin] resets for a fresh attempt, so a `scrambled`
  /// [LockScreenKeypad] reshuffles — see its `attempt` doc.
  int _attempt = 0;

  /// Only meaningful while entering/confirming a *new* PIN — the length of
  /// the *current* one (verifyCurrent) always comes from what's already
  /// stored, via [passcodeLengthProvider]. Defaults to the existing length
  /// when changing a passcode, so switching it is opt-in, not forced.
  late int _newPinLength;

  @override
  void initState() {
    super.initState();
    final hasPasscode = ref.read(hasPasscodeProvider);
    _step = hasPasscode ? _Step.verifyCurrent : _Step.enterNew;
    _newPinLength = ref.read(passcodeLengthProvider);
  }

  String get _title => switch (_step) {
    _Step.verifyCurrent =>
      _duress ? tr('Enter your PIN') : tr('Enter current PIN'),
    _Step.enterNew => _duress ? tr('Choose a duress PIN') : tr('Set a new PIN'),
    _Step.confirmNew => _duress ? tr('Confirm duress PIN') : tr('Confirm PIN'),
  };

  int get _pinLength => _step == _Step.verifyCurrent
      ? ref.read(passcodeLengthProvider)
      : _newPinLength;

  void _onLengthChanged(int length) {
    setState(() {
      _newPinLength = length;
      _pin = '';
      _error = false;
      _attempt++;
    });
  }

  void _onDigit(String d) {
    if (_checking || _pin.length >= _pinLength) return;
    setState(() {
      _error = false;
      _errorText = null;
      _pin += d;
    });
    if (_pin.length == _pinLength) _submitStep();
  }

  void _onBackspace() {
    if (_checking || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submitStep() async {
    switch (_step) {
      case _Step.verifyCurrent:
        setState(() => _checking = true);
        final ok = await ref.read(dbProvider).verifyPasscode(_pin);
        if (!mounted) return;
        if (!ok) {
          setState(() {
            _error = true;
            _checking = false;
            _pin = '';
            _attempt++;
          });
          return;
        }
        if (widget.isRemoving) {
          if (_duress) {
            await ref.read(dbProvider).clearDuressPin();
          } else {
            await ref.read(dbProvider).clearPasscode();
          }
          if (!mounted) return;
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: _duress
                    ? const Tr('Duress PIN turned off')
                    : const Tr('Passcode removed'),
              ),
            );
          return;
        }
        setState(() {
          _step = _Step.enterNew;
          _checking = false;
          _pin = '';
          _attempt++;
        });

      case _Step.enterNew:
        setState(() {
          _newPinPending = _pin;
          _step = _Step.confirmNew;
          _pin = '';
          _attempt++;
        });

      case _Step.confirmNew:
        if (_pin != _newPinPending) {
          setState(() {
            _error = true;
            _pin = '';
            _step = _Step.enterNew;
            _newPinPending = '';
            _attempt++;
          });
          return;
        }
        setState(() => _checking = true);
        final db = ref.read(dbProvider);
        final saved = _duress
            ? await db.setDuressPin(_pin)
            : await db.setPasscode(_pin);
        if (!mounted) return;
        if (!saved) {
          // The one way either can be refused here: the two PINs the same.
          setState(() {
            _error = true;
            _errorText = _duress
                ? tr("That's your PIN — the duress PIN must be different")
                : tr("That's your duress PIN — choose a different PIN");
            _checking = false;
            _pin = '';
            _step = _Step.enterNew;
            _newPinPending = '';
            _attempt++;
          });
          return;
        }
        if (widget.thenEnableBiometric) await db.setBiometricEnabled(true);
        if (!mounted) return;

        Navigator.of(context).pop();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: _duress
                  ? const Tr('Duress PIN set')
                  : const Tr('Passcode set'),
            ),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppTopBar(
        title: _duress ? const Tr('Duress PIN') : const Tr('Passcode'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 2),
            Text(
              _title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            if (_error)
              Text(
                _errorText ??
                    (_step == _Step.enterNew
                        ? tr("PINs didn't match — try again")
                        : tr('Wrong PIN')),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            const SizedBox(height: 18),
            PinDots(entered: _pin.length, length: _pinLength, error: _error),
            // A duress PIN is always the real PIN's length — see
            // [AppDatabase.setDuressPin] — so there's nothing to choose.
            if (_step == _Step.enterNew && _duress) ...[
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  tr(
                    'Same length as your PIN ({0} digits), and different '
                    'from it.',
                    [_newPinLength],
                  ),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (_step == _Step.enterNew && !_duress) ...[
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: SegmentedButton<int>(
                  segments: [
                    for (final n in _pinLengthOptions)
                      ButtonSegment(
                        value: n,
                        label: Text(tr('{0} digits', [n])),
                      ),
                  ],
                  selected: {_newPinLength},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => _onLengthChanged(s.first),
                ),
              ),
              if (ref.watch(hasDuressPinProvider) &&
                  _newPinLength != ref.read(passcodeLengthProvider)) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Tr(
                    'A new length turns your duress PIN off — set it again '
                    'afterwards.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ],
            const Spacer(flex: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: LockScreenKeypad(
                style: ref.watch(lockScreenStyleProvider),
                attempt: _attempt,
                onDigit: _onDigit,
                onBackspace: _onBackspace,
              ),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }
}
