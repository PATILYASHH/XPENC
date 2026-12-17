import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/money.dart';
import '../../../core/platform/platform_features.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../core/widgets/motion.dart';
import '../../../data/providers.dart';
import '../../settings/currency_picker_sheet.dart';
import '../country_step.dart';
import 'welcome_draft.dart';
import 'welcome_flow.dart';
import 'welcome_motion.dart';

/// XPENC web ships its own fonts rather than fetching any (see
/// web/fallback_fonts) and has none for Japanese yet — picking it here would
/// turn every word into boxes.
bool _canShow(AppLanguage l) => !PlatformFeatures.isWeb || l.code != 'ja';

/// Page 4: country, currency and language. The country brings its currency
/// with it, which can still be changed on its own; the language switches
/// this very page as it's tapped.
class RegionStep extends ConsumerWidget {
  const RegionStep({required this.draft, required this.onChanged, super.key});

  final WelcomeDraft draft;
  final VoidCallback onChanged;

  Future<void> _pickCountry(BuildContext context) async {
    final choice = await Navigator.of(context).push(
      MaterialPageRoute<CurrencyChoice>(
        fullscreenDialog: true,
        builder: (context) => _CountryPage(draft: draft),
      ),
    );
    if (choice == null) return;
    // Null when the list didn't have it and a currency was picked instead.
    draft.country = choice.country;
    draft.currency = choice.currency;
    onChanged();
  }

  Future<void> _pickCurrency(BuildContext context) async {
    final picked = await CurrencyPickerSheet.pick(
      context,
      initialCode: draft.currency?.code ?? '',
    );
    if (picked == null) return;
    draft.currency = picked;
    onChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final country = draft.country;
    final currency = draft.currency;
    final saved = ref.watch(settingsProvider).valueOrNull?.languageCode;
    final language = L10n.resolve(saved);

    return WelcomePage(
      title: tr('Make it feel like home'),
      subtitle: tr('Your country, your currency and your language.'),
      children: [
        PressScale(
          child: Material(
            color: welcomeCardColor(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(color: cs.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('welcome-country'),
              onTap: () => _pickCountry(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                child: Column(
                  children: [
                    _Flip(
                      value: country?.code ?? currency?.code,
                      child: SizedBox(
                        height: 84,
                        child: Center(
                          child: country != null
                              ? Text(
                                  country.flag,
                                  textScaler: TextScaler.noScaling,
                                  style: const TextStyle(
                                    fontSize: 68,
                                    height: 1.1,
                                  ),
                                )
                              : AppIcon(
                                  Icons.public_rounded,
                                  size: 68,
                                  color: cs.secondary,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            country?.name ?? tr('Pick your country'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        AppIcon(
                          Icons.expand_more_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                    if (country != null && country == draft.detected) ...[
                      const SizedBox(height: 4),
                      Tr(
                        "Suggested from your device's region. Tap to change.",
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        PressScale(
          child: Material(
            color: welcomeCardColor(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: cs.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('welcome-currency'),
              onTap: () => _pickCurrency(context),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tr(
                            'Currency',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            currency == null
                                ? tr('Pick a currency')
                                : '${currency.name} · ${currency.code}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (currency != null)
                      _Flip(
                        value: currency.code,
                        child: Text(
                          MoneyFormat.symbolIn(
                            const Money(123456700),
                            currency,
                          ),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: cs.secondary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Tr(
          'Language',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final l in L10n.languages)
              if (_canShow(l))
                _LanguageChip(
                  key: Key('welcome-language-${l.code}'),
                  label: l.nativeName,
                  selected: l.code == language,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref.read(dbProvider).setLanguageCode(l.code);
                  },
                ),
          ],
        ),
      ],
    );
  }
}

/// Turns its child over like a coin whenever [value] changes.
class _Flip extends StatelessWidget {
  const _Flip({required this.value, required this.child});

  final Object? value;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (welcomeMotionOff(context)) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 560),
      // One face is edge-on before the other starts to show.
      switchInCurve: const Interval(0.5, 1, curve: Curves.easeOutBack),
      switchOutCurve: const Interval(0.5, 1, curve: Curves.easeIn),
      transitionBuilder: (child, a) => AnimatedBuilder(
        animation: a,
        child: child,
        builder: (context, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.002)
            ..rotateY((1 - a.value) * 1.5708),
          child: Opacity(opacity: a.value.clamp(0.0, 1.0), child: child),
        ),
      ),
      child: KeyedSubtree(key: ValueKey(value), child: child),
    );
  }
}

class _LanguageChip extends StatelessWidget {
  const _LanguageChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: PressScale(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: selected ? cs.primary : welcomeCardColor(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: selected ? cs.primary : cs.outline),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                child: Text(
                  label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: selected ? cs.onPrimary : cs.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The searchable A–Z list, on a page of its own.
class _CountryPage extends StatelessWidget {
  const _CountryPage({required this.draft});

  final WelcomeDraft draft;

  @override
  Widget build(BuildContext context) {
    final country = draft.country;
    final currency = draft.currency;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Stack(
              children: [
                CountryStep(
                  selection: country != null
                      ? CurrencyChoice.ofCountry(country)
                      : currency != null
                      ? CurrencyChoice.ofCurrency(currency)
                      : null,
                  detected: draft.detected,
                  onSelect: (choice) => Navigator.of(context).pop(choice),
                ),
                PositionedDirectional(
                  top: 4,
                  end: 12,
                  child: IconButton(
                    tooltip: tr('Close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const AppIcon(Icons.close_rounded),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
