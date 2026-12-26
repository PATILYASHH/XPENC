import 'package:flutter/material.dart';

import '../../core/platform/distribution.dart';
import '../../core/platform/platform_features.dart';
import '../../core/l10n/l10n.dart';

/// One line item on the What's New screen — what shipped, where to find it,
/// and what it actually does. Updated by hand alongside CHANGELOG.md each
/// release; there's no automated link between the two (see CHANGELOG.md for
/// the full, dated history — this is just the current version's highlights,
/// written for someone opening the app, not reading a changelog).
class WhatsNewEntry {
  const WhatsNewEntry({
    required this.icon,
    required String title,
    required String location,
    required String description,
    this.aboutConectr = false,
    this.androidOnly = false,
    this.smsBuildOnly = false,
  }) : _title = title,
       _location = location,
       _description = description;

  final IconData icon;
  final String _title;
  String get title => tr(_title);

  /// Where to find it, e.g. "Persons → tap a person".
  final String _location;
  String get location => tr(_location);
  final String _description;
  String get description => tr(_description);

  /// News of a feature that works with the CONECTR app — left out of
  /// builds that mustn't promote it ([Distribution.promotesConectr]).
  final bool aboutConectr;

  /// News of what only the Android app has (app-icon shortcuts, Settings →
  /// Advanced Features) — left out on iPhone and XPENC web.
  final bool androidOnly;

  /// News of bank-SMS reading — left out of every build that can't read SMS:
  /// stable releases, Play and F-Droid, which never ask for it.
  final bool smsBuildOnly;
}

/// Built with `--dart-define=XPENC_SMS=on`: the beta's opt-in SMS APK, the
/// only shipped build that requests READ_SMS (android/app/build.gradle.kts).
const _smsBuild = String.fromEnvironment('XPENC_SMS') == 'on';

/// This version's entries, as this build may show them.
List<WhatsNewEntry> get whatsNewEntries => whatsNewFor(_whatsNewEntries);

/// The ones of [entries] this build, on this device, may show.
@visibleForTesting
List<WhatsNewEntry> whatsNewFor(List<WhatsNewEntry> entries) => [
  for (final e in entries)
    if ((!e.aboutConectr || Distribution.promotesConectr) &&
        (!e.androidOnly || PlatformFeatures.isAndroid) &&
        (!e.smsBuildOnly || _smsBuild))
      e,
];

