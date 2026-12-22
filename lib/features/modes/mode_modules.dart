import 'package:flutter/material.dart';

import '../../data/database.dart';
import '../../core/l10n/l10n.dart';

/// The More modules a mode can show while it's the focus (see
/// `Modes.modules`). Keys are stored, so never rename one.
class ModeModule {
  const ModeModule(this.key, String label, this.icon) : _label = label;

  final String key;
  final String _label;
  String get label => tr(_label);
  final IconData icon;

  static const all = <ModeModule>[
    ModeModule('accounts', 'Accounts', Icons.account_balance_wallet_outlined),
    ModeModule('transactions', 'Transactions', Icons.receipt_long_outlined),
    ModeModule('persons', 'Persons', Icons.people_alt_outlined),
    ModeModule('budgets', 'Budgets', Icons.donut_large_rounded),
    ModeModule('auto', 'Auto', Icons.autorenew_rounded),
    ModeModule('payees', 'Payees', Icons.storefront_outlined),
    ModeModule('goals', 'Goals & Loans', Icons.savings_outlined),
    ModeModule('investments', 'Investments', Icons.show_chart_rounded),
    ModeModule('shopping', 'Shopping List', Icons.checklist_outlined),
    ModeModule(
      'calendar',
      'Calendar & Reminders',
      Icons.calendar_month_outlined,
    ),
    ModeModule('stats', 'Stats', Icons.insights_outlined),
    ModeModule('reports', 'Account Reports', Icons.account_balance_outlined),
    ModeModule('calculators', 'Calculations', Icons.calculate_outlined),
    ModeModule('data', 'Download & Backup', Icons.backup_outlined),
    ModeModule('setup', 'Categories & Tags', Icons.category_outlined),
  ];

  static final keys = {for (final m in all) m.key};
}

/// The modules [mode] shows while focused. Empty storage means all of them;
/// a key from a newer build is ignored.
Set<String> modeModuleKeys(ModeRow mode) {
  final raw = mode.modules.trim();
  if (raw.isEmpty) return {...ModeModule.keys};
  return {
    for (final k in raw.split(','))
      if (ModeModule.keys.contains(k.trim())) k.trim(),
  };
}

/// [keys] as stored — empty when it's every module.
String encodeModeModules(Set<String> keys) {
  if (keys.containsAll(ModeModule.keys)) return '';
  return [
    for (final m in ModeModule.all)
      if (keys.contains(m.key)) m.key,
  ].join(',');
}

/// A starting point for a new trip or event: its name, look, the modules it
/// shows and the categories it starts with (GitHub #251). The categories
/// are the mode's own — offered in the editor, where any can be dropped.
class ModePreset {
  const ModePreset({
    required this.key,
    required String title,
    required String subtitle,
    required this.name,
    required this.iconKey,
    required this.colorValue,
    required this.modules,
    this.navSlots,
    this.categories = const [],
  }) : _title = title,
       _subtitle = subtitle;

  final String key;
  final String _title;
  String get title => tr(_title);
  final String _subtitle;
  String get subtitle => tr(_subtitle);
  final String name;
  final String iconKey;
  final int colorValue;
  final Set<String> modules;
  final String? navSlots;

  /// (English name, icon key) — the name is translated when it's offered.
  final List<(String, String)> categories;

  static const trip = ModePreset(
    key: 'trip',
    title: 'Trip',
    subtitle: 'Travel spends, split with friends, abroad or at home',
    name: 'Trip',
    iconKey: 'luggage',
    colorValue: 0xFF0EA5E9,
    modules: {'accounts', 'transactions', 'persons', 'shopping', 'calculators'},
    navSlots: 'transactions,persons',
    categories: [
      ('Stay', 'hotel'),
      ('Getting there', 'flight_takeoff'),
      ('Local travel', 'taxi'),
      ('Food & drinks', 'food'),
      ('Sightseeing', 'attractions'),
      ('Souvenirs', 'gift'),
    ],
  );

  static const businessTrip = ModePreset(
    key: 'business',
    title: 'Business trip',
    subtitle: 'Work travel, with every bill kept for the claim',
    name: 'Business trip',
    iconKey: 'briefcase',
    colorValue: 0xFF475569,
    modules: {'accounts', 'transactions', 'calendar', 'calculators', 'data'},
    categories: [
      ('Flights & trains', 'flight_takeoff'),
      ('Hotel', 'hotel'),
      ('Meals', 'lunch'),
      ('Local travel', 'taxi'),
      ('Client meetings', 'meeting'),
    ],
  );

  static const wedding = ModePreset(
    key: 'wedding',
    title: 'Wedding',
    subtitle: 'Venue, catering, outfits, gifts — with the family',
    name: 'Wedding',
    iconKey: 'heart',
    colorValue: 0xFFE11D48,
    modules: {
      'accounts',
      'transactions',
      'persons',
      'budgets',
      'shopping',
      'calendar',
      'calculators',
    },
    navSlots: 'transactions,persons',
    categories: [
      ('Venue', 'stadium'),
      ('Catering', 'food'),
      ('Decor & flowers', 'florist'),
      ('Outfits', 'clothing'),
      ('Jewellery', 'jewelry'),
      ('Photos & video', 'camera'),
      ('Music', 'music'),
      ('Gifts', 'gift'),
    ],
  );

  static const party = ModePreset(
    key: 'party',
    title: 'Party',
    subtitle: 'A birthday or a get-together, split with whoever chips in',
    name: 'Party',
    iconKey: 'celebration',
    colorValue: 0xFFF59E0B,
    modules: {'transactions', 'persons', 'shopping', 'calculators'},
    navSlots: 'transactions,persons',
    categories: [
      ('Food', 'food'),
      ('Drinks', 'bar'),
      ('Cake', 'cake'),
      ('Decorations', 'sparkle'),
      ('Venue', 'house'),
    ],
  );

  static const festival = ModePreset(
    key: 'festival',
    title: 'Festival',
    subtitle: 'Diwali, Eid, Christmas — sweets, gifts, new clothes',
    name: 'Festival',
    iconKey: 'festival',
    colorValue: 0xFFEA580C,
    modules: {'accounts', 'transactions', 'persons', 'budgets', 'shopping'},
    categories: [
      ('Sweets & food', 'cake'),
      ('Gifts', 'gift'),
      ('Clothes', 'clothing'),
      ('Decorations', 'lightbulb'),
      ('Prayers & offerings', 'temple'),
    ],
  );

  static const move = ModePreset(
    key: 'move',
    title: 'Moving home',
    subtitle: 'Packers, deposit, furniture and fixing the new place',
    name: 'Moving home',
    iconKey: 'house',
    colorValue: 0xFF16A34A,
    modules: {'accounts', 'transactions', 'shopping', 'calendar', 'calculators'},
    categories: [
      ('Packers & movers', 'shipping'),
      ('Deposit & brokerage', 'key'),
      ('Furniture', 'furniture'),
      ('Repairs', 'handyman'),
      ('Cleaning', 'cleaning'),
    ],
  );

  static const blank = ModePreset(
    key: 'blank',
    title: 'Blank',
    subtitle: 'Anything else — set it up your way',
    name: '',
    iconKey: 'festival',
    colorValue: 0xFFA855F7,
    modules: {},
  );

  static const all = [trip, businessTrip, wedding, party, festival, move, blank];

  static ModePreset byKey(String? key) =>
      all.where((p) => p.key == key).firstOrNull ?? blank;
}
