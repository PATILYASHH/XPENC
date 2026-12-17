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

  /// News of what only the Android app has (sharing into XPENC, bank-SMS
  /// tracking) — left out on iPhone and XPENC web.
  final bool androidOnly;

  /// News of bank-SMS reading — left out of every build that can't read SMS:
  /// stable releases, Play and F-Droid, which never ask for it.
  final bool smsBuildOnly;
}

/// Built with `--dart-define=XPENC_SMS=on`: the beta's opt-in SMS APK, the
/// only shipped build that requests READ_SMS (android/app/build.gradle.kts).
const _smsBuild = String.fromEnvironment('XPENC_SMS') == 'on';

/// This version's entries, as this build may show them.
List<WhatsNewEntry> get whatsNewEntries => [
  for (final e in _whatsNewEntries)
    if ((!e.aboutConectr || Distribution.promotesConectr) &&
        (!e.androidOnly || PlatformFeatures.isAndroid) &&
        (!e.smsBuildOnly || _smsBuild))
      e,
];

const _whatsNewEntries = <WhatsNewEntry>[
  WhatsNewEntry(
    icon: Icons.palette_outlined,
    title: 'Themes for the season',
    location: 'Settings → Appearance → Theme',
    description:
        'Get a theme from xpenc.in/themes and import it. Keep it as long '
        'as you like, and remove it any time.',
  ),
  WhatsNewEntry(
    icon: Icons.account_balance_wallet_outlined,
    title: 'Where your money is',
    location: 'Dashboard → tap Total money',
    description:
        'Every account by kind, each with its share, what you own against '
        "what you owe, goal and loan progress, and what's between you and "
        'people. Tap any account to open it.',
  ),
  WhatsNewEntry(
    icon: Icons.lock_outline_rounded,
    title: 'Encrypted backups',
    location: 'Backup & Restore → Encrypt backups',
    description:
        'Lock every backup with a password, or with the 10-word recovery '
        'phrase you already use for the lock screen, so anyone else with '
        'the file sees only scrambled data. This phone opens them without '
        "asking; anywhere else asks for it. Keep it safe: it can't be "
        'reset.',
  ),
  WhatsNewEntry(
    icon: Icons.sms_outlined,
    title: 'Auto money tracking (BETA)',
    androidOnly: true,
    smsBuildOnly: true,
    location: 'Settings → Advanced Features',
    description:
        'XPENC can read bank SMS again — only from the bank senders you '
        'pick, only on this phone. Each payment waits in Review Inbox for '
        'you to approve. Sender IDs and formats come from the bank '
        'templates people shared on GitHub.',
  ),
  WhatsNewEntry(
    icon: Icons.ios_share_rounded,
    title: 'Sharing in, made smarter',
    androidOnly: true,
    location: 'Share a bank message or screenshot → XPENC',
    description:
        'Categorise now starts on the category you used for that payee '
        'before. You still check and tap Add.',
  ),
  WhatsNewEntry(
    icon: Icons.auto_awesome_outlined,
    title: 'Smart tags',
    location: 'More → Tags → +',
    description:
        'Put {month}, {year} or a quarter in a tag and it fills in from each '
        "transaction's date, so templates and Auto rules keep tagging the "
        'right month without any editing.',
  ),
  WhatsNewEntry(
    icon: Icons.inventory_2_outlined,
    title: 'Bring back an archived goal or loan',
    location: 'More → Goals & Loans → archive button',
    description:
        'Archived goals and loans now have their own list, with Restore, '
        'right from Goals & Loans.',
  ),
  WhatsNewEntry(
    icon: Icons.undo_rounded,
    title: 'Refunds give back to a budget',
    location: 'Add → Money in → Refund',
    description:
        'Money back from a purchase goes to its spending category, so the budget shows what you really kept.',
  ),
  WhatsNewEntry(
    icon: Icons.account_balance_wallet_outlined,
    title: 'Total money, and Available balance',
    location: 'Dashboard → Total money',
    description:
        'Total money counts every account. Accounts you switch off leave only Available balance.',
  ),
  WhatsNewEntry(
    icon: Icons.folder_outlined,
    title: 'Pick your backup folder',
    location: 'Backup & Restore → Backup folder',
    description: 'Any folder inside Download, like Download/backup/xpenc.',
  ),
  WhatsNewEntry(
    icon: Icons.translate_rounded,
    title: 'XPENC in your language',
    location: 'Settings → Language',
    description:
        'English, Hindi, German, Japanese and Russian are built in, and it '
        'follows your phone. Import a language pack for more.',
  ),
  WhatsNewEntry(
    icon: Icons.event_repeat_rounded,
    title: 'Yearly Auto rules',
    location: 'Auto → New rule → Yearly',
    description:
        'For an annual subscription or insurance — it repeats on the day '
        'and month it starts.',
  ),
  WhatsNewEntry(
    icon: Icons.currency_exchange_rounded,
    title: 'Foreign amounts use your rate',
    location: 'Add → Foreign currency',
    description:
        'With a rate saved in Settings → Currencies, typing what it cost '
        'there fills in the amount here.',
  ),
  WhatsNewEntry(
    icon: Icons.savings_outlined,
    title: 'Goals as pockets',
    location: 'A goal → Add funds / Withdraw',
    description:
        'Move money between goals, or pay a loan from one. Hide Transfer '
        'in / out on any account from Edit account.',
  ),
  WhatsNewEntry(
    icon: Icons.autorenew_rounded,
    title: 'Card bills that pay themselves',
    location: 'A credit card → Pay it automatically',
    description:
        'On each due date, what’s left of the statement moves from the '
        'account you pick — nothing if it’s already paid.',
  ),
  WhatsNewEntry(
    icon: Icons.credit_card_outlined,
    title: "Your card's statement, as it closed",
    location: 'A credit card → Track statement & due date',
    description:
        'See what the statement said, what you’ve paid since and what’s '
        'left by the due date. New purchases build the next statement.',
  ),
  WhatsNewEntry(
    icon: Icons.event_repeat_outlined,
    title: 'Your month starts on payday',
    location: 'Settings → Level & Budgeting → Budget cycle start day',
    description:
        'Any day up to the 31st, or the last working day of the month — '
        'Dashboard, Budgets and Stats run payday to payday.',
  ),
  WhatsNewEntry(
    icon: Icons.dashboard_customize_outlined,
    title: 'Share category templates',
    location: 'Categories → Category templates',
    description:
        'Send your category structure as a file, import one someone shared, '
        'or start from the ready-made 50/30/20 — Needs and Wants. More '
        'templates, from the community too, are on xpenc.in/templates.',
  ),
  WhatsNewEntry(
    icon: Icons.notifications_active_outlined,
    title: 'Budget alerts at several levels',
    location: 'Budgets → a budget → Alert me at',
    description:
        'Pick 50%, 80%, 100% — any levels you like. Each one alerts once a '
        'period, so you feel the spending climb.',
  ),
  WhatsNewEntry(
    icon: Icons.account_balance_wallet_outlined,
    title: 'What you own, what you owe',
    location: 'More → Accounts',
    description:
        'Total money now shows its two halves: everything in credit, and '
        'every card bill and loan you still owe.',
  ),
  WhatsNewEntry(
    icon: Icons.swap_vert_rounded,
    title: 'Arrange your accounts',
    location: 'Dashboard → hold an account',
    description:
        'Drag your accounts into the order you want. The Dashboard and '
        'Accounts both follow it, and new accounts join the end.',
  ),
  WhatsNewEntry(
    icon: Icons.skip_next_rounded,
    title: 'Skip one payment',
    location: 'More → Auto → hold a rule → Skip next',
    description:
        'Away for a month, or paid it another way? Skip the next date '
        'only — nothing posts, and the rule carries on from the one after.',
  ),
  WhatsNewEntry(
    icon: Icons.ios_share_rounded,
    title: 'Share straight to WhatsApp',
    location: 'Persons → hold a person → Share',
    description:
        'Slide between Image and PDF, pick the period, then send it straight '
        'into their WhatsApp or Messages chat. When they owe you, a QR of '
        'your UPI ID with the amount lets them scan and pay.',
  ),
  WhatsNewEntry(
    icon: Icons.trending_up_rounded,
    title: "Where you're heading",
    location: 'Stats → Cash flow',
    description:
        'Your money on hand 3, 6 or 12 months from now: auto rules on the '
        'dates they post, plus your usual spending from the last 3 months. '
        'See the lowest point too — and the day you’d run short, if you '
        'would.',
  ),
  WhatsNewEntry(
    icon: Icons.blur_on_rounded,
    title: 'A more finished Glass',
    location: 'Settings → General → Theme → Glass',
    description:
        'Buttons and tabs answer your touch instantly, sheets stretch and '
        'spring back, the month picker frosts over, and lists fade softly '
        'under the top bar. On a tablet the tab bar sits centred.',
  ),
  WhatsNewEntry(
    icon: Icons.calendar_month_rounded,
    title: 'Add money from the Calendar',
    location: 'Calendar → pick a day → ➕',
    description:
        'Money in, money out or a reminder, already dated to the day you '
        'picked. Wandered off to another day? Today takes you straight '
        'back.',
  ),
  WhatsNewEntry(
    icon: Icons.group_outlined,
    title: 'Connector friends in Persons',
    location: 'Persons → Add person → From Connector friends',
    description:
        'Add a person straight from your Connector friends, or hold someone '
        'already here to link them. They show as @username. On a phone it '
        'reads the list the Connector app shares — XPENC still never goes '
        'online.',
    aboutConectr: true,
  ),
  WhatsNewEntry(
    icon: Icons.sync_alt_rounded,
    title: 'Backups from Connector come in by themselves',
    location: 'Just open XPENC',
    description:
        'Connector pulled a newer backup from your other phone? XPENC takes '
        'it in as it opens — on its own when nothing here would be lost, '
        'after asking when this phone has changes of its own. A copy is '
        'saved first. XPENC still never touches the internet.',
    aboutConectr: true,
  ),
  WhatsNewEntry(
    icon: Icons.lock_outline_rounded,
    title: 'Your lock stays yours',
    location: 'Settings → Backup & Restore',
    description:
        'Backups no longer hold your PIN, recovery phrase or authenticator '
        'secret, and importing another phone’s backup keeps this phone’s '
        'own PIN length — so your PIN always still types.',
  ),
  WhatsNewEntry(
    icon: Icons.laptop_outlined,
    title: 'XPENC on a computer',
    location: 'xpenc.in/web',
    description:
        'A preview of XPENC in your browser — offline, your data stays in '
        'that browser. Bring a phone backup over with Import from file, or '
        'turn on Connector there (Settings → Connector) to keep it in sync '
        'with your phones.',
  ),
  WhatsNewEntry(
    icon: Icons.beach_access_outlined,
    title: 'A mode is now its own little app',
    location: 'More → Modes → the switch on a mode',
    description:
        'Switch a trip ON and the app is the trip: the home shows what’s left '
        'to spend and how much a day, Persons shows only the people with you '
        '(starting from zero), each account shows what you gave the trip, and '
        'limits ask before you go over. Split bills with your people, plan '
        'costs up front, fill a trip wallet — and share the summary at the '
        'end.',
  ),
  WhatsNewEntry(
    icon: Icons.luggage_outlined,
    title: 'Modes: a trip, in focus',
    location: 'More → Modes → New mode',
    description:
        'Set up a trip — dates, budget, the accounts and categories it uses, '
        'tags for every spend — and switch it ON. Everything you add joins '
        'it, and the app shows only what the trip needs. Afterwards it’s one '
        'line in Transactions that opens into the whole story.',
  ),
  WhatsNewEntry(
    icon: Icons.category_outlined,
    title: 'A page for every category',
    location: 'Categories → tap a category',
    description:
        'How much went to it this month, this year or all time — split by '
        'subcategory for a parent — with every transaction behind the figure.',
  ),
  WhatsNewEntry(
    icon: Icons.savings_outlined,
    title: 'Pay straight from a savings goal',
    location: 'More → Goals & Loans → a goal → Show in Money in / out',
    description:
        'Turn it on and the goal works like a pocket of your bank account: '
        'pick it for money in or money out, and its balance moves with them. '
        'Off by default — a goal stays transfer-only until you say so.',
  ),
  WhatsNewEntry(
    icon: Icons.swap_vert_rounded,
    title: 'Transfer in / out from an account',
    location: 'An account’s page → Transfer in / Transfer out',
    description:
        'One tap starts a transfer with that account already filled in. Keep '
        'cash at home as its own account and withdraw from it into your '
        'wallet like an ATM — Add account → Cash suggests Cash at home '
        '(V-ATM).',
  ),
  WhatsNewEntry(
    icon: Icons.receipt_long_outlined,
    title: 'Running balance',
    location: 'An account’s page → Running balance',
    description:
        'Every entry shows the balance right after it, like a bank passbook '
        '— the same figure your statement PDF prints. Off by default.',
  ),
  WhatsNewEntry(
    icon: Icons.swap_horiz_rounded,
    title: 'Auto transfers',
    location: 'Auto → New rule → Transfer',
    description:
        'Move money on a schedule between your own accounts — bank to cash, '
        'a card bill, into a goal or towards a loan. It replaces G&L; goal '
        'and loan rules work as before.',
  ),
  WhatsNewEntry(
    icon: Icons.sell_outlined,
    title: 'Tags on money lent and borrowed',
    location: 'Persons → a person → They owe you / You owe them → Tags',
    description:
        'Tag an entry like any transaction — each one shows its tags on the '
        'person’s page, and when the money moved through an account, its '
        'transaction carries them too, so it turns up when you filter by tag.',
  ),
  WhatsNewEntry(
    icon: Icons.currency_exchange_rounded,
    title: 'Make your own currency',
    location: 'Settings → General → Currency → Create a custom currency',
    description:
        'For a currency XPENC doesn’t list: a three-letter code, a symbol, a '
        'name and its decimal places. It works like any other — as your '
        'parent currency, an account’s own, or with an exchange rate.',
  ),
  WhatsNewEntry(
    icon: Icons.view_week_outlined,
    title: 'Start the week on Sunday or Monday',
    location: 'Settings → General → Calendar → Week starts on',
    description:
        'The Calendar tab and every date picker follow it. Monday is the '
        'default.',
  ),
  WhatsNewEntry(
    icon: Icons.contacts_outlined,
    title: 'Contacts stay closed when access is off',
    location: 'Settings → Permissions → Contacts',
    description:
        'Say no to contacts access, or turn it off, and every “from '
        'contacts” button goes away — XPENC never opens your address book '
        'without it. Turn it back on here and they return.',
  ),
  WhatsNewEntry(
    icon: Icons.swap_vert_rounded,
    title: 'Money in and Money out',
    location: 'Everywhere',
    description:
        'Income and Expense are now Money in and Money out — a refund or a '
        'meal voucher isn’t income, and not every payment is an expense. '
        'Your data and backups don’t change.',
  ),
  WhatsNewEntry(
    icon: Icons.palette_outlined,
    title: 'Pick your own colours',
    location: 'Settings → General → Colours',
    description:
        'Choose the colour for money in, money out, transfers and people — '
        'from the swatches or any hex colour. Transaction icons can follow '
        'their category, the money colour, or one colour for all.',
  ),
  WhatsNewEntry(
    icon: Icons.view_agenda_outlined,
    title: 'All your accounts in one card',
    location: 'Settings → General → Customize dashboard → Accounts widget',
    description:
        'Pick One card to see every account and its balance at a glance, '
        'with nothing to swipe. Slider keeps the row of cards.',
  ),
  WhatsNewEntry(
    icon: Icons.edit_outlined,
    title: 'Change an account’s icon and colour',
    location: 'Accounts → hold an account → Edit',
    description:
        'Rename it and pick a new colour and icon together — two accounts '
        'that looked alike no longer have to be deleted and re-created.',
  ),
  WhatsNewEntry(
    icon: Icons.inventory_2_outlined,
    title: 'Bring back an archived category',
    location: 'More → Categories → archive button',
    description:
        'Restore any archived category — a parent brings its subcategories '
        'back. One that was never used can be deleted for good.',
  ),
  WhatsNewEntry(
    icon: Icons.add_a_photo_outlined,
    title: 'A photo for anyone',
    location: 'Persons → hold a person → Edit',
    description:
        'Pick a profile photo from your gallery — no contact needed. It’s '
        'shrunk to avatar size and kept on your phone.',
  ),
  WhatsNewEntry(
    icon: Icons.add_reaction_outlined,
    title: 'Your own emoji as a category icon',
    location: 'More → Categories → a category → Icon',
    description:
        'Tap ➕ under Emoji and type any emoji with your keyboard — 🍕 for '
        'food, 🐶 for the dog. It shows wherever that category does, and '
        'the emoji you’ve used stay one tap away for the next one.',
  ),
  WhatsNewEntry(
    icon: Icons.phone_iphone_outlined,
    title: 'XPENC on iPhone',
    location: 'xpenc.in/ios',
    description:
        'The same app, now on iPhone through SideStore or AltStore. A '
        'backup made here restores there and the other way round, so '
        'switching phones doesn’t mean starting over.',
  ),
  WhatsNewEntry(
    icon: Icons.ios_share_rounded,
    title: 'Share as a PDF or an image',
    location: 'A transaction, person or group → Share',
    description:
        'Pick PDF for a clean, printable document — a receipt for a '
        'transaction, a statement with a running balance for a person, '
        'every expense and who owes whom for a group. Pick Image for a '
        'styled card, dark or light, ready for any chat.',
  ),
  WhatsNewEntry(
    icon: Icons.visibility_off_outlined,
    title: 'Hide a transaction from screenshots',
    location: 'Add or edit a transaction → Hide from screenshots',
    description:
        'Turn it on and the transaction shows as a frosted “Hidden · hold '
        'to view” row everywhere it’s listed, so a screenshot or screen '
        'recording only catches the frost. Hold the row to see it — '
        'screenshots and recordings are blocked while you do, and while '
        'its own page is open.',
  ),
  WhatsNewEntry(
    icon: Icons.dashboard_customize_outlined,
    title: 'Make the Dashboard yours',
    location: 'Settings → General → Customize dashboard',
    description:
        'Drag widgets into the order you want, take off the ones you '
        'don’t, and add new ones: Cash flow, Savings goals, Loans, '
        'Shortcuts, Groups and Shopping lists.',
  ),
  WhatsNewEntry(
    icon: Icons.history_rounded,
    title: 'Look back at any month',
    location: 'Dashboard → month pill',
    description:
        'Pick a past month and the Dashboard shows it as it closed: its '
        'opening and closing balance, account balances and who owed whom '
        'on its last day, and its own transactions.',
  ),
  WhatsNewEntry(
    icon: Icons.shortcut_rounded,
    title: 'Shortcuts to related pages',
    location: 'Accounts, Budgets, Transactions and more',
    description:
        'Every module now has a row of shortcuts to the pages that go '
        'with it — Currency from Accounts, Categories from Budgets, Tags '
        'and Payees from Transactions, and more. On the Dashboard, tap '
        'Total money to pick which accounts count toward it.',
  ),
  WhatsNewEntry(
    icon: Icons.open_in_full_rounded,
    title: 'Glass grows out of what you tap',
    location: 'Glass theme · top bar, Persons, Transactions',
    description:
        'Switch tabs and the top bar resizes to the new tab’s buttons. '
        'Settled, Archived and Inbox grow down out of the top bar; New '
        'group grows out of its button; pages from More open on a calmer '
        'spring. The Transactions filters sit on frosted glass, and a '
        'person’s photo lights their card with its own colour.',
  ),
  WhatsNewEntry(
    icon: Icons.water_drop_outlined,
    title: 'Glass that moves like liquid',
    location: 'Glass theme',
    description:
        'The tab bar now transforms into whatever you open from it: every '
        'sheet and every page in More grows up out of the bar on a spring '
        'and folds back into it when you close it. A quick action makes '
        'the ➕ itself swell into the page. Search on Transactions turns '
        'the top bar into the search field. And the glass takes the light '
        'of what\'s behind it — scroll something colourful under the tab '
        'bar and its edge glows with that colour.',
  ),
  WhatsNewEntry(
    icon: Icons.bolt_rounded,
    title: 'Glass quick actions, and smoother everything',
    location: 'Glass theme · hold ➕ (turn on in Settings → Quick Actions)',
    description:
        'Hold the ➕ and your quick actions spring out onto two arcs in the '
        'corner — slide your thumb to one and let go, and the ➕ swells '
        'into its page. XPENC also runs at your screen’s full refresh '
        'rate now (90/120 Hz where the phone supports it), with calmer, '
        'smoother motion throughout Glass. The top bar is now a floating '
        'glass capsule too: tabs scroll under it to the top of the screen, '
        'the big title flies into it as you scroll, and the tab bar grows '
        'into the month picker. Person photos now show on their '
        'transactions too, Persons scrolls under the bar and its switch, '
        'and hidden amounts turn to frosted glass.',
  ),
  WhatsNewEntry(
    icon: Icons.blur_on_rounded,
    title: 'New themes: Classic, Noir and Glass',
    location: 'Settings → General → Theme',
    description:
        'Glass is Liquid Glass, like iPhone: frosted cards, a floating tab '
        'bar with a sliding glass droplet, large titles under glass '
        'buttons, floating sheets, iOS icons and switches, swipe-back '
        'pages and bouncy scrolling — on a background you pick: Aurora, '
        'White, Black, Ocean, Sunset or Nebula. Noir (was Bold) is heavier and bolder and now has a '
        'light version too. Light, Dark or System is now its own choice. '
        'Colourful, Midnight and Cove are retired; if you used one, you are '
        'on Classic, with your light or dark choice kept.',
  ),
  WhatsNewEntry(
    icon: Icons.storefront_outlined,
    title: 'People as payees',
    location: 'Add transaction → Payee',
    description:
        'Pick one of your people as the payee — like money given to a '
        'parent that is not coming back. It shows on their page in a small '
        '"As payee" list but never counts toward owe/due. Add people or '
        'payees straight from contacts; someone already saved is reused, '
        'never duplicated. In Payees, "Connect to person" joins a payee to '
        'someone in People.',
  ),
  WhatsNewEntry(
    icon: Icons.radio_button_checked_rounded,
    title: 'Quick actions ring',
    location: 'Hold ➕ · set up in Settings → Quick Actions',
    description:
        'Hold the ➕ and a ring of 8 shortcuts opens mid-screen — slide '
        'toward one to open it, or back to ✕ in the centre to cancel. Any '
        'slot can be a screen, a calculator, Add money in/out or a saved '
        'transaction template. Your old 3 shortcuts carry over.',
  ),
  WhatsNewEntry(
    icon: Icons.task_alt_rounded,
    title: 'Settled, instead of vanishing',
    location: 'Persons → ✓ in the top bar',
    description:
        'When someone\'s balance reaches zero, XPENC now asks: Move to '
        'Settled, Archive, or Keep here — nothing disappears on its own. '
        'Settled people and groups keep their history and move back by '
        'themselves the moment money is owed again.',
  ),
  WhatsNewEntry(
    icon: Icons.delete_outline_rounded,
    title: 'Delete a person or group',
    location: 'Persons → hold a person or group → Delete',
    description:
        'Delete now works even with history: every entry and group expense '
        'goes with it, and the money they moved is put back in your '
        'accounts. The confirm dialog says exactly how much will be removed.',
  ),
  WhatsNewEntry(
    icon: Icons.calculate_outlined,
    title: 'Calculators (Beta)',
    location: 'More → Calculators',
    description:
        'FD & RD, Loan EMI with a year-wise schedule and prepayment savings, '
        'SIP & Lumpsum with yearly step-up, PPF, GST, and Income Tax for '
        'India (new vs old regime), the US, the UK and Germany. Results '
        'update as you type.',
  ),
  WhatsNewEntry(
    icon: Icons.tune_rounded,
    title: 'Correct a balance',
    location: 'Accounts → an account → ✎ next to the balance',
    description:
        'App says ₹100 in cash but your wallet has ₹75? Enter what you '
        'really have and the difference is saved as one "Correction" — no '
        'made-up payment, and your history stays as it was. Corrections never '
        'count as money in or out, but they lower the XPENC Score\'s '
        'Tracking habit, so logging as you go still pays off.',
  ),
  WhatsNewEntry(
    icon: Icons.account_balance_outlined,
    title: 'Account Reports, rebuilt',
    location: 'More → Account Reports',
    description:
        'Money in and out for any month or year, plus seven reports: '
        'Balances, Activity per account, Balance history for any account, '
        'Transfers between accounts, Payment methods, Cards & pay later '
        '(spent, repaid, next due) and Account health — accounts below zero, '
        'under their minimum or sitting unused.',
  ),
  WhatsNewEntry(
    icon: Icons.history_rounded,
    title: 'Add loans that started years ago',
    location: 'Goals & Loans → Loans → +',
    description:
        'Dates now go back to 2000, and the first auto-payment can start on '
        'the loan\'s own start date — every past EMI is posted the moment '
        'you save, split into interest and principal. Older dates show '
        'their year, so a 2017 payment never looks like this year\'s.',
  ),
  WhatsNewEntry(
    icon: Icons.account_balance_rounded,
    title: 'Loan payments, clearer',
    location: 'Transactions → an EMI',
    description:
        'An EMI\'s interest always gets a category (the loan\'s, the '
        'rule\'s, or EMI), you can name the lender as payee on a loan\'s '
        'Auto rule, and the payment card now says Interest and Principal. '
        'The loan screen no longer shows a "You\'re saving" amount when '
        'you haven\'t paid extra.',
  ),
  WhatsNewEntry(
    icon: Icons.groups_outlined,
    title: 'Who owes whom in a group',
    location: 'Persons → a group → Who owes whom',
    description:
        'Each member\'s net balance, the fewest payments that settle the '
        'group, and every pairwise debt with the expenses behind it. Group '
        'expenses also carry a tappable group tag.',
  ),
  WhatsNewEntry(
    icon: Icons.fullscreen_exit_rounded,
    title: 'Nothing hidden under the nav bar',
    location: 'Every list',
    description:
        'The last item of every list now scrolls clear of Android\'s '
        'gesture bar or buttons, so you can always reach and tap it.',
  ),
];