/// Only what's new since the last stable release (1.6.7). When a version
/// after this one starts, clear the list and begin again — older news stays
/// in CHANGELOG.md.
const _whatsNewEntries = <WhatsNewEntry>[
  WhatsNewEntry(
    icon: Icons.waving_hand_outlined,
    title: 'A new welcome',
    location: 'The first time XPENC opens',
    description:
        'Seven animated pages set up how you track money, the theme, your '
        'country, currency and language, accounts and budgets. Coming '
        'back? It takes you straight to Backup & Restore.',
  ),
  WhatsNewEntry(
    icon: Icons.show_chart_rounded,
    title: 'Investments',
    location: 'More → Plan & Automate → Investments',
    description:
        'Track shares, crypto, mutual funds or gold in groups you name. '
        'Enter what you paid and the price today to see profit or loss, '
        'with charts, buying more and selling.',
  ),
  WhatsNewEntry(
    icon: Icons.luggage_outlined,
    title: 'Trips & events',
    location: 'More → Trips & events',
    description:
        'Modes has a new name and look. See what a trip cost each '
        'person, day by day, and settle up in the fewest payments. '
        'Export it as a CSV.',
  ),
  WhatsNewEntry(
    icon: Icons.check_circle_outline_rounded,
    title: 'Complete a trip',
    location: 'More → Trips & events → a trip → Complete',
    description:
        'A finished trip moves to the Completed tab. Its page shows each '
        'account before and after the trip, and you can share it all as a '
        'PDF.',
  ),
  WhatsNewEntry(
    icon: Icons.savings_outlined,
    title: 'Save up for a trip',
    location: 'More → Trips & events → a planned trip → Start saving',
    description:
        'Set how much you need and by when. XPENC works out the monthly '
        'amount and can move it into a goal for you until the trip starts.',
  ),
  WhatsNewEntry(
    icon: Icons.restore_from_trash_outlined,
    title: 'Recently deleted',
    location: 'More → Recently deleted',
    description:
        'Deleted something by mistake? Undo it right away, or put it '
        'back within 30 days.',
  ),
  WhatsNewEntry(
    icon: Icons.document_scanner_outlined,
    title: 'Bills and screenshots read better',
    androidOnly: true,
    location: 'Share a photo or screenshot to XPENC',
    description:
        'XPENC finds the shop and the total on a bill, and reads '
        'screenshots from many more payment apps, all on your phone.',
  ),
  WhatsNewEntry(
    icon: Icons.pin_outlined,
    title: 'Duress PIN',
    location: 'Settings → Security & Privacy → Duress PIN',
    description:
        'A second PIN for when someone makes you unlock XPENC. It can '
        'open a decoy with made-up spending, or erase everything.',
  ),
  WhatsNewEntry(
    icon: Icons.key_rounded,
    title: 'Unlock with a key file',
    location: 'Settings → Security & Privacy → Key file',
    description:
        'Choose a file to open XPENC. It works next to your PIN or '
        'another way to unlock.',
  ),
  WhatsNewEntry(
    icon: Icons.account_balance_rounded,
    title: 'Real logos for your bank and apps',
    location: 'Settings → Appearance → Logos',
    description:
        'Get a logo pack for your country from xpenc.in/icons and import '
        'it. Then use its logos on accounts, categories and transactions.',
  ),
  WhatsNewEntry(
    icon: Icons.palette_outlined,
    title: 'Themes for the season',
    location: 'Settings → Appearance → Theme',
    description:
        'Get a theme from xpenc.in/themes and import it. Keep it as long '
        'as you like, and remove it any time.',
  ),
  WhatsNewEntry(
    icon: Icons.savings_outlined,
    title: 'Goals that earn interest',
    location: 'More → Goals & Loans → a goal',
    description:
        'For a fixed deposit or savings scheme: set the interest rate, a '
        'lock-in date and an early withdrawal penalty, and see what it '
        'matures to. Record interest adds what the bank paid.',
  ),
  WhatsNewEntry(
    icon: Icons.call_split_rounded,
    title: 'Split with someone',
    location: 'Add → Money out → More options',
    description:
        'Paid for two? Pick the person and enter their share. Your part '
        'is saved as the expense, and theirs as money they owe you.',
  ),
  WhatsNewEntry(
    icon: Icons.add_circle_outline_rounded,
    title: 'One tap on ➕ opens Add',
    location: 'Tap ➕, or double-tap it',
    description:
        'One tap opens Add, or your templates if you have some. A '
        'double-tap opens Type it, so you can write the whole entry in one line.',
  ),
  WhatsNewEntry(
    icon: Icons.unfold_less_rounded,
    title: 'A shorter Add',
    location: 'Add → More options',
    description:
        'Amount, account and category come first. Payee, note and splits '
        'wait under More options, and Add remembers if you leave it open.',
  ),
  WhatsNewEntry(
    icon: Icons.keyboard_outlined,
    title: 'Type it finishes your words',
    location: 'Double-tap ➕',
    description:
        'It suggests categories and past entries as you type. Tap an '
        'account card to pay with it, or tap more than one to split the '
        'payment.',
  ),
  WhatsNewEntry(
    icon: Icons.history_rounded,
    title: 'Less typing on Add',
    location: 'Add → Note, and Add → the date',
    description:
        'Notes you have written before appear under the Note field, ready '
        'to tap. The date sheet offers the last date you used, handy for '
        'adding several entries for one past day.',
  ),
  WhatsNewEntry(
    icon: Icons.account_balance_wallet_outlined,
    title: 'Your default account',
    location: 'An account → Edit account → Use for new transactions',
    description:
        'New entries start on the account you choose instead of the last '
        'one you used.',
  ),
  WhatsNewEntry(
    icon: Icons.merge_rounded,
    title: 'Merge two categories',
    location: 'Categories → a category → ⋮ → Merge into…',
    description:
        'Everything filed under one category moves into the other, and '
        'the empty one is removed. A backup is taken first.',
  ),
  WhatsNewEntry(
    icon: Icons.event_repeat_rounded,
    title: 'Auto rules: every 3 months, or in dollars',
    location: 'Auto → New rule',
    description:
        'Repeat every 3 months, every 28 days or every 2 years. A rule '
        'can also be priced in a foreign currency and filled in at your '
        'saved rate.',
  ),
  WhatsNewEntry(
    icon: Icons.copy_rounded,
    title: 'Duplicate on the original date',
    location: 'Transactions → hold a transaction',
    description:
        'Copy an older transaction onto today, or onto the day it first '
        'happened.',
  ),
  WhatsNewEntry(
    icon: Icons.celebration_rounded,
    title: 'A New Year theme',
    location: 'xpenc.in/themes → New Year 2027',
    description:
        'Midnight blue and gold, confetti and a night owl. Hold ➕ and it '
        'bursts open like a firework; hidden amounts turn into firecrackers.',
  ),
  WhatsNewEntry(
    icon: Icons.ac_unit_rounded,
    title: 'A Christmas theme',
    location: 'xpenc.in/themes → Christmas 2026',
    description:
        'Slabs of ice on a frozen lake, snow that gathers on the cards, '
        'lights and bells, and Santa passing over.',
  ),
  WhatsNewEntry(
    icon: Icons.palette_outlined,
    title: '16 colours, and your own',
    location: 'Wherever you pick a colour',
    description:
        'Categories, tags, accounts, goals, loans and shopping lists '
        'share 16 colours. Tap ＋ at the end of the row to mix your own.',
  ),
  WhatsNewEntry(
    icon: Icons.pie_chart_outline_rounded,
    title: 'One budget, several categories',
    location: 'Budgets → New budget',
    description:
        'Pick any categories and give them one limit. It can renew '
        'every month or run once between two dates.',
  ),
  WhatsNewEntry(
    icon: Icons.savings_rounded,
    title: 'Safe to spend',
    location: 'Dashboard → Customize dashboard',
    description:
        'A new card shows what you can spend each day after the bills '
        'still due. Add it to your Dashboard.',
  ),
  WhatsNewEntry(
    icon: Icons.calculate_outlined,
    title: 'A calculator in the amount pad',
    location: 'Add → the amount',
    description: 'Add, subtract, multiply or divide as you enter an amount.',
  ),
  WhatsNewEntry(
    icon: Icons.widgets_outlined,
    title: 'New widgets',
    androidOnly: true,
    location: 'Home screen → Widgets → XPENC',
    description:
        'Two budget ring widgets, Goals and Loans. The Quick add '
        'notification now shows what you have spent, too.',
  ),
  WhatsNewEntry(
    icon: Icons.photo_library_outlined,
    title: 'Receipt photos in backups',
    location: 'More → Backup & Restore → Include receipt photos',
    description:
        'Turn it on and your receipts travel with the backup and come '
        'back when you restore it.',
  ),
  WhatsNewEntry(
    icon: Icons.all_inclusive_rounded,
    title: 'All time on the Dashboard',
    location: 'Dashboard → the month button',
    description: 'See totals and spending from your first entry to today.',
  ),
  WhatsNewEntry(
    icon: Icons.insights_rounded,
    title: 'More in Stats and Calendar',
    location: 'Stats, and Calendar → Heatmap',
    description:
        'Filter Stats by account or tag, follow your money in the money '
        'flow chart, and shade the Calendar by how much you spent.',
  ),
  WhatsNewEntry(
    icon: Icons.blur_on_rounded,
    title: 'Two kinds of Glass',
    location: 'Settings → Appearance → Theme → Glass',
    description:
        'Choose Liquid Glass or Glassmorphism, and slide from clear to '
        'frosted.',
  ),
  WhatsNewEntry(
    icon: Icons.auto_awesome_outlined,
    title: 'Share with AI, if you want to',
    androidOnly: true,
    aboutConectr: true,
    location: 'Settings → CONECTR',
    description:
        'Let AI apps connected to CONECTR read your accounts and '
        'suggest entries. It is off until you turn it on, and nothing '
        'is added until you accept it.',
  ),
  WhatsNewEntry(
    icon: Icons.swipe_rounded,
    title: 'Choose what a swipe does',
    androidOnly: true,
    location: 'Settings → Advanced Features → Swipe actions',
    description:
        'Swipe a transaction left or right to delete, edit, duplicate, '
        'share or save it as a template.',
  ),
  WhatsNewEntry(
    icon: Icons.web_asset_rounded,
    title: 'Your own top bar',
    androidOnly: true,
    location: 'Settings → Advanced Features → Customize top bar',
    description:
        'Choose up to three buttons for every tab, such as Lock now, Hide '
        'amounts or Search, and drag them into order.',
  ),
  WhatsNewEntry(
    icon: Icons.touch_app_outlined,
    title: 'Add from the app icon',
    androidOnly: true,
    location: 'Home screen → hold the XPENC icon',
    description: 'Money out and Money in take you straight to Add.',
  ),
  WhatsNewEntry(
    icon: Icons.donut_large_rounded,
    title: 'Open a category from the chart',
    location: 'Dashboard → Spending',
    description:
        'Tap a slice to see its name, then tap it again to open that '
        'category for the month.',
  ),
  WhatsNewEntry(
    icon: Icons.tune_rounded,
    title: 'Basic, Moderate, Expert',
    location: 'Settings → Level & Budgeting',
    description:
        'Medium is now called Moderate, and Pro is now Expert. Your data '
        'stays the same.',
  ),
  WhatsNewEntry(
    icon: Icons.build_outlined,
    title: 'Small fixes',
    location: 'Accounts and Transactions',
    description:
        'Hiding amounts now hides the monthly totals too. Archived '
        'accounts keep their name on past transactions. You can add a '
        'bank name and last 4 digits to an account later.',
  ),
];
