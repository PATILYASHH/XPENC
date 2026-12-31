# Changelog

All notable changes to XPENC are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Release process: see [docs/RELEASING.md](docs/RELEASING.md).

## [Unreleased]

### Added
- **Budgets of your own that start empty.** Budgets → **New budget**: name it
  ("2027"), add only the categories it's for, and give each its own limit.
  Your other budgets stay as they are, and nothing needs archiving first.
  Make as many as you like.
- **One Budgets page instead of two lists.** Your category limits are now the
  budget called **Monthly**, next to the ones you make. Pick one at the top and
  see only that one. No limit was changed.
- **A main budget.** Tap **Make main**: it's the one on your Dashboard, Stats
  and widgets, and the one that alerts you, so the same spending doesn't alert
  twice. If it has dates, Monthly stands in before and after them. Other
  budgets of your own still alert if you gave them alert levels.
- **AI apps can add categories** through CONECTR, with a limit in Monthly or
  in one of your own budgets. It goes by what you chose for Budgets.
- **Ask an AI app to design your budget** through CONECTR. One suggestion sets
  up the categories, subcategories and limits, and saves them as a category
  template. It uses the categories you have, moves them with their history,
  and never deletes any. It always waits for you, even on Auto.
- **A budget for a whole year.** Pick the year, or your own dates, and choose
  whether the limits start again every month.
- **AI apps can suggest budget changes** through CONECTR: a new budget, a new
  limit, or a category added or taken out. The Review Inbox shows what would
  change, and nothing does until you accept it.
- **Settings → CONECTR in two parts.** "Share with CONECTR apps" lists which
  of your apps get something from XPENC, what and why, each with its own
  switch. "Share with AI" has Read and Write for every module.
- **Choose how AI apps write, module by module:** Off, Ask me, or Auto. Ask
  waits in the Review Inbox as before. Auto goes in by itself the next time
  XPENC is open: XPENC first says what can go wrong, takes at most 20 a day,
  and lists each one under "Added without asking". Auto is off until you
  choose it.
- **AI apps can suggest more:** accounts, loans, goals, money lent and
  borrowed, Auto payments, trips, investments and their prices, and renaming
  a payee. They can't delete anything.
- **Budget templates open by themselves.** Tap a category template file, or
  Apply in ExoStore, and XPENC shows what's in it and asks: **Switch**, **Just
  add it** or Cancel. Before switching it saves the categories you use now as a
  template ("Before Student"), so **Undo** brings them back, and so does
  switching back later. Opening the same file twice adds it once.
- **Live prices for investments (beta).** Settings → Advanced Features has a
  new section, **Connector advanced features**. Read what it means, turn on
  Live prices, and match a holding to its mutual fund or coin: XPENC, still
  offline, then takes the latest price from the Connector app when you open
  it. A price that moved more than 40% waits for your word. Stocks and gold
  stay by hand. Needs an updated Connector app.
- **Share trips, investments, payees and stats** with AI apps. All four are
  off until you turn them on.

### Fixed
- **A file you opened, or a message you shared, no longer comes back** when
  Android reopens XPENC from Recents. It could apply a theme again, or crash
  if the file was gone.

## [1.6.8] — 2026-12-26

### Added
- **Complete a trip or event.** Tap **Complete** on its card or its page and
  it moves to the new **Completed** tab, with its full report. Reopen it any
  time. One whose dates have passed is closed on its last day.
- **What a trip did to your accounts.** Its page and PDF show each account's
  balance before the trip, after it, and how much of the change was the
  trip's. The page also lists who was on it and what's owed, with **Share as
  PDF** at the top.
- **Save up for a planned trip.** On a trip that hasn't started, tap **Start
  saving**: set how much you need and by when, and XPENC makes the goal, works
  out the monthly amount and can move it automatically. It stops when the
  goal is full or the trip starts, and the money stays in the goal until you
  take it out.
- **Duress PIN** (#245). Settings → Security & Privacy: a second PIN, as long
  as your real one, that seems to unlock XPENC as usual. You choose what it
  does: open a decoy with made-up spending, erase XPENC, or make an encrypted
  backup and then erase. Your real PIN leaves the decoy.
- **Unlock with a key file** (#242). Choose a file to unlock XPENC: one it
  makes for you, or any file you already have. It works beside another
  unlock method, never as the only one.
- **Receipt photos in backups** (#233). Turn on **Include receipt photos** in
  Backup & Restore and your receipts travel with the backup and come back on
  restore. Off by default. New receipt photos are also shrunk to a readable
  size, so they take less space.
- **Recently deleted** (#257). A deleted transaction can be undone right
  away, or restored from More → Recently deleted for 30 days, with its tags,
  splits and links. The list stays on this phone and isn't in backups.
- **Safe to spend** (#257), a new Dashboard card: money in, less money out
  and the bills still due, spread over the days left. Add it from Customize.
- **A calculator in the amount pad** (#257). ÷ × − + and 00 keys, with the
  result showing as you type.
- **The note picks the category** (#257). Write a note on Add and XPENC picks
  the category from your keywords, or from where that note went before. A
  category you pick yourself always wins.
- **More in Stats and Calendar** (#257). Filter Stats by account or tag, see a
  money flow chart in Cash flow, and turn on a heatmap of your spending on the
  Calendar.
- **Hints for new users** (#257) on the Dashboard, Add, Transactions, Stats
  and Calendar. Already using XPENC? They stay hidden; bring them back from
  the Guide.
- **All time** (#260) on the Dashboard's month button, for the This Month card
  and Spending. Budgets keep showing the current month. All time statements
  now start at your first entry.
- **Logo packs** (#244). Get the logos of banks, wallets and apps for your
  country from xpenc.in/icons, import the pack in Settings → Appearance →
  Logos, and use them on accounts, categories and transactions.
- **16 colours, and your own** (#237). Categories, tags, accounts, goals,
  loans and shopping lists share the same colours. Tap ＋ at the end of the
  row to mix one or enter a hex code.
- **Choose what a swipe does** (#243). Settings → Advanced Features → Swipe
  actions: swipe a transaction left or right to delete, edit, duplicate,
  share or save it as a template. Until you change it, left deletes and right
  does nothing, as before.
- **Your own top bar** (#248). Settings → Advanced Features → Customize top
  bar: up to three buttons on every tab, in your order. **Lock now**, one of
  them, locks XPENC straight away.
- **Money out and Money in from the app icon** (#254, Android). Hold the XPENC
  icon on your home screen to go straight to Add.
- **Open a category from the Spending chart** (#255). Tap a slice for its
  name, then again to open that category for the month.
- **More in Type it** (#238, #246, #247). Tap an account card to pay with it,
  or several to split the payment. Half-typed words and past entries are
  suggested, and the preview shows the tags the entry will get.
- **Two kinds of Glass.** In the Glass theme, pick **Liquid Glass** or
  **Glassmorphism**, and slide from clear to frosted with a live preview.
- **Bank name and last 4 digits, later** (#253). Edit account now has both, so
  they no longer have to be filled in when you add the account.
- **Indonesian**, started as a language pack on
  [xpenc.in/languages](https://xpenc.in/languages).
- **ExoCloud and Google Drive on XPENC web.** Settings → Connector now offers
  the same three places as the Connector app, not only GitHub.
  - **ExoCloud**: sign in with Google, GitHub or a code by email, then enter
    the recovery key from your phone, or make one here. Backups are encrypted
    in the browser.
  - **Google Drive**: the same `EXOBACKUPS` folder your phones use. Google's
    access lasts about an hour in a browser; after that, Sign in again.
- **Trips & events** (#251), what Modes is now called (More → Trips &
  events).
  - **Cards, list or grid.** Each trip is a card in its own colour with its
    dates, what you spent, its budget bar and who's on it. Pick Cards, List
    or Grid from the top bar.
  - **People & settle up.** In a trip with people: what it cost all of you,
    who paid what and each person's part, and the fewest payments that
    settle it, everyone against everyone. Tap one of your own payments to
    record it. **Split a bill** sits on the trip's home, whoever paid.
  - **More ways to start.** Business trip, Wedding, Party, Festival and
    Moving home join Trip and Blank. Each brings its own categories, and you
    can drop any of them before saving.
  - **Day by day.** A trip's page shows a bar for each day's spending,
    summed by week on long trips.
  - **Export as CSV** from a trip's page: every transaction, every split
    bill with each person's part, and each person's totals. The shared PDF
    now also says who paid what.
  - **A Trips & events card for the Dashboard**: the trip that's ON, or the
    next one. Add it from Customize.
- **A new first run**, on Android, iPhone and web. Seven animated pages: new or
  returning (returning opens Backup & Restore), how to track money, the
  theme, then country, currency and language, accounts, budgets, and
  everything XPENC does. Accounts and budgets can be skipped, and Basic
  leaves them out. Flags and Hindi now show on XPENC web instead of boxes.
- **Themes you import** (#258). Download a theme from xpenc.in/themes and
  open it with XPENC, or use Settings → Appearance → Theme → **Import
  theme**. It brings its own light and dark colours and small drawings
  behind the Dashboard's first card. It sits beside Classic, Noir and Glass
  until you remove it. Income and expense colours never change with a theme,
  and one that would be hard to read is refused. A theme can also move:
  snowfall, lights, snow on the cards (still, with reduced motion on). The
  first is Summer 2027.
- **Christmas 2026**, a theme to import from xpenc.in/themes. Cards are slabs
  of ice with frost in the corners and fractures running through them, on a
  frozen lake; buttons crack where you press. Snow falls and gathers on the
  cards, lights and bells hang across the top, and Santa passes over. Glass
  stays as it always was: in the earlier 1.6.8 betas Ice had taken its place,
  and whoever had Glass has it back, with the same settings.
- **New Year 2027**, a theme to import from xpenc.in/themes. Midnight blue
  and gold (champagne cream in light mode), with a faint 2027, fireworks and
  stars on the Dashboard's first card. Gold, rose and mint confetti falls,
  sparks rise, gold lights hang across the top, a shooting star passes over,
  taps sparkle, and a night owl in a party hat holds ➕. Holding ➕ fires a
  skyshot: a spark rises from your thumb, cracks open in the middle of the
  screen and throws the actions out like its stars. Hidden amounts show four
  firecrackers instead of dots, however large the amount. With reduced motion
  on, the ring opens at once. On an older XPENC the theme still installs,
  without the skyshot and the firecrackers.
- **Screenshots and bills read properly.** Share a payment screenshot or a
  photo of a bill to XPENC and it now gets far more of them right, still
  entirely on your phone.
  - **Bills and till receipts**: the shop and the total to pay, not the
    subtotal, tax, cash or change.
  - **More payment apps**: layouts from PayPal, Cash App, Venmo, Zelle, Wise,
    Revolut, GCash, M-Pesa, PIX and Bizum, next to PhonePe, Google Pay, Paytm,
    BHIM and Amazon Pay, in any currency.
  - **₹ is no longer read as a digit**, which turned ₹1,899 into 21,899.
  - Dark mode, coloured headers, shadows and tilted photos are evened out
    first. A failed payment isn't added.
- **Share with AI through CONECTR** (Settings → CONECTR, off by
  default, Android with the Connector app). AI apps you connect to CONECTR,
  such as Claude and ChatGPT, can read your accounts, transactions, budgets and
  dues, and suggest an expense, transfer or reminder. Each suggestion shows the
  exact amount, account, category and date, and nothing is added until you
  accept it. Suggestions wait in your Review Inbox. Turning it off deletes the
  shared copy. What is shared is listed in the privacy policy.
- **AI suggestions on the Dashboard.** Up to three show at the top with Accept
  and Reject, and the inbox button in the top bar counts all that wait.
- **Settings → CONECTR**: everything XPENC passes on through the Connector app,
  in one place. Choose what AI apps can read (accounts, transactions, budgets,
  Auto payments, loans, goals, people, upcoming dues), and whether they may
  suggest entries. **Send dues to PLANR** moved here from Notifications.
- **External import in About**: links to the themes, languages, logos and
  category templates you can download from xpenc.in and import. Below it,
  **More on xpenc.in** links to all features, XPENC in your browser, XPENC for
  iPhone, SheetConv and the privacy policy.
- **Change an account's starting balance** (#261). Account → ✎ Correct
  balance → **Starting balance**: when the figure you started with was wrong,
  for example it already held money a person owed that you've since added on
  Persons, change it there. Every balance since moves by the difference and
  no transaction is added. **Correction today** still records a Correction,
  as before. Loans and goals keep their own editors.
- **Turn a smart tag on from Type it** (#247). The hint about `{month}` and
  other smart tags now has a **Turn on** button, so they go on every new
  entry without a trip to Categories & Tags.
- **A budget over several categories** (#229). Budgets → **New budget**: give
  it a name, an amount, a colour and icon, and pick any main categories or
  subcategories. Everything spent in them counts towards the one limit. It
  renews every month, or runs once between two dates you set. It has its own
  alerts and lists the transactions it counted. Category budgets work as
  before, and a category can be in both. The total at the top of Budgets is
  still category budgets only, so nothing is counted twice.
- **Note and date when reviewing a message** (#259). Categorise a shared bank
  SMS or screenshot and add a note, and change the date and time, before it's
  saved. If the message names another day, that day is offered in one tap.
  The note is no longer filled with the payee's name.
- **A "last used" date pill** (#231). The date sheet on Add shows the day
  your last new entry was saved for, beside Today and Yesterday, so a batch
  of entries for one past day is one tap each. It lasts until the app
  closes.
- **Duplicate on the same date** (#230, #241). A transaction from another day can
  be duplicated onto that day as well as onto today: hold it in the list, or
  tap Duplicate on its page, and pick.
- **Note suggestions.** Notes you've written before sit in one row under
  the Note field on Add, scrolled sideways: ones used in the chosen category
  first, then your most used. Typing narrows them; a tap fills the note.
  Notes on hidden-from-screenshots entries are never offered.
- **A default account** (#226). Edit account → **Use for new transactions**
  makes Add and Type it start on that account instead of the last one used.
  If it's archived or deleted, they go back to the last used.
- **Merge categories** (#227). A category's ⋮ menu → **Merge into…** moves
  everything filed under it (transactions, split lines, Auto rules,
  keywords, templates, reminders, subcategories) into another category of
  the same kind, then removes it. Its budget moves across unless the other
  already has one. A backup is taken first.
- **Repeat every N** (#228). An Auto rule can repeat every 3 months, every
  28 days, every 2 years and so on: Repeat every [N] under the frequency.
  The sheet shows the date after the first, Stats counts it per month, and
  a month-end day still snaps to shorter months.
- **Split with someone** (#218). On Add, a new expense can be split with one
  person: pick them, enter their share (or tap Half). Your part is saved as
  the expense; theirs goes to lending under their name, paid from the same
  account. ₹2,000 paid with ₹800 theirs is a ₹1,200 expense, and they owe
  you ₹800.
- **Investments** (More → Plan & Automate). Track shares, crypto, mutual
  funds, gold or anything else in groups you name yourself. Add what you
  hold, what you paid and today's price; update the price whenever you
  like. The page shows current value, invested, floating profit or loss
  (amount and %), profit booked by selling, a chart of worth against
  invested (or profit/loss over time, 1M to All), where the money sits by
  group, and each group's holdings, sortable by value, profit/loss or name.
  Each holding has its own page with a price chart against your average
  price, Buy more (averages the price), Sell (books the profit or loss) and
  its full history. Fractions like 0.0025 BTC work. Investments are kept out
  of accounts, net worth and income, and are in backups.
- **Goals with interest and a lock-in.** For a fixed deposit, recurring
  deposit or savings scheme, a goal can have an interest rate, how often it
  compounds, a "locked until" date and an early withdrawal penalty. Its page
  estimates the interest earned so far, what it matures to, and what
  breaking it today would cost. **Record interest** adds what the bank
  credited (prefilled with the estimate) as income into the goal.
  Withdrawing before the lock ends asks first, and Add warns too. Add funds
  and Withdraw can now be dated, so a deposit made earlier earns from its
  real date.
- **Spending in the Quick add notification** (#256). The notification
  reads like a progress card: "₹12,400 of ₹20,000 spent", a bar, what's
  left and the days to go, and, expanded, your top categories. The reply
  buttons stay. Off with Settings → Notifications → Show spending.
- **Four new home-screen widgets** (#256): **Budget ring** (every budget as
  one arc of a ring, filled as far as it's spent), **Budget rings** (your
  top three budgets as rings inside each other), **Goals** and **Loans**.
  The Budgets widget gets a bar per budget, and Quick Add gets **Type it**
  and **Voice**.
- **Widget previews.** The widget picker shows each widget with sample
  figures (Android 12 and later) instead of the XPENC logo.

### Changed
- **Type it keeps your words on the keyboard** (#246). The field and its
  suggestions sit at the bottom, right above the keyboard, and the preview,
  accounts and Save sit above them.
- **What's new shows only this version.** The page had piled up cards from
  many earlier versions; it now lists what's new in 1.6.8 and nothing older.
- **App levels renamed**: Medium is now **Moderate** and Pro is now
  **Expert**. Basic keeps its name, and nothing about your data changes.
- **Add starts short** (#218). Amount, account and category come first;
  payee, note and the split options are under **More options**. Add
  remembers whether you left it open. It opens by itself when you edit an
  entry or one of those fields already has something in it, and splits
  with a trip's people stay up front.
- **Auto rules priced in another currency** (#218). Turn on Foreign
  currency, now right under the amount, and type the foreign price: the
  amount fills in at your saved rate. You can still type the amount
  yourself. A rule on a dollar account is typed and shown in dollars.
- **The ➕ opens Add with one tap** (#219). No choice sheet first, unless
  you have templates: then one tap shows them, with Type it and Start from
  scratch, as before. A double-tap opens Type it with the keyboard up and, where voice add works,
  the mic listening: type and the mic stops, or speak and the words fill the
  field; Save files it either way. Your templates are on that page too (hold
  one to edit or delete it). On a PC the ➕ still opens the sheet. Voice add
  no longer takes over the tab bar.

### Fixed
- A split bill a friend paid on a trip now counts in that trip's balances.
  Before, only bills you paid did. Bills already recorded are fixed when
  the app updates.
- **Editing an Auto rule no longer loses its category** when the sheet
  opens before the categories have loaded, which made Save ask you to pick
  a category again.
- **Hiding amounts hides the monthly totals too** (#249). Money in and out on
  Transactions stayed visible while everything else was hidden.
- **An archived account keeps its name** on past transactions (#252). It used
  to disappear from them.
- **No more empty `.pending` files** in the backup folder (#239). Ones XPENC
  left behind are cleaned up after the next backup.
- **XPENC web and the Connector app share one GitHub backup** (#240). Web kept
  using the old `XPENC-BACKUP` repository, so the two never saw each other's
  backups. Your latest backup is carried over and the old repository is left
  as it was.
- **Google Play no longer hides XPENC from devices without a microphone.** Voice add's microphone permission made Play treat a microphone as required, which dropped 19 devices (some tablets and TVs) on the first 1.6.7 upload. The microphone is now marked optional, as the camera already was. The Play build of 1.6.7 is versionCode 37 for this.

### Security
- **Check that an APK is really XPENC** (#250). The signing certificate's
  SHA-256 fingerprint is in the README and in every GitHub release's notes,
  for apps like AppVerifier. A release signed with any other key is refused
  before it's published.

## [1.6.7] — 2026-12-02

### Added
- **Send dues to PLANR** (Settings → Notifications): reminders, bills, card bills and money lent or borrowed go to PLANR as reminders, through the Connector app. Only names, amounts and dates — never balances. On by default; nothing goes online. The privacy policy (PRIVACY.md and xpenc.in/privacy) now describes it, along with entries shared with a friend, which the website's copy had missed.
- **Encrypted backups** (#41, optional). Backup & Restore → **Encrypt
  backups** locks every backup from then on with a password you pick
  (AES-256-GCM, key from PBKDF2-HMAC-SHA256 at 600,000 rounds). The file
  keeps its `DDMMYYXPENCEBACKUP.json` name, so automatic backups, retention,
  Share and Connector work as before, but anyone else with the file (a file
  manager, a cloud copy, Connector's GitHub repo) sees only scrambled data.
  Restoring on the same phone needs no password; anywhere else XPENC asks
  for it, then remembers it for the next backup from that phone. There's
  no way to reset the password. Backups made before you turn it on stay
  readable. Not available on XPENC web, though web can still open an
  encrypted backup with Import from file.
- **Lock backups with your recovery phrase** (#210). With a master
  recovery phrase set up for the lock screen, **Encrypt backups** offers it
  in place of a separate password: type the 10 words once to confirm, and
  every backup from then on is locked with them. Restoring on another phone
  asks for the 10 words (any case or spacing). Set up a new phrase later
  and new backups follow it; older ones keep the phrase they were made
  with. Turning the phrase off for the lock screen doesn't unlock the
  backups, and Backup & Restore says when they're still locked with an old
  phrase.
- **Total money, taken apart.** Tapping the dashboard's Total money card
  now zooms into a page of where that money is: every account by kind
  (cash, bank, prepaid, goals, cards, pay later, loans) with each kind's
  share and subtotal, what you own against what you owe, goal and loan
  progress, foreign accounts in your own currency, and what's between you
  and people (shown apart, since it isn't in the total). It follows the
  dashboard's month. The card used to open Customize dashboard, which keeps
  its link at the foot of the dashboard.
- **Auto money tracking** (BETA, Android, test builds only). Settings →
  **Advanced Features** → Auto money tracking reads bank SMS again, on the
  phone, and turns each payment into a Review Inbox card. Only the senders
  on its list are read: the banks people shared through the "Bank support"
  form on GitHub (HDFC #165, Federal Bank #211) and the ones shipped
  before, plus any you add by sender ID. A bank's adverts (`-P` senders)
  and messages from phone numbers are never read. The page lists the last
  30 days of messages from those banks with what XPENC read in each, adds
  one to the inbox by hand, and suggests other senders whose messages look
  like payments. Auto-add for payees you taught XPENC is optional and keeps
  every guardrail. Only builds made with `XPENC_SMS=on` (and debug builds)
  request `READ_SMS`: on the beta release that's a separate, opt-in
  `xpenc-beta-sms-arm64-v8a.apk`. The normal beta APKs, stable releases,
  Play and F-Droid still don't ask for SMS, because Play Protect blocks
  browser installs of apps that do.
- **Smarter sharing in.** Categorise in the Review Inbox now starts on the
  category you taught XPENC for that payee ("Remember this merchant").
  OTPs, offers and declined payments are still turned away.
- **Smart tags** (#189). A tag can hold a date part: in More → Categories
  & Tags → Tags → +,
  tap **Month**, **Short month**, **Year** or **Quarter** to add
  `{month}`, `{mon}`, `{year}` or `{quarter}`, mixed with any text (e.g.
  `{month} {year}` or `Coffee {mon}`). When a transaction is saved it gets
  the plain tag that reads on its own date, "December 2026" now and
  "January 2027" next month, so templates and Auto rules carrying a smart
  tag never need editing. A tag you already have with that name (like
  "december") is reused. Auto rules tag each posting with its own month,
  and **Save as template** turns the date tag back into the smart tag.
  Month names follow the app language.
- **Archived goals & loans** (Goals & Loans → archive button). Archived
  goals and loans now have their own list, with **Restore**. They used to
  be reachable only from Accounts → Archived.
- **Edit a saved template** (#205). In the ➕ sheet, tap ✏️ next to a
  template to change its name, amount, type, accounts, category, payee,
  note or tags. You no longer have to delete it and save it again from a
  transaction. Transactions already made from it stay as they are.
- **Search everything** (#209). Search the whole app: pages and settings,
  transactions (by note, payee, category, account or exact amount),
  accounts, categories, people, payees, tags, trips and shopping lists.
  Type several words to narrow it down. Put **Search** in one of the
  hold-➕ menu's bubbles (hold ➕ → ⚙ Edit) to reach it; with every bubble
  empty, holding ➕ opens Search straight away.
- **CSV import reads European dates** (#206). `16.11.2026`, `1.2.2026`
  and `16.11.26` now import, alongside the slash and dash dates that
  already worked.
- **A person's entry opens its own page.** Tapping an entry in someone's
  history now shows everything about it: the account, due date, group,
  tags and note, and what the balance was right after it. Share sends a
  receipt of just that entry as an image or PDF. Edit and Delete are in the
  top bar. Holding an entry still opens the edit sheet straight away.
- **Exo icons.** The icon library is now Exo icons, with about 290 icons in
  14 sections (food, transport, home and bills, faith and more). It also
  has an iOS-style set and about 70 brand logos for subscriptions, apps,
  cards and wallets (Spotify, YouTube, Visa, PayPal and more). Search looks
  through all of them, and a section name finds its whole section, so
  "food" brings up every food icon. Icons you already picked look the same.
- **Voice add** (India, Android 12+). Double-tap ➕ and say the
  transaction. The bottom bar shows what it hears, and the ➕ turns into
  **Continue**, which opens Add Transaction filled in: money in or out,
  amount, category, note, payee and day. It understands Indian English and
  Hinglish, with no AI involved. It uses only Android's on-device speech
  recognizer, never an online one, and offers the offline language download
  where Android allows it. It asks for the optional microphone permission
  the first time.
- **Your country, kept.** The country you pick on first run is now saved,
  and Settings → **Country** changes it. A country switches its payment
  methods on to start with (UPI in India; Venmo and Cash App in the US;
  Revolut in Europe), and India's calculators and voice add follow it.
  Installs from before this count as India when the currency is ₹.
- **Arabic, and right-to-left layout.** Arabic is a language pack on
  [xpenc.in/languages](https://xpenc.in/languages). Right-to-left languages
  now mirror the whole app: pages, dialogs and sheets.
- **Edit the dashboard where it is.** Hold any Dashboard widget for a
  second (it swells as it charges) and the Dashboard turns editable in
  place: widgets wiggle, drag one by its handle to reorder it, ✕ removes
  it, and **Add widget** above the bottom bar brings removed ones back.
  **Reset** puts back the original layout, and **Done** or Back finishes.
  Every change saves as you make it. Each widget now has its own ⚙ options,
  two or three choices each, the first always the widget as it was: how
  many to show, filters for People, Groups and Recent, how far Upcoming
  looks ahead, rings or bars for Budgets, chart or list for Spending, and
  more. Holding an account on the Dashboard opens the editor too, and
  **Arrange accounts** is now in the Accounts widget's options.
- **Edit the bottom bar by holding it.** Hold the bar for a second and
  each tab becomes a wheel of modules. Pick one for any of the four tabs,
  Dashboard and More included. Landing on one already on the bar swaps the
  two, and More always stays on the bar. Labels can be turned off, and
  **Reset**, **Done** or Back finishes. Not available while a mode is in
  focus.
- **Edit the ➕ menu in place.** Hold ➕, slide onto ⚙ **Edit** in the top
  corner and let go. Every action is laid out in a tray: tap one to add it
  or take it out, or tap a bubble first to choose what that bubble opens.
  **Reset**, **Done**, or Back to cancel. Works in Glass and the classic
  themes.
- **Calculations, in one place.** More → **Calculations** holds every
  calculator on one page, by section (Save & grow, Borrow, Tax), instead of
  six separate tiles. Shortcuts and quick actions you saved still open each
  calculator. GST, PPF and India's income-tax regimes show only when your
  country is India; elsewhere Income Tax opens on the US.
- **Move transactions between categories in bulk.** On a category's page,
  hold a transaction to select it, pick more, then **Move to…** another
  category of the same kind (split parts and subcategory lines included).
  Tapping a tag opens its own page, with the same select-and-move. A
  category with no transactions can now be deleted straight away from its
  page's ⋮ menu or the Archive dialog, without archiving it first.

### Changed
- **Tablets get their own layout.** The tabs sit in a vertical rail in the
  bottom-right corner, where the thumb rests (four tabs stacked, ➕ under
  them), and a ☰ menu top-left lists every page. List tabs read as a
  centred column clear of the rail, and the dashboard goes to two columns
  on a wide screen. A tablet is a touch screen at least 640 dp on its short
  side; PCs keep the sidebar. Pages opened from a tab (Add, Settings) are
  still full width for now.
- **Classic is quicker.** Pages open with the phone's own transition in
  about half the time, sheets slide up faster, and lists, numbers and bars
  arrive at once instead of easing in one by one; nothing bounces. The tab
  names are gone from the top-left corner (the bar below already says
  where you are); the Dashboard still shows a trip you're in, and Total
  money once you scroll past it.
- **Noir is bolder.** Text is heavier throughout, cards have no divider
  lines between rows, icons are square-cornered, and on a phone the bottom
  bar floats a little above the edge of the screen. Motion stays, settling
  softly instead of bouncing.
- **Editing the bar and the ➕ menu follows your theme.** Holding the bar
  or the ➕ to edit now draws in Classic's or Noir's own colours, over the
  page's background, instead of the same dark overlay everywhere (Glass
  keeps its frosted look).
- **Add Transaction: accounts as cards.** Paid via, Deposit to, and a
  transfer's From and To are now a row of account cards you swipe through,
  each with its icon, name and balance (a debit card shows the bank it
  draws from). Tap one to pick it. Hold a card for a second to arrange the
  row: ‹ › move a card, ✕ takes it off this row, and ＋ brings it back. The
  order is the one Dashboard and Accounts share. **N more** opens the full
  list, so no account is ever out of reach.
- **Add Transaction, tidier.** Foreign currency is a 🌐 next to the amount,
  shown once you have another currency (a rate or a custom one in Settings
  → Currency). The date and time are a small label under the amount; tap it
  for Today, Yesterday, a calendar and the time. A new entry you don't date
  is stamped when it's saved. **Done ⌄** above the keypad hides it to show
  more of the form, and tapping the amount brings it back. **Hide from
  screenshots** is an eye in the top bar instead of a switch at the bottom.
- **Dashboard: Spending shows every category.** Under the donut, every
  category for the month is listed with its amount and share, biggest
  first, and small ones are no longer folded into a grey "Other". Tap one
  to open that category at that month.
- **Dashboard: Total money stays in sight.** Once the Total money card
  scrolls away, the top bar shows the figure in place of "Dashboard". It's
  hidden while amounts are hidden.
- **More, regrouped.** More now has **Everyday** (Accounts, Transactions,
  Persons, Budgets) and **Plan & Automate** (Auto, Payees, Goals & Loans,
  Shopping List, Modes), and leaves out whatever your bottom bar already
  opens. Categories and Tags are one page, with Money out, Money in and
  Tags tabs.
- **Settings, in sections.** Settings is grouped into Appearance, Money,
  Capture & Shortcuts, Security, AI and Data, and Appearance replaces
  General. Customize bottom nav and Customize dashboard left Settings (hold
  the bar or a widget instead), Calendar day totals moved onto the
  Calendar, Persons settings is now **Payment methods**, and OCR
  corrections has its own row. Holding ➕ always opens the quick-actions
  menu now; its on/off switch is gone.
- **Transactions opens on this month.** The card over the list shows the
  month's entries, money in and money out instead of all-time totals. Use
  ‹ › or swipe the card to change month, or tap the month for a picker
  where a dot marks each month that has entries. It also has **All time**.
  Filters' date options are now Month, Week, Custom and All. When the list
  covers more than one month, each month gets a header with its own totals.
  Searching and the Linked view still look through every month.
- **Persons: Pay and Request moved to the top bar.** The payment buttons
  are now one Pay (or Request) button next to Share. It opens a sheet with
  UPI, PayPal, Venmo, Cash App and Revolut. A method that isn't set up says
  what's missing, and tapping it takes you where to add it.
- **Persons: history by month.** A person's entries are grouped under each
  month's name, newest first.
- **Bouncier, smoother motion.** Tapping ➕ grows Add Transaction out of
  the button on a soft spring, in every theme, and Back folds it into the
  ➕ again. Tab icons dip under your finger and spring back with a small
  bounce, and the Glass tab highlight lands with a little give. The Glass
  ➕ pops back in after a sheet closes instead of sliding out from under
  the bar.
- **Quicker, smoother opening animations.** A card zooming into its page
  takes 340 ms instead of 500, pages growing out of a bar 460 ms instead of
  720, and sheets drop the still tail at their end. The zoom also stops
  drawing its window once the page covers it, and Glass's lens shader on a
  growing sheet or page stops once it's past bar size, so far fewer frames
  drop on the way.
- **Glass: Transactions' filter chips** are now the same glass as every
  card, without a blur and a glow of their own; the chosen one fills with
  the accent.
- **Glass: Dashboard's top bar** no longer runs the title into the buttons
  when it lands there: the month folds into its calendar icon as you
  scroll, and the title fades before it can reach the buttons.

### Removed
- **Local AI and Exo** (from the 1.6.7 betas). Ask Exo, Explain my month,
  AI Memory, AI-read shared messages and the AI category pick are gone,
  along with the llama.cpp / whisper.cpp library, so the APK is about
  5 MB smaller again. Notes saved in AI Memory are deleted when you update.
  Voice add (double-tap ➕) stays: it never used the AI.

### Fixed
- **Snackbars with a button never went away** (#220). "Saved €21.99 · Edit" after Type it, Undo after archiving a category, and the rest stayed on screen until XPENC was closed: Flutter 3.38 keeps any snackbar with a button up until it's dismissed. They time out again; with TalkBack on they stay, so there's time to reach the button.
- **A refund's payee didn't show** (#224). The transaction page showed the Payee row only for money out, though money in has taken a payee since #62.
- **What's New mentioned bank-SMS tracking in builds that can't read SMS.** Stable, Play and F-Droid builds never ask for SMS, so its entry now shows only in the beta's opt-in SMS build.
- **Bank SMS with TRAI's new sender IDs** (`JD-HDFCBK-S`) count as a
  bank again, HDFC's `Sent Rs.… From … To …` UPI debits are read, and
  Federal Bank's `BAL-Rs.` balances and `spent@ SHOP on` card spends come
  out right. This also helps messages you share in.
- **CSV import reads decimal commas** (#207). A European statement's
  `-2,10` imported as 210.00. It's 2.10 now. The importer looks at the
  file's amounts and picks `1,234.56` or `1.234,56` for you. You can switch
  it under **Amounts are written as** and check the preview before
  importing.
- **A loan can be deleted again.** Deleting a loan with no payments did
  nothing. Now it goes, along with an Auto-pay EMI rule that never posted.
  A loan with payments still asks to be archived instead.
- **A loan keeps its repayment start date.** A loan saved without an
  interest rate came back with today's date. The date you pick is kept now.
- **Restored loans are back on the Loans tab.** Backups made before 1.6.5
  didn't save the loan details, so after a restore or a Connector import a
  loan showed on the Dashboard and in Accounts but not under Loans. The app
  now puts those loans back on the tab, with the EMI taken from their
  Auto-pay rule. The interest rate and tenure weren't in the backup, so
  re-enter them with **Edit loan** to get the interest split back.
- **Quick add from the notification stops spinning.** After you send an
  amount, the reply box clears instead of spinning until the app is closed.
  `12,50` is now read as 12.50, not 1,250.

## [1.6.6] — 2026-11-15

### Added
- **Refunds give back to a budget** (#201). When adding Money in, switch
  the category picker to **Refund** and pick the spending category it came
  from. A €30 refund on a €100 purchase leaves that category's budget at
  €70 spent. The money still lands in the account and counts as Money in.
  Partial and full refunds both work, and both entries stay in the history.
  Link the refund to its purchase (Link transaction) and it counts in the
  purchase's budget period, even when it arrives a month later.
- **Total money is the real total, plus Available balance** (#198). Total
  money now counts every account, goals and loans included. The accounts
  you switch off in Customize dashboard (a goal, a pocket for rent) now
  only leave the new **Available balance**, shown under Total money on the
  Dashboard and Accounts when the two differ.
- **Choose the backup folder** (#200). Backup & Restore → **Backup folder**
  picks any folder inside Download, a new one included (e.g.
  `Download/backup/xpenc`), with no extra permission. Backups you already
  have stay where they are and keep being cleaned up on schedule.
- **XPENC in your language** (#191). Settings → **Language**: English,
  हिन्दी (Hindi), Deutsch (German), 日本語 (Japanese) and Русский (Russian)
  are built in. XPENC follows the phone's language until you pick one, and
  switches instantly. Dates, month names and weekdays follow too. PDFs and
  CSV exports stay in English.
- **Language packs** (#191). Settings → General → Language → **More
  languages** opens [xpenc.in/languages](https://xpenc.in/languages):
  download a pack, open it and choose XPENC, and the whole app switches to
  that language at once, with an Undo. **Import language pack** does the
  same from a file already on the phone (the way on iPhone). The first
  pack is **বাংলা (Bengali)**, and the page has a form to ask for your
  own language. A pack can
  update a built-in language too, and can be removed again. Packs live on
  this device only. Opening an XPENC backup or category template this way
  points to the screen that imports it.
- **Yearly Auto rules** (#197). A rule can now repeat **Yearly**, on the
  day and month it starts — for an annual subscription or insurance. A
  rule started on 29 Feb posts on 28 Feb in other years.
- **Goals as pockets** (#196). A goal's **Add funds** and **Withdraw** now
  reach your other goals and your loans too, not only everyday accounts:
  move money from one pocket to another, or pay a loan from one. A loan's
  **Make a payment** can come from a goal.
- **Hide Transfer in / Transfer out** (#199). Edit account → **Shortcuts
  on its page** turns either button off — e.g. Transfer out on a prepaid
  balance that can only be spent, never moved.
- **A card bill that pays itself** (#183). On a credit card tracking its
  statement, **Pay it automatically** moves what's left of the statement
  from the account you pick into the card on each due date — nothing if
  you've already paid it. It's an Auto rule, so it warns before it pays
  and you can skip a month, pay early or pause it from Auto; the card's
  own "pay by" reminder steps aside while it's on.
- **A card's statement holds at its close** (#183). With statement
  tracking on, a credit card's page shows the last statement — what the
  card owed when it closed — what you've paid since, and what's **left to
  pay** by the due date. Purchases after the close go on the **next
  statement**, shown building up, instead of raising what's due now.
- **A month that starts on payday — any payday** (#182). Settings →
  Level & Budgeting → **Budget cycle start day** now goes up to the 31st
  (a shorter month starts on its last day) and has **Last working day**,
  for a salary paid on the last Monday-to-Friday of the month. Dashboard,
  Budgets and Stats all follow it.
- **Share category templates as files** (#187). Categories → Category
  templates: **Share as file** on any saved template sends a small file
  with just the structure — names, colours, icons and which sit under
  which; no amounts, no transactions. **Import from file** adds one
  someone shared, and nothing changes until you switch to it.
- **A ready-made 50/30/20 template** (#187): everything you spend in two
  groups, Needs and Wants, with the last 20% going into Goals. Switching
  to it moves your existing categories into the groups — Rent keeps its
  history under Needs — rather than starting new ones beside them. Any
  template now does this when a category's name matches one you have.
- **More templates on xpenc.in** (#187). Category templates links to
  [xpenc.in/templates](https://xpenc.in/templates), which previews every
  template in the [XPENC-Templates](https://github.com/PATILYASHH/XPENC-Templates)
  repo (Student, Family Household and ones shared by the community) and
  downloads them for **Import from file**.
- **Budget alerts at several levels** (#186). A budget's **Alert me at**
  is now a set of levels — 50%, 75%, 80%, 90%, 100% or any other — and
  each one alerts once a budget period, so you feel the spending climb.
  One purchase that jumps past several alerts once, for the highest.
  Going over the budget always alerts too. Budgets you already have keep
  their one level until you change it.
- **What you own and what you owe** (#183). Accounts now splits Total
  money in two: **You own** (every account in credit — cash, banks,
  savings) and **You owe** (card bills, loans, anything in debt). They
  always net to the total, and an account you've left out of Net worth is
  left out of both.
- **Arrange your accounts** (#190). Hold any account on the Dashboard
  — or Settings → Customize dashboard → **Arrange accounts** — and drag
  them into the order you want. The Dashboard and Accounts both follow it,
  and a new account joins the end instead of jumping to the front.
- **Skip one payment, keep the rule** (#184). An Auto rule's actions now
  have **Skip next**: nothing posts on its next date and the rule carries
  on from the one after — a gym month you're away for, a fee waived once,
  rent paid some other way. The cash flow forecast and the "coming up"
  alert move with it, a running promo price isn't used up by a skip, and
  **Undo** puts the date back.
- **Share, rebuilt — straight to WhatsApp or Messages.** Every Share (a
  person, a group, a transaction, a trip) now opens one screen: a preview
  of exactly what goes, an **Image ⇄ PDF** slider, the period (all time,
  this month, last month or your own dates) and the card's look. Then
  **WhatsApp** or **Messages** (Android) — the file goes straight in, into
  that person's chat when their phone number is saved, with a short
  message — or **More** for every other app. It opens on Image the first
  time, then on whichever you sent last.
- **Scan to pay on a statement.** When someone owes you, their image card
  and PDF can carry a QR code of your own UPI ID (or PayPal, Venmo, Cash
  App, Revolut) with the amount filled in — they scan it and pay. On by
  default; switch it off on the share screen. Needs your ID in Settings →
  Persons.
- **Share from the Persons list.** Hold a person or a group: **Share** is
  now first in the sheet.
- **Where you're heading** (Stats → Cash flow, #177): money on hand —
  cash, bank and prepaid, minus what cards owe — carried 3, 6 or 12 months
  forward. Auto rules count on the dates they'll really post (promo prices,
  and an EMI stops once its loan is paid off), plus your usual month of
  everything else, averaged over the last 3 full months, so groceries
  that aren't rules still count. Shows where you'll be, the lowest point
  (with the day you'd run short, if you would), and month by month.
- **Add money from the Calendar.** The Calendar's ➕ now offers **Money
  in**, **Money out** or a **Reminder** for the day you've picked — Add
  transaction opens already dated to that day (the time is now; change it
  as usual). Nothing picked means today.
- **Today, one tap away.** Pick any other day — even in the same month —
  and the Calendar shows the **Today** button to jump straight back; it
  goes away once you're on today.
- **Backups from Connector come in by themselves** (Android, with Connector
  1.2.0). When Connector has pulled a newer backup from your other phone,
  XPENC takes it in as it opens — no Import from file, no "I've imported
  it". It does so on its own only when this phone has nothing that backup
  doesn't (its data is exactly what its last sync left); otherwise it asks
  first, since taking it in would replace this phone's own changes. A copy
  of this phone's data is saved before every such import. Still app to app
  on the phone: XPENC asks for no internet permission.
- **Tell Connector** (Android). Importing the backup the Connector app
  pulled from your other phone (Settings → Backup & Restore → **Import from
  file**, the file `xpenc_backup.json`) now ends with **Tell Connector**.
  One tap tells Connector the import is done, so this phone's backups carry
  on syncing from it — no going back to tap "I've imported it". It's an
  ordinary link between the two apps: XPENC still asks for no internet
  permission. Connector checks the file's fingerprint and only confirms the
  backup it actually pulled.
- **Connector friends in Persons.** Add a person straight from your
  Connector friends (Add person → **From Connector friends**), or link
  someone already here (hold them → **Link Connector friend**, or the link
  on their page). They show as "@username · Connector friend"; a friend is
  only ever one person, and the link travels in backups. On Android this
  reads the friends list the Connector app shares on the phone — XPENC
  still asks for no internet permission and sends Connector nothing.
  Linking is the first step; shared dues between friends come later.
- **Connector built into XPENC web** (Settings → Connector, off until you
  turn it on): connect GitHub and the browser syncs through the same
  private `XPENC-BACKUP` repo as your phones, by the same rule — it takes in
  the newest backup from another device before uploading its own, and a
  write that races another device is refused, never overwritten. It also
  lists your Connector friends for Persons.
- **XPENC web (preview)** at [xpenc.in/web](https://xpenc.in/web): the same
  app in a browser, fully offline after the first visit — your data stays
  in that browser, and nothing is sent anywhere unless you turn on
  Connector. Backups there are downloads
  (the same `DDMMYYXPENCEBACKUP.json`), and a phone's backup comes in with
  Import from file. On a computer-sized window it lays out for a PC: a
  sidebar with every module, a two-column dashboard, transactions as a
  table (right-click for quick actions), sheets as dialogs, and the amount
  typed on the keyboard. Things that need a phone — sharing SMS or
  screenshots in, reading screenshots, fingerprint unlock, the home widget,
  notifications, contacts and USSD pay — aren't there.

### Changed
- **A person's page says which way the money went.** "They owe" / "I owe"
  are now **Money out** (you gave them money) and **Money in** (you got
  money from them). **Settle up** clears the balance in one tap: the whole
  amount the other way, through the account you pick. Lower the amount to
  settle part of it.
- **A foreign amount uses your saved rate** (#195). With a rate saved in
  Settings → Currencies, typing what something cost in that currency now
  fills in the amount in yours. Type over it if the card charged a
  different amount; the line underneath shows the rate that works out to.
  With no rate saved, it says so instead of leaving the amount untouched
  without a word.
- **Glass feels finished.** Buttons and tabs press in the instant your
  finger lands. Sheets stretch when pulled up instead of stopping dead,
  spring back at the speed you let go, and close with a quick flick down.
  The month picker frosts over as the tab bar grows into it, so the page
  behind no longer shows through the months. On pages with their own top
  bar (Accounts, Settings and the rest), what scrolls up under the bar now
  fades into it instead of showing through the title or ending on a hard
  line. On a tablet the tab bar and its sheets sit centred instead of
  stretching across the screen. The glow around cards no longer leaves
  grey bands where a list cuts it off, and Transactions' summary card is
  no longer half hidden under the filter chips.

### Security
- **A backup no longer carries your lock.** Your PIN's hash, the recovery
  phrase's hash and the authenticator secret are left out of every backup
  and export. Importing never used them — each phone always kept its own
  lock — but they were still in the file, and a backup is a file you share
  or keep in the cloud.

### Fixed
- **An Auto rule could be paid twice** (#203). App start and a quick
  resume could run the scheduler twice at once, and each run posted the
  same due payment. A Pay now landing mid-run was also paid again. Each
  rule is now re-read inside its own save, runs never overlap, and Pay now
  pays only the date you confirmed. Pay now also reschedules the
  "coming up" alert straight away.
- **"Open with XPENC" on a language pack crashed into an error page**
  ("no routes for location: content://…"). The pack installed, but the app
  showed a dead-end page. Opening a pack now shows a proper "XPENC is now
  in …" dialog with Undo.
- **The Dashboard's Spending chart answers every tap** (#192). After the
  first tap, only a thin strip down the middle of the donut responded, so
  smaller slices couldn't be picked and the label kept flicking back. Any
  slice now shows its name and amount, a thin one gets a wider target,
  and a scroll that starts on the chart no longer flashes a label.
- **Budget alerts follow your budget cycle.** With a cycle that starts
  on payday, the "almost used" and "overspent" alerts still counted the
  calendar month, so they could disagree with what Budgets showed. They
  now count the same period.
- **Importing another phone's backup could make your PIN untypeable.** The
  lock screen takes exactly as many digits as your PIN has, and an import
  took that length from the other phone. Importing now keeps this phone's
  own PIN length.
- **Clear all data stays fixed** (#175). On 1.6.4 it failed with a
  foreign-key error on a phone with loans, templates or group expenses;
  1.6.5 fixed that, and a test now checks the wipe against every table so
  it can't come back. If it ever fails, it says nothing was deleted.
- **A day's total sits at the end of its row again.** In Transactions the
  total beside "Today" (and every other day) sat stranded mid-row; it's
  back at the right, over the amounts below it.
- **Dashboard account cards fit a larger font.** With the phone's text
  size turned up, the cards' balances were cut off at the bottom; the row
  now grows with the text.

## [1.6.5] — 2026-10-23

### Added
- **Edit an account's icon and colour** (#158). Hold an account → **Edit**,
  or the ✏️ on its page, to change its name, colour and icon together. Two
  accounts that looked alike no longer have to be deleted and re-created.
- **Archived categories** (#162). Categories → the archive button lists
  every archived category, by kind, with **Restore**. Restoring a parent
  brings its subcategories back; restoring a subcategory brings back its
  parent too. Archiving a category now offers **Undo**.
- **Delete a category made by mistake** (#162). From Archived categories,
  a category nothing has ever used can be deleted for good. One that any
  transaction, budget, rule, reminder, goal or loan uses can't — it says
  what still uses it and stays archived, so past reports never break.
- **Accounts widget as one card** (#164). Settings → Customize dashboard →
  Accounts widget: **Slider** (the row of cards you swipe through, as
  before) or **One card** — every account and its balance in a single card,
  so all of them read at a glance.
- **Pick your own colours** (#156). Settings → General → **Colours**: choose
  the colour for money in, money out, transfers and people — from the
  swatches or any hex colour — and it's used everywhere that kind of money
  shows. **Transaction icon** picks what colours each transaction's icon:
  its category (as before), the money in / out colour, or one colour for
  all. **Reset all colours** puts the built-in ones back.
- **A person's photo from your gallery.** Add or edit a person and tap the
  photo circle (or **Add photo**) to pick one from your gallery — no
  contact needed. It's shrunk to avatar size and kept on the phone.
- **Week starts on Sunday or Monday** (#166). Settings → General →
  Calendar → **Week starts on**. The Calendar tab and every date picker
  follow it. Monday is the default — the Calendar tab always started
  there; date pickers used to start on Sunday.
- **Tags on money lent and borrowed** (#168). "They owe you" / "You owe
  them" now has a **Tags** field, and each entry on a person's page shows
  its tags. When the money moved through an account, its transaction
  carries the same tags, so it shows up when you filter Transactions by
  tag.
- **Custom currencies.** Settings → General → Currency → **Create a custom currency**
  (or the same option at the top of any currency list) for one XPENC
  doesn't list: a three-letter code, a symbol, a name and 0, 2 or 3
  decimal places. It works like any other currency — as your parent
  currency, an account's own, or with an exchange rate — and comes along
  in backups. It can be edited later, and deleted while nothing uses it.
- **A page for every category** (#169). Tap a category in Categories to
  see how much went to it — **This month**, **This year** or **All time**
  — split by subcategory for a parent, with every transaction behind the
  figure. Money-in categories show what came in. A budget's page links to
  it too (**History**).
- **Pay straight from a savings goal** (#173). A goal's page has **Show in
  Money in / out**: turn it on and the goal works like a pocket of your
  bank account — pick it as the account for money in or money out (also in
  Auto rules, CSV import and modes), and its balance moves with them. Off
  by default, so every goal stays transfer-only until you say otherwise.
  Entries already on a goal stay editable if you turn it off again.
- **Running balance** (#150). An account's (or goal's) page has a
  **Running balance** chip above its history: turn it on and every entry
  shows the balance right after it, like a bank passbook — the same figure
  the statement PDF prints, ending on the account's balance today. Off by
  default.
- **Transfer in / Transfer out on every account's page** (#171). One tap
  opens a transfer with that account already filled in — "To" for Transfer
  in, "From" for Transfer out. Keep cash at home as its own account and
  "withdraw" from it into your wallet like an ATM, top up the wallet from
  the bank, or pay a card's bill from its own page. Add account → Cash: the
  ▾ in the Name field suggests **Wallet** and **Cash at home (V-ATM)**.
- **Auto transfers between your own accounts.** Auto → new rule →
  **Transfer** (it replaces G&L): move money on a schedule from one account
  to any other — bank to cash, paying a credit card bill, into a savings
  goal or towards a loan. Goal and loan rules work as before, interest split
  included, and are now listed under **Transfers**. A transfer that crosses
  currencies converts with your exchange rate.
- **Modes — a trip or an event, in focus.** More → **Modes** → **New mode**
  (start from **Trip** or **Blank**). Give it dates and a budget, the
  accounts and categories it may use, tags to put on every spend, its own
  categories and tags (a trip's "Beach shacks"), the tabs and More modules
  to show, a linked group and the currency you'll spend in. Switch it **ON**
  and everything you add joins it — from Add (with a **Part of …** switch to
  keep one out), quick add, a detected bank message or a person entry —
  while auto rules, imports and corrections never do. The Dashboard becomes
  the mode's home (spent against the budget, per day, where it went), the
  Transactions tab shows only its spends, and a bar over the tabs offers
  **Full app** and **End**. Outside it, the mode is one card in
  Transactions ("Goa trip · 12–18 Oct · −₹18,400") and one slice in Stats
  and the Dashboard's Spending; budgets don't count it, monthly totals do.
  A mode with dates starts on its first day and ends after its last. Move
  any transaction in or out from its page.
- **Modes are now a sandbox for the trip.** Switch a mode ON from the
  switch on its card or page (or let its dates do it) and the whole app is
  that mode:
  - **The Dashboard is the mode's home**, titled with its name: **Left to
    spend** first (budget − spent − planned costs still to pay), today's
    spend and the per-day allowance to stay in budget, its limits, its
    accounts, its people, its planned costs and the latest spends.
  - **Only the mode's data shows** — Transactions, Calendar, Stats,
    Payees and search read just the mode; Budgets shows its limits;
    Accounts its accounts; ➕ only its own templates.
  - **People** — pick who's with you. Inside the mode, Persons shows only
    them and only what happened on the trip, starting from zero; their full
    balances are untouched outside it. Lending and borrowing entries made
    during a mode now belong to it even when no money moved.
  - **Split with mode people** — on Add, split an expense equally with
    them (you paid); each share becomes a trip due.
  - **Account allocations** — give each account an amount for the trip
    ("₹5,000 of HDFC"). While ON it shows what's left of that; after, the
    real balance. With no budget of its own, the allocations are the
    budget.
  - **Limits** — per day, per spend and per category. Going over asks
    "save anyway?" (it never refuses), and notifications come at 80% and
    100% of the budget and each category limit.
  - **Trip wallet** — on start, move a set amount into a "<mode> wallet"
    cash account; at the end, move what's left back in one tap.
  - **Planned costs** — the hotel, the tickets: listed up front, counted
    against the budget, and **Mark paid** opens Add filled in.
  - **Templates made inside a mode** belong to it and show only there.
  - **End-of-mode summary** — when a mode ends: what it came to against the
    budget, per day, by category and account, who owes whom, the planned
    costs and the wallet's leftover. Share it as a PDF or an image.

### Changed
- **"Income" and "Expense" are now "Money in" and "Money out"** (#159). A
  refund or a meal voucher isn't income, and not every payment is an
  expense — so XPENC now says what it actually tracks. Everywhere: Add,
  Transactions, Categories, reports, PDFs, notifications and the home
  screen widgets. Your data doesn't change — backups, CSV exports and the
  `/add?type=` links keep their format. Group bills are still "expenses".
- **Contacts access off means no contacts at all** (#167). Once you've said
  no to contacts access — or turned it off in Settings → Permissions —
  XPENC hides every "from contacts" button (Add/Edit person, Link contact,
  group members, payees) and never opens your address book. Turn it back
  on in Settings → Permissions and they return.
- **"App mode" is now "App level"** (Basic / Medium / Pro), so it isn't
  confused with Modes. Settings → **Level & Budgeting**.
- **The mode that's ON is now a circle in the top-left corner** instead of
  a bar over the tabs. Tap it for the mode's name and day, **Full app** /
  **Back to …**, its page, and **End**. It's filled in the mode's colour
  while the app is the mode, and a ring once you've stepped out to the
  full app.

### Fixed
- **Deleting a tag used by an Auto rule or a tag group failed.** It's now
  taken off those first, like it already was from transactions.
- **Editing a lend/borrow entry dropped the tags on its transaction.** They
  now stay.
- **Statement PDFs now include transaction notes** (#152). The account and
  combined statements get a **Note** column whenever the period has notes
  to show. A lending entry's automatic "Gave to …" isn't repeated there.
- **Backups now carry loans' terms, groups, transaction templates and
  category templates.** They were left out — a phone move lost them, and
  restoring onto a phone that had groups (or a quick-add account) failed.
  **Clear all data** works on such a phone too.
- **People couldn't be picked on a mode** made before the last beta (and
  a Trip's module chips didn't toggle) — the editor now always lets you.
- **Paying a planned cost** from the page of a mode that isn't ON now puts
  the payment in that mode.
- **A person added while a mode is ON** joins the mode's people, so the
  mode's Persons tab shows them straight away.
- **A transfer asked "Take … from which category?" outside Pro** (#172).
  That prompt belongs to Ready to Assign, so it now only appears in Pro with
  Ready to Assign on. Thanks to @Muthuraj5107220 for the fix (#174).

## [1.6.4] — 2026-10-10

### Added
- **XPENC on iPhone (first iOS build).** Installed with SideStore or AltStore
  — add `https://xpenc.in/ios/source.json`, or open the `.ipa` from a release.
  Same app, same backups: a backup made on Android restores on iPhone and
  the other way round. Not on iPhone yet: home screen widgets, sharing into
  XPENC, reading payment screenshots and blocking screenshots. On iPhone,
  backups are kept inside the app, so deleting it deletes them — share one
  to Files or iCloud Drive to keep a copy.
- **Glass theme — Liquid Glass, like iPhone.** Built the way iOS builds
  it, in two layers. Content sits on frosted cards over a soft, airy
  wallpaper. Controls float above it in clear, lensed glass that bends
  what's beneath at its edges (real refraction on devices with the Impeller
  renderer, blur elsewhere). That covers:
  - a floating tab bar with a liquid droplet that slides to the selected
    tab, and the ➕ as its own glass button;
  - large titles under glass toolbar buttons, with actions grouped into one
    glass capsule and glass back buttons;
  - floating, inset sheets with a grabber, and dialogs over a frosted page;
  - iOS controls: capsule buttons, the green switch, circular checkboxes,
    grey disclosure chevrons and SF-Symbols-style icons throughout;
  - iOS motion: slide-in pages with edge swipe-back, rubber-band scrolling,
    no ripple, and buttons that dip and spring back under your finger;
  - Inter, the closest open typeface to SF Pro, with iOS-style tracking.
- **Glass backgrounds** — under Settings → General → Theme, Glass gets a
  Background row: Aurora, White, Black, Ocean, Sunset or Nebula. Controls
  are near-clear glass, so what's behind stays vivid; dark backgrounds
  (Black, Ocean, Nebula) switch the whole theme to dark glass, smoky over
  colour so text and amounts stay readable.
- **Glass quick actions** — hold the ➕ and up to eight actions spring out
  of it onto two arcs in the corner, within reach of the same thumb. Slide
  onto one (it lifts, magnifies and names itself) and let go: the bubble
  flies back into the ➕, and the ➕ swells into the page — then shrinks
  back into the ➕ when you go back. Slide back onto the ➕, now an ✕, to
  cancel.
- **Glass top bar** — the tabs' top bar is a floating Liquid Glass capsule
  like the tab bar, and every tab scrolls under it all the way to the top
  of the screen. The large title rides up with the content and hands over
  to a small title in the bar, the capsule stretching across to take it;
  pull down at the top and the large title swells a little, as on iPhone.
- **Glass, refined** — the big title now *flies into* the top bar as you
  scroll: one title, shrinking as it rides up and landing inside the glass
  capsule, which follows on a spring like liquid. Dashboard's month button
  turns the tab bar itself into the month picker ("‹ year ›" and the
  months grow out of it, then fold back). Persons' Individual / Group is a
  glass switch with a sliding droplet; Transactions' filters float as glass
  chips with no band behind them. Glass is now black only, and choosing it
  switches the tab bar to icons only.
- **Person photos** — people's contact photos (or initials) now show on
  their transactions and in Dashboard's People section.
- **Persons under Glass** — the Individual / Group switch sits right under
  the top bar (the title stays small in the bar, no gap), and both lists
  scroll up behind the bar and the switch, frosted. New group now rides
  above the tab bar — it was hidden under the ➕, which took the tap.
- **Hidden amounts, frosted** — under Glass, the eye button turns every
  amount into frosted glass, blurred past reading. What's frosted is a
  fixed stand-in, never the real digits, so nothing can be read back.
- **Fixed:** a tab kept in the background reflowing (say Dashboard, as its
  data loaded) could pull the showing tab's title back out of the bar.
- **Sheets grow out of the tab bar** — under Glass, every sheet (filters,
  the ➕'s template choice, pickers…) is the tab bar transforming, the same
  way the month picker is: the bar's capsule grows up into the sheet on a
  spring, its clear glass thickening into frost, the tabs dissolving and
  the ➕ sliding away, and it folds back into the bar when you close it.
  Drag a sheet down to close it. Sheets now always sit above the tab bar —
  some used to slide up underneath it.
- **More's pages open from the tab bar** — tap anything in More and the tab
  bar transforms into that page the same way: it grows up and out to the
  whole screen, the page forming inside it, and folds back into the bar
  when you go back. (In Classic and Noir the page rises out of the bottom
  bar.)
- **Search in the top bar** — under Glass, Search on Transactions turns
  the top bar itself into the search field, in the title's place, and the
  keyboard comes straight up.
- **Glass takes the light** — the tab bar, the top bar and the filter
  chips now take their light from what's behind them, the way real glass
  does: scroll something colourful under the bar and its edge glows with
  that colour, with a faint cast through the glass and a soft highlight
  where the curve meets the light. Over plain black it stays clear; the ➕
  lights the near end of the tab bar blue.
- **Smoother Glass, up to your screen's full refresh rate** — XPENC now
  asks Android for the display's fastest mode (90/120 Hz where the phone
  has it; battery saver can still cap it). Glass does far less GPU work per
  frame: the wallpaper is drawn once and reused, only the tab bar and
  headers read what's behind them, and card glows are cheap analytic
  blurs. Motion is calmer, with no rubbery overshoot: the tab droplet
  glides and stretches like liquid, tab switches fade softly, dialogs pop
  in like iOS alerts, and sheets rise on a longer, gentler curve.
- **The top bar follows the tab** — under Glass, switching tabs resizes the
  top bar's capsule on a spring to the new tab's buttons (the old ones
  dissolving, the new ones swelling in) instead of jumping, and the title
  glides to its new place.
- **Pages grow out of the top bar** — under Glass, Settled, Archived,
  Review Inbox and About open as the top bar's capsule growing down into
  the page, and fold back into it on Back.
- **New group grows out of its button** — under Glass, the New group
  button swells into the dialog and shrinks back into it when it closes.
- **Calmer page transitions** — More's pages now open and close on a
  softer, slower spring, so you can see the bar become the page.
- **Filter chips on frosted glass** — under Glass, the Transactions filter
  chips sit on a frosted band, so the rows passing behind blur instead of
  reading through, and the chosen chip lights the band with its colour.
- **Contact photos light their card** — under Glass, a person's photo
  casts a soft glow of its own colour onto the card around it.
- **Total money opens Customize dashboard** — tap the figure or its graph
  on the Dashboard to choose which accounts count toward it.
- **Shortcuts to related pages** — every module has a row of shortcuts to
  the pages that go with it: Accounts → Currency, Account reports, Goals &
  Loans; Budgets → Categories, Auto, Stats, Budget cycle; Transactions →
  Categories, Tags, Payees, Import CSV, Download data; plus Payees, Stats,
  Auto, Account Reports, Tags, Categories, Calendar and Goals & Loans.
- **Light / Dark / System is now its own choice** under Settings → General →
  Theme, separate from the theme itself. Classic and Noir come in both.
- **Hide a transaction from screenshots (NCT)** (#143) — a "Hide from
  screenshots" switch on Add/Edit and on the transaction's own page. An NCT
  transaction shows as a frosted "Hidden · hold to view" row everywhere it's
  listed (Transactions, Dashboard, accounts, calendar, budgets, payees,
  people, Stats), so a screenshot or screen recording catches only the
  frost. Hold the row to see it; while you hold it, and while its own page
  or editor is open, screenshots and recordings are blocked. Android can't
  blur part of a screenshot after the fact, so the transaction is simply
  never on screen in the clear unless you're looking at it. Off by default;
  schema v79 adds one column, with no data migration.
- **Customize dashboard** — Settings → General → Customize dashboard now
  lists every Dashboard widget: drag to reorder, − to take one off, + to
  add one, and Reset to default. Six new widgets, off until you add them:
  Cash flow (six months of income against expense), Savings goals, Loans,
  Shortcuts (your Quick Actions), Groups and Shopping lists. A Customize
  dashboard link now ends the Dashboard. Schema v78 stores the layout.
- **Past months on the Dashboard** — pick a past month in the month pill and
  the whole Dashboard reports it as it closed: Total money shows that
  month's closing balance with its opening balance beneath, account
  balances and who owed whom are as of its last day, Recent lists that
  month's transactions, and every graph ends at it. Upcoming and Ready to
  Assign, which only describe today, step aside.
- **Share as a PDF or an image** — Share on a transaction (its page, or
  hold it in Transactions), a person or a group now asks which you want.
  The PDF is a proper document with real currency symbols: a transaction
  is a receipt with every detail and its attached receipt photo; a
  person's statement has an opening balance, every entry with the running
  balance after it, and today's balance; a group's lists each expense with
  who paid, how it was split and your share, then who owes whom. The image
  is a styled card, dark or light, previewed before you share it and saved
  1080 px wide: a receipt for a transaction, the balance and latest entries
  for a person, the total spent and who owes whom for a group (All time,
  This month or Last month). With your name set (Settings → Persons → My
  UPI ID → Your name), a statement reads "Ram owes Yash" rather than "Ram
  owes you", since it's sent to Ram. Fully offline; Inter (~105 KB) is
  bundled for the PDFs.
- **Choose your country on first run** — onboarding's new "Where do you
  live?" page (flags, A–Z, search, and a preview of how amounts will look)
  sets the currency on purpose instead of quietly defaulting to the rupee.
  The phone's region pre-selects a guess. Restoring a backup skips it,
  since the backup carries its own currency. Eight more currencies:
  Bhutanese Ngultrum, Maldivian Rufiyaa, Ethiopian Birr, Tanzanian
  Shilling, Rwandan Franc, Zambian Kwacha, and the West and Central African
  CFA francs.
- **Your own emoji as a category icon** — in a category's icon picker, the
  new Emoji section's ➕ opens your keyboard: type any emoji and it becomes
  that category's icon everywhere it shows (transactions, budgets, filters,
  shared receipts). Emoji you've used before sit beside it, one tap away.
  A transaction's own icon still wins over its category's. No data
  migration; an older version shows a plain circle for these categories.

### Changed
- **Themes are now Classic, Noir and Glass.** Classic (monochrome) is the
  default. Bold is renamed **Noir**, gains a light version, and is bolder
  throughout: heavier text everywhere and thicker card, chip and input
  outlines. Colourful, Midnight and Cove are retired. Anyone using them moves
  to Classic, and a forced light or dark choice is kept. No data migration.
- **Person and group statements are the new PDF**, and the period picker
  offers "All time" for them.
- **Hold menus open above the tab bar** — on Persons, Groups and
  Transactions, the hold menu opens over the bottom nav and can be dragged
  taller, so its last option is never hidden behind it. Transactions' hold
  menu gains Share.

### Fixed
- **➕ with templates did nothing under Glass** — once a template was saved,
  ➕ opens a "start from scratch or a template" sheet; under Glass, picking
  either option closed the sheet and went nowhere, because the ➕ leaves the
  tab bar while a sheet is up and the pick was dropped with it.

## [1.6.3] — 2026-09-30

### Added
- **People as payees** — the payee picker (now a full sheet sized above the
  keyboard) lists People and past payees, plus "New person" / "New payee"
  from contacts. An expense or income paid to a person shows on their page
  under a small "As payee" list and never counts toward owe/due. In the
  Payees hub, people get their photo and a person badge; a plain payee has
  "Connect to person" (and a linked one "Disconnect").
- **Calculators (Beta)** — a new More → Calculators group: FD & RD
  (FD compounding choice, RD compounded quarterly), Loan EMI (reuses the
  loan module's amortization, year-wise schedule, prepayment savings),
  SIP & Lumpsum (yearly step-up), PPF (year-end balances, ₹1.5L cap
  warning), GST (add/remove, CGST/SGST/IGST) and Income Tax with a country
  picker — India (FY 2025-26, new vs old regime, 87A marginal relief,
  surcharge relief), United States (2025 federal + FICA), United Kingdom
  (2025/26 income tax + NI) and Germany (2025 §32a tariff + Soli).
- "Review on Google Play" in About; Google Play badge in the README.
- **Correct a balance** — the pencil next to an account's balance now
  records the gap between what XPENC shows and what the account really
  holds as one `Correction` transaction (new `correctionIn` /
  `correctionOut` types, no schema change). History is left alone; a
  correction is never income or expense, can only be deleted (which
  restores the old balance), works on loans, cards and goals, and each one
  in the last 30 days takes a quarter off the XPENC Score's Tracking habit.
  Replaces the old opening-balance edit.
- **Account Reports hub** — total money with its change since last month,
  money in / out / moved / most-used for any month or year, and seven
  modules: Balances, Activity, Balance history (any account, 6 months to 2
  years), Transfers, Payment methods, Cards & pay later, Account health
  (below zero, under minimum, idle 90+ days).
- **Who owes whom** for groups — per-member net balance, a fewest-payments
  settle-up plan and every pairwise debt; group tag on group transactions.
- Payee on a loan's Auto rule, set on each EMI's interest leg.
- **Quick actions ring** — holding ➕ opens a ring of 8 configurable
  shortcuts (✕ in the centre cancels), picked by sliding toward one. Slots
  take any module, calculator, Add expense/income or a transaction
  template; set up in Settings ▸ Quick Actions. Old 3-slot setups carry over.
- **Settled** for persons and groups — at zero balance XPENC asks Move to
  Settled / Archive / Keep here instead of silently archiving (schema v77).
  Settled rows move back on their own once they owe again; they live on
  their own screen from the ✓ in the Persons top bar.
- **Delete a person or group** with history — entries and group expenses
  are deleted through the normal paths, so the money they moved is
  reversed. Delete lives in the hold sheet and on the detail pages.

### Changed
- Date pickers for Auto rules, budgets, calendar and statements go back to
  2000 (were 2020); a loan's first auto-payment can start on its repayment
  start date, and a backdated rule posts its missed payments on save.
- Past-year dates in history headers show the year.
- The transaction detail's "Added" row is gone — one date per transaction.
- A loan payment card labels its legs Interest / Principal to <loan>.
- Persons top bar shows Settled in place of Review Inbox.

### Fixed
- An auto-posted EMI's interest leg could be saved with no category when
  the loan had none; it now falls back to the rule's category, then EMI.
- Loans showed a phantom "You're saving" of one EMI once the month's due
  day had passed (elapsed EMIs were counted one short).
- The loan form's amount keypad stayed open alongside the system keyboard
  when moving to the rate or tenure field.
- The last item of lists could sit under the system navigation bar and be
  impossible to tap (#137).
- Adding a contact who's already in People (same phone, else same name)
  created a duplicate person; it now reuses the existing one (and brings
  them back from the archive).
- Recording a repayment counted as income failed with "Only a person
  movement names a person."
- **Updating from 1.5.1 or older no longer fails with "Couldn't open your
  data"** ("no such column: month_of_year") — hit by F-Droid users jumping
  straight to 1.6.2 (#145). Nothing was lost: the failed upgrade left the
  old data untouched, and this version upgrades it cleanly.
- "Restore my data" after a reinstall no longer fails with "That backup no
  longer exists on this device" — it now reads the backup the folder picker
  found, not only ones this install saved itself (#145).

## [1.6.2] — 2026-09-26

First release on Google Play production.

### Added
- **Settings › Permissions** — notifications, camera and contacts with
  live status and a switch each. Turning one on shows Android's dialog;
  turning one off (or allowing one Android has blocked) opens system
  settings, since Android doesn't let an app revoke its own grants. Also
  lists install-time grants and what XPENC never requests (internet, SMS,
  location, microphone, phone).
- **Google Play and Share in About** — a Google Play button (Play Store app,
  web listing as fallback), "Share XPENC" sends the Play Store link through
  the system share sheet, and "Latest release" offers Google Play or F-Droid
  instead of the GitHub releases page.
- **XPENC Score** — a 0–100 money-management score on the Stats tab, from
  seven weighted rules: savings rate (25), debt load (20), repayment
  discipline (15), emergency fund (15), living within means (10), budget
  discipline (10) and tracking habit (5). Rules with nothing to judge are
  dropped and the rest rescaled; no score below 5 income/expense entries in
  90 days. A breakdown screen shows each rule's points, the top tips and
  the rules themselves.
- **Stats hub** — Stats is split into nine modules (Cash flow, Spending,
  Income, Net worth, Loans & debt, People, Savings & goals, Budgets,
  Recurring), each a tile with a live headline that opens its own screen.
  The previous single-page content lives on under Spending.
- **Contacts for people** — add a person, link a contact to an existing
  person, or add group members straight from the phone's contacts (phone
  and photo when contacts access is allowed, name only otherwise).
- **Auto-pay EMI when creating a loan** — once a loan has a monthly EMI
  (typed, or derived from its rate and tenure), the new-loan sheet offers
  "Auto-pay EMI": pick the paying account and the first payment date and a
  monthly G&L Auto rule is created together with the loan. The first date
  defaults to the next EMI day after today, since an Auto rule backfills
  every missed date.
- **Loan insights** — a rate-based loan's screen now shows what interest
  adds on top of the amount borrowed, the remaining balance month by month
  or the principal/interest split year by year, and a prepayment simulator
  (extra per month → new debt-free date, interest saved, months saved).
- **Goals & Loans ↔ Auto** — goal and loan screens list the Auto rules
  paying into them and can set one up in place, pre-filled with the EMI or
  with the monthly amount that reaches a goal by its target date. An Auto
  rule's goal/loan row opens that goal or loan, and picking a loan in the
  Auto sheet fills in its EMI.
- **Dashboard month picker** — a month button in the Dashboard's top bar
  opens a themed month grid (with "This month"); it replaces the ‹ › arrows
  on the income/expense card.
- **Lock screen shortcuts** (#138) — Settings › Quick Actions › Lock screen
  shortcuts adds a screenshot-blocking toggle to the lock screen. Turning
  blocking on applies immediately, before the PIN is typed; turning it off
  only takes effect after a successful unlock. Schema v76.

### Changed
- **Adding an archived person to a group** brings them back to the active
  list; re-saving a group leaves already-member archived people archived.
- **Groups show only their own split** — a group's member amounts and
  total now come from that group's expenses alone, not each member's whole
  person balance. The Individual tab still shows each person's full total.
  A repayment recorded on the person settles their group shares first
  (oldest group first), and only ever settles what was already owed on its
  date. A group auto-archives once every member's amount in it is zero.
- **Dashboard Loan tab** — now totals loans from the Loans module,
  pay-later accounts and what you owe people, with a breakdown under the
  figure. It previously summed pay-later accounts only.

### Fixed
- **Auto EMI rules no longer overpay a finished loan** — the final
  occurrence is trimmed to the outstanding balance and the rule pauses
  itself once the loan is paid off.
- **Settings pages and transaction details scroll to the bottom** (#137) —
  the last items no longer sit under the system navigation bar.
- **Long category names in a split transaction** now wrap inside the card
  instead of running past its edge (#137).

## [1.6.1] — 2026-09-24

### Added
- **Yearly Auto rules** — a recurring rule can now be set to fire once a
  year instead of just daily/weekly/2 weeks/monthly, for things like annual
  insurance premiums or subscriptions. Anchored to both the target month and
  day, so Feb 29 snaps to Feb 28 on a non-leap year and returns to Feb 29
  the next leap year instead of drifting.
- **Per-account minimum balance** — set an optional floor (e.g. a bank's
  minimum-balance requirement) from an account's menu. Purely informational:
  Account Detail flags it when the balance drops below it, and Add
  Transaction warns before an expense/transfer would take it there, but
  nothing is ever blocked.
- **Split loan payments into interest and principal** — a loan payment can
  now record the real interest portion of an EMI as a separate expense, so
  only the actual principal reduces what the loan shows as outstanding.
  Leaving interest blank behaves exactly like a plain payment did before.
- **Rate-based loan tracking** — a loan can now declare an annual interest
  rate, tenure and start date, so it shows total interest payable, total
  payable, interest paid so far, the next payment's interest/principal
  split, and how much prepaying early or extra has saved (in money and
  months). The manual payment sheet auto-suggests each payment's interest
  from the rate (still editable to match a bank statement), and a recurring
  EMI rule auto-pays with the same split, recomputed fresh every month as
  the outstanding balance shrinks. A loan with no rate keeps behaving
  exactly as before.
- **Loan payment date/time, and a prepayment breakdown** — the payment
  sheet now has its own date/time picker instead of always posting "now",
  for backdating a loan's older history. When a payment exceeds the
  cycle's scheduled EMI, the sheet also breaks the extra out separately
  ("₹X scheduled + ₹Y extra") instead of folding it silently into
  principal.
- **Community links in About** — Instagram, WhatsApp Channel, Reddit and the
  public testimonial/feedback page are now linked from the About screen.
- **Guide** — a new hub (More → Guide) explaining every module and feature
  in the app: what it does, how to use it, and where to find it, plus a
  dedicated explanation of the Basic/Medium/Pro app modes and what each
  tier unlocks.

### Fixed
- A loan account can no longer be picked as the funding source for a
  savings goal's Add funds/Withdraw.
- A loan payment's interest/principal split showed "Change also went
  elsewhere" on its transaction detail screen — wording meant for a cash
  purchase's change, not a loan. Now labelled "Loan payment" instead.

## [1.6.0] — 2026-09-16

### Added
- **Multi-currency accounts** — an account can now be opened in any
  supported currency, locked in once its first transaction posts. Balances,
  transaction/account detail, statements and PDFs all render in that
  account's own currency; Net Worth converts every foreign-currency account
  into the home currency at the live rate. Settings → Currency manages
  exchange rates, and a transfer between two differently-currencied accounts
  shows a live conversion preview and credits the destination in its own
  currency.
- **Foreign-currency annotation for transactions & auto rules** (#85) — for
  a home-currency account, a transaction or recurring rule can optionally
  record what it really cost in another currency (e.g. "$9.99" for a
  subscription charged as ₹830), with the rate implied and shown live. Only
  the home-currency amount ever moves balances, net worth, envelope pooling
  or budgets — this is a lighter-weight annotation, distinct from giving an
  entire account its own currency above.
- **Guided first-run tour** — onboarding now asks upfront whether you're new
  to XPENC or already know it. New: a short skippable tour covering Normal
  vs. Envelope account mode, accounts, Persons & Groups, Auto/Goals/Loans,
  and Payees/Budgets/Security. Already-know-it: straight to an explicit
  restore-from-backup screen instead. Neither path collects any data
  upfront anymore — currency, opening balances and accounts are all left to
  their normal in-app flows once you land on the dashboard.
- **Edit an account's opening balance directly** — a pencil icon on Account
  Detail lets you correct an account's opening balance on the spot, instead
  of faking an income transaction to fix a balance you forgot to seed at
  creation.
- **Standings in Stats** (#95) — a ranked list view of top transactions or
  top categories for the current period, high-to-low by default with a
  toggle to reverse it. Both Stats category views (the donut legend and
  Standings) now also show each category's share of total spend and link
  straight into its Budget Detail screen.
- **Category templates** (#101) — save your current category/sub-category
  structure as a named template from Categories → the new templates icon,
  and switch between saved templates any time. Switching never touches a
  transaction: categories the target template doesn't have are archived
  (same as a manual archive — their transactions keep them), categories it
  does have are created or relabelled in place, and switching back later
  reactivates the same categories rather than duplicating them.
- **Bigger, searchable icon set** (#102) — category/account icons grow from
  28 to 76 (food & drink, shopping, transport, home, health, entertainment,
  work/tech, travel, family, finance), picked from a shared search sheet
  with a "Frequently used" row, replacing the old inline icon grids in both
  the category editor and Add Account.
- **Auto rules: Goals & Loans (G&L)** — a recurring rule's Expense/Income
  toggle now has a third option, G&L: on schedule, it posts a transfer into
  a goal or a payment toward a loan instead of a category-tagged
  income/expense — funding a savings goal or paying down a loan
  automatically, the same way a bill or subscription already posts itself.
- **Turn a transaction into a recurring payment** (#129) — "Make recurring"
  on a transaction's detail app bar opens the auto rule sheet pre-filled
  with its amount, account, category, payee, note and tags.
- **Transaction templates** (#125) — "Create template from this
  transaction" snapshots a transaction's details into a named, reusable
  template. Once at least one exists, the + button offers a choice between
  starting from scratch or picking a template, which prefills a new
  transaction the same way duplicating one already does.
- **Duplicate a transaction** (#92) — long-press a transaction in the list
  (or tap the new icon on its detail screen) for Duplicate / Edit / Delete
  quick actions. Duplicate prefills a new transaction from the source —
  account, category, amount, note, payee, tags — but resets the date to
  today and never copies its receipt, so it's clearly a new, separate entry
  rather than a change to the original.
- **Adjust the exact time of a transaction** (#124) — the Date card always
  shows a transaction's exact time now, with its own clock icon to change
  just the time without opening the date picker.
- **Filter transactions by ISO week** (#121) — a "Week" toggle next to
  Custom range steps through standard Monday–Sunday ISO weeks (e.g. "Week
  37, 2026 · 7–13 Sep") instead of requiring a manual date range.
- **Custom budget cycle start day** — Settings → Budgeting → "Budget cycle
  start day" lets Dashboard, Budgets and Stats treat any day 1–28 as the
  start of a "month," so a payday-anchored cycle (e.g. 15th-to-14th) doesn't
  reset mid-paycheck. Defaults to the 1st, so nothing changes unless set.
- **Tag groups** (#92) — a named bundle of tags (e.g. "Work trip" = Travel +
  Meals + Client), managed from Tags → the new group icon. Picking a group
  from the tag picker selects every tag in it at once, instead of hunting
  each one down individually every time the same combination gets used.
- **More screen layout** (Settings → More screen layout) — the More hub can
  render as the original one-column list or as two-per-row cards. Defaults
  to list, so existing users see no change.
- **Share a person or group ledger as a PDF statement** (#128) — the same
  period-picker-and-share flow accounts already had, now on Person and
  Group detail too: a lend/borrow ledger PDF for a person, a shared-expense
  history PDF for a group.
- **Pay without internet — *99# (Beta)** — Settings → Payment Support → UPI
  gets a sub-toggle for offline USSD payment via *99#. A Persons-tab FAB
  collects a UPI ID/phone number, copies it, and dials *99# (no
  CALL_PHONE permission needed); logging the payment afterward hands off to
  a plain expense entry rather than touching the Persons ledger, since it's
  usually a merchant, not a contact.
- **Persons/Groups polish** — Individual and Group tabs sort by balance
  magnitude (dues/owes on top); a person auto-archives once their balance
  settles to exactly zero (cascading to fully-settled groups); Add Person
  can pull a name straight from the native contact picker; and Add Person
  now opens the same sheet as Edit, so payment IDs can be filled in upfront.
- **Pre-select the last-used account on a new transaction** — a brand-new
  transaction now defaults "Paid via" to whichever account the most recent
  transaction used, still freely changeable before saving.
- **Keep-last-X backup retention & batch delete** (#131) — an alternative,
  count-based automatic-backup retention mode (alongside the existing
  time-based one): once there are more backups than the configured count,
  the oldest is deleted automatically. The backup list also gained
  batch-select (long-press to start, tap to add more) to delete several
  backups at once.
- **Event-triggered automatic backups** (#132) — a new "On change" schedule
  backs up after any ledger add/edit/delete instead of a fixed interval,
  coalesced by a configurable cooldown so several changes made quickly still
  count as one backup. Works alongside the existing keep-last-X / keep-for-N
  retention above.
- **Add Person: import phone and photo from contacts** — "Pick from
  contacts" now also imports the picked contact's phone number and photo
  (requesting contacts access only at that moment); declining still fills in
  the name as before. Imported photos show up in place of initials on the
  Persons list, Archived list and Person Detail.
- **Take a photo for a receipt** — the receipt attach button can now open
  the camera directly, alongside the existing gallery/file attach.
- **Per-transaction custom icon/emoji** — pick an icon or type an emoji for
  an individual transaction, independent of its category; it now renders
  everywhere that transaction appears (Account/Payee/Transaction detail, the
  transaction link picker, the Transactions list, Calendar, Dashboard, and
  Loan/Goal detail).
- **Auto rule detail screen** — a rule in Auto (or Archived Auto) now opens
  a full detail screen, matching the Account/Person/Loan/Goal detail
  pattern, instead of jumping straight into the edit sheet.

### Changed
- **Ready to Assign replaces the Budgets/Envelope mode switch** (#100, #48)
  — Budget (the per-category ceiling) is now always on for everyone,
  instead of being one of two mutually-exclusive systems. Ready to Assign
  becomes a single on/off layer on top (Settings → Budgeting): turning it on
  auto-enrolls every account into a shared pool (a new account joins
  automatically too), and it turns itself back off the moment the pool
  would otherwise go empty, with a non-blocking notice rather than a block.
  The shared Ready to Assign figure and every category's envelope balance
  now genuinely pool across every enrolled account instead of siloing per
  account (#48); the assign/unassign sheet gains an account picker once
  more than one account shares the pool. Budgets, the Ready to Assign
  screen and the dashboard's donut chart show a green/amber/red
  funded/underfunded/overspent indicator once it's on.
- **Unlock methods are now independent on/off toggles** (Settings →
  Security) instead of picking exactly one. Turn on PIN, master password
  and/or the authenticator app in any combination — any one of them unlocks
  the app (OR, not AND) — and switch between whichever are turned on from
  "Try another method" on the lock screen. Replaces the old single-choice
  picker and the "PIN + Authenticator" two-factor combo: an install that
  had that combo active now has both toggles on, so either credential alone
  unlocks it going forward.

### Fixed
- **"Try another method" threw silently on the lock screen** (#127) — the
  lock screen had no Navigator ancestor of its own, so opening the method
  picker crashed with no visible feedback; only reproduced with 2+ unlock
  methods enabled.
- **A pure hours-only automatic backup interval couldn't be saved** (#123)
  — the custom-interval Days field forced a stored 0 to redisplay as 1, so
  a genuine "every 12 hours" setting silently became "every 1 day 12
  hours" the next time the sheet was opened.
- **Upgrading from an old install could crash on open** — two separate
  migration bugs, both found on real devices: a settings migration step
  below schema v62 could read a column added even later and crash on a
  null check, and RecurringRules could throw "no such column" migrating
  from before schema v55. Both are fixed with regression tests covering the
  exact device states that triggered them.
- **A dialog closing right after typing could crash** — New group and three
  other short-lived-controller dialogs disposed their `TextEditingController`
  the instant Cancel/Save was tapped, which could race the dialog's own
  closing animation.
- **Privacy policy contact email** — corrected to the address actually
  monitored, and the effective date bumped to match.

## [1.5.1] — 2026-09-01

### Added
- **Auto rules: promotions** (#82) — "Add a promotion" on a rule's add/edit
  sheet: a discounted per-occurrence price plus how many occurrences it
  covers (e.g. "€2.49 for the next 3 months" instead of the usual €4.99).
  Posts at the promo price automatically for that many occurrences, then
  reverts to the usual amount on its own — no need to come back and edit
  the rule once it ends. The Auto list and the Calendar's due-rule card
  both show the promo price and how many occurrences are left while one is
  running.
- **Auto rules: Notes field** (#84) — a rule's add/edit sheet now has an
  optional Notes field, same as Budgets and Goals, for jotting down why the
  rule exists or anything else worth remembering. Purely informational; it's
  never copied onto the transactions the rule posts.
- **Persons: PayPal, Venmo, Cash App and Revolut (Beta)** — the Pay/Request
  buttons on a person's page aren't UPI-only anymore. Add PayPal.me, Venmo,
  Cash App or Revolut.me IDs for a person (Edit person) and your own (Settings
  → Persons) to pay or request through any of them, the same way UPI already
  worked — each opens that app's own payment link, pre-filled with the
  outstanding amount.
- **Settings → Payment Support** — a switch per payment method (UPI, PayPal,
  Venmo, Cash App, Revolut) to turn off whichever ones don't apply where you
  are. Turning one off removes its button from every person's page and its
  fields from Settings and Edit person, instead of leaving a permanently
  disabled button around; any ID already saved for it is kept, so switching
  it back on later restores it.
- **Lock screen style** (#81) — Settings → Security → Lock screen style now
  offers three PIN pad looks: Classic (plain digits, XPENC's original look),
  Big numpad (large filled buttons, easier to hit and read), and Scrambled
  numpad (same big buttons, but the digits land in a random order on every
  attempt, so someone watching your finger can't learn your PIN from its
  shape). Applies to both the lock screen and the set/change-PIN screen.
- **Auto rules: Pay now** (#86) — long-press a rule on the Auto list for a
  "Pay now" option, which posts its next occurrence today instead of
  waiting for the due date — useful when a bill gets paid early and you
  want the balance to reflect it right away. Posts exactly that one
  occurrence, dated today; the rule's schedule keeps its original anchor
  (a rule due on the 5th stays due on the 5th next time), so it isn't
  double-posted when the real due date arrives.
- **This Month home-screen widget** — income and expense totals for the
  current calendar month, side by side, alongside the existing Balance,
  Budgets and Quick Add widgets. Add it from Settings → Widgets.
- **Rename an account** (#88) — long-press an account for a "Rename" option,
  next to Archive and Remove. Previously the name could only ever be set
  once, at creation.
- **Screenshot reminder** (#90) — Settings → Security → "Remind when
  screenshots are allowed" (off by default) shows a small tag in the
  corner whenever "Block screenshots" is off, so it's harder to forget it's
  still off after taking a screenshot on purpose. Opt-in on purpose:
  leaving screenshot-blocking off can be a deliberate choice, not an
  oversight, and this never nags anyone who didn't ask for the reminder.
- **Credit card statement & due-date tracker** (#91) — a credit card's own
  page can now track its billing cycle: set the statement close day and
  payment due day, and it shows the current statement period, the next due
  date and how many days are left, plus a reminder notification before the
  due date. Entirely opt-in per card; turning it off only forgets the
  cycle, never touches the card itself.
- **CSV import: Category column** (#96) — the bank-statement importer can
  now map an optional Category column alongside date/note/amount. Text is
  matched case-insensitively against your existing categories (scoped to
  expense or income by the row's amount sign); anything that doesn't match
  is created automatically and reused for repeats in the same file.

### Changed
- **Dashboard: "Investment" tab renamed to "Savings"** (#79) — the hero
  card's tab tracking goal-account balances (money set aside for something,
  e.g. a dentist fund) was labelled "Investment", which implies capital at
  risk of losing value. It's savings, not an investment, so the tab (and
  its sparkline) is now called "Savings".

### Fixed
- **Tags on a transfer's detail page** (#83) — tags could already be picked
  for a transfer from the add/edit screen, but its detail page hid the Tags
  row entirely once there were none, with no way to add any from there. It
  now always shows, for every transaction type, and tapping it opens the
  same tag picker to add or change them on the spot.
- **A 0-amount income/expense couldn't be saved anywhere** (#87) — both
  Add/Edit Transaction and an auto rule's promo-amount field rejected an
  amount of 0, even though a free item, a discount that fully covers the
  price, or a free trial period (e.g. a service free for the first N
  months, then billed normally) is a legitimate ₹0 income/expense, not an
  error. Both now accept it — a free promo occurrence posts a real ₹0
  transaction, visible and taggable like any other, before switching back
  to the usual price on schedule. A transfer of ₹0 still isn't allowed:
  unlike income/expense, no money actually moving has no real meaning.
- **A dialog closing right after typing could crash** — the "My UPI ID",
  "My PayPal.me ID"/Venmo/Cash App/Revolut and account-rename dialogs
  disposed their text field's controller the instant Save was tapped, which
  could race the dialog's own closing animation and crash mid-close. Each
  now owns its controller properly, tied to the dialog's real lifetime.
- **Dashboard Upcoming strip ignored an active promo** (#94) — it always
  quoted a recurring rule's usual amount, even during a promotion (#82),
  so a rule due at ₹0 for its first occurrence still showed its normal
  price there while the Auto tab correctly showed ₹0. Both now agree.

## [1.5.0] — 2026-08-27

### Added
- **Persons: Group expense splitting** — a new Group tab alongside Individual:
  create a group from existing Persons and log a shared expense split
  equally, by percentage, or by manual amount. Whoever paid — you or a
  group member — the split is computed and enacted through the same
  ledger primitives an individual entry already uses, so every affected
  person's balance stays correct automatically. A debt between two other
  contacts (neither you nor the payer) can't be represented by this app's
  ledger — that share is computed and shown for reference, clearly marked
  "not tracked," never silently saved.
- **Persons: Pay/Request via UPI (Beta)** — a person's page offers a "Pay"
  or "Request" button, whichever way the balance runs, pre-filled with the
  outstanding amount. One tap opens a `upi://` intent Android hands to
  whatever app is installed. Google Pay's and PhonePe's own deep-link
  schemes are tried first, falling back to the generic intent either way.
- **Edit person** — a real edit flow at last (previously only Add, Archive
  and Remove existed): UPI ID, phone number, contact and note.
- **Customizable bottom nav** (#70) — pick which two destinations sit in
  the two flexible slots next to the ➕ button, from seven choices
  (Transactions, Persons, Calendar, Budgets, Accounts, Stats, Payees).
  Dashboard and More stay pinned. Every configurable destination also
  gained its own `/more/*` route so it's reachable even when swapped out of
  both slots. Labels under each icon can be turned off.
- **Goals & Loans hub** — Savings Goals is now Goals & Loans, tracking
  money borrowed as a loan alongside goals saved toward, in one place.
- The most-funded goal automatically sorts to the top of the list; goals
  can also carry their own note.
- **Font settings** — Settings → Font: text size, boldness and font family,
  applied app-wide with a live preview.
- **Bold theme** — a near-black theme with a coral-and-gold accent and
  Sora/Manrope typography.
- **Master recovery phrase** (#74) — a 10-word backup unlock method; the
  number of wrong PIN attempts before it's required instead is configurable.
- **Customize Dashboard** — choose which accounts count toward the
  Dashboard's Net Worth figure.
- **Calendar day totals** — selecting a day shows that day's total money
  in and out (Settings → Calendar).
- **Linked transactions** (#68) — link two or more related transactions
  together, and filter the Transactions list to only linked ones with a
  new "Linked" quick-filter chip.
- **Split cash-expense change across two accounts** (#55) — an expense's
  change no longer has to land entirely in one account.
- **Interactive dashboard pie charts** — the Budgets and Spending charts
  drop their permanent legend; tap or hold a wedge to see its name and
  amount centred on the chart instead. A category over its budget gets a
  diagonal hazard-stripe pattern on its wedge, not just a thin ring.
- Redesigned Dashboard hero card, switching between metrics (Total Money,
  Net Worth) via tabs.
- **Bottom spacing** (Settings → Customize bottom nav) — a manual slider
  for phones that misreport their on-screen navigation bar's size, so it
  doesn't overlap the bottom nav bar or the PIN lock screen's keypad (#78).
- **What's New** (More hub) — see what shipped in the current version,
  with where to find it and what it does.
- **Hold-➕ quick-access menu** (Beta, opt-in) — Settings → Customize bottom
  nav → "Hold options": holding the ➕ button floats 3 quick-access
  destinations in an arc above it, from the same 7-item catalog the bottom
  nav's flexible slots use. Flick a finger toward one and release to jump
  there via its full route, so every destination's actions are available
  regardless of which two currently sit in the pinned/flex nav slots. Off by
  default; a plain tap still always opens Add Transaction.

### Changed
- A paused Auto rule moves to an Archived list instead of cluttering the
  active one (#61), the same pattern Accounts and Persons already use.

### Fixed
- The PIN lock screen's keypad could render clipped under the system
  navigation bar on some devices, or mis-position entirely depending on an
  earlier fix's own layout approach — replaced with a scrollable,
  predictably-sized layout (#78).

## [1.4.5] — 2026-08-20

### Added
- **PIN lock timeout** — Settings → Security → "Lock after" lets XPENC wait
  before re-locking instead of always locking the instant it's backgrounded:
  Immediately, or after 1/5/10/15/30/60 minutes (#60).
- **Payee on income** — the Payee field, its autocomplete and the Payees hub
  are no longer expense-only; a salary or any other income can now name who
  paid it, e.g. an employer (#62). The Payees hub shows each payee's net
  flow (income minus expense) instead of assuming every payee is a spend.
- **Preset tags on an Auto rule** — a recurring rule can now carry its own
  set of tags, stamped automatically onto every transaction it posts (#63).

### Fixed
- About screen: the footer could sit right against the system navigation bar
  on a 3-button-nav device — the same class of bug as #14, fixed the same
  way (reading the nav bar inset explicitly) for this screen (#53).

## [1.4.4] — 2026-08-19

### Fixed
- Screenshot OCR (`flutter_tesseract_ocr`) no longer depends on a vendored
  prebuilt `tesseract4android-release.aar` binary blob — the upstream
  pub.dev package bundled it directly in `android/libs/`, which itself
  failed F-Droid's build policy the same way ML Kit did (#57). A local
  fork (`packages/flutter_tesseract_ocr_floss`) resolves the identical
  library from JitPack instead, a trusted repository under F-Droid's
  Inclusion Policy. No Dart-side or user-facing change — verified on a
  real device build that OCR still reads screenshots correctly.

## [1.4.3] — 2026-08-19

### Added
- **OCR corrections** — Settings → Message Capture → OCR corrections lets you
  test a payment-app screenshot against the real on-device OCR+parser
  pipeline, mark whether it read correctly, and optionally send the
  correction (extracted text only, never the image) to help improve parsing
  for more apps and countries over time.
- **Calendar: transfer and upcoming-event dots** — a day with a transfer now
  shows a blue dot alongside the existing income/expense ones, and any open
  reminder or active Auto rule due on a day shows a yellow dot ahead of time,
  turning red once the day arrives or it's overdue (#67).
- **Calendar → transaction detail** — tapping a transaction under a selected
  day now opens its detail screen, the same destination a tap in the
  Transactions tab already opens (#56).
- Double-tap the Transactions tab to scroll its list back to the top (#66).

### Changed
- Screenshot OCR now uses Tesseract instead of Google ML Kit — ML Kit's
  trained-model blobs are proprietary even in the bundled, no-Play-Services
  form, which blocked F-Droid distribution (#57). Fully on-device either way;
  no behavior change for existing users beyond OCR accuracy.
- Website moved to its own domain, **xpenc.in** (was `getxpenc.vercel.app`,
  which still resolves to the same site).

### Fixed
- Release builds no longer request the `INTERNET` permission — a transitive
  declaration from a plugin's Android library that 1.4.2 shipped with, even
  though nothing in XPENC's own code makes a network call (#59).

## [1.4.2] — 2026-08-13

### Added
- **Share a payment screenshot straight into XPENC** — pick XPENC from the
  Share sheet on a Paytm/Google Pay/PhonePe "payment successful" or
  "transaction details" screenshot and it's read entirely on-device (ML Kit
  text recognition, no network call) and parsed into the Review Inbox, the
  same way a shared bank SMS already is. Tuned against real screenshots from
  all three apps — a misread currency glyph glued onto the amount, a stray
  avatar-initial letter next to it, and a "transaction details" layout with
  no sent/received verb at all are all handled (#25).
- **A new theme: Cove** — an ocean-blue accent over noticeably bigger,
  softer "squircle" cards and bolder headlines, in the spirit of Samsung's
  One UI 9. Settings → Theme; every existing theme renders exactly as
  before.
- **Hide amounts, right where they're shown** — a small eye icon now sits
  next to every hero balance (the Dashboard's Total Money card, the
  Accounts screen's total, an account's own balance) instead of one
  disconnected toggle in the top bar. Tapping any one of them still masks
  every amount app-wide.

### Changed
- **The top bar is decluttered and consolidated.** Dashboard, Persons and
  More used to render their own full-size title bar directly underneath the
  persistent top bar — nearly 190dp of stacked chrome before any real
  content appeared. Their titles now live in the shared bar itself, which
  stays a standard toolbar height; every screen reached from the More hub
  (Accounts, Auto, Payees, ...) had its own oversized title bar shrunk to
  match, so the whole app now has one consistent chrome height instead of
  three different ones. Search and Filter on the Transactions tab moved
  into the same shared bar instead of sitting in a separate title row of
  their own. The redundant Calendar shortcut was dropped from the bar
  (still one tap away via More → Calendar & Reminders); Review Inbox
  stayed, since it has no other entry point at all.

### Fixed
- **F-Droid's reproducible build could fail on a drifted lock file** — our
  release and CI workflows ran a plain `flutter pub get`, which silently
  rewrites `pubspec.lock` if it's ever out of sync with `pubspec.yaml`.
  F-Droid's own build enforces strict lock-file fidelity with no such
  fallback, so a drift invisible to us here could break their build only
  after a tag was already published. All three workflows now enforce that
  same strictness themselves, so a drift fails our own CI immediately
  instead (#57).

## [1.4.1] — 2026-08-11

### Fixed
- **Database migration crash on update** — a database whose stored version
  undercounted its real (already-migrated) shape — for example, a build from
  the rolling BETA-branch APK channel that applied a step under a version
  number later reused for something else — could hit `duplicate column name`
  and never open again. Every migration step now checks whether its
  column/table already exists before touching it, so a mismatch like this is
  a no-op instead of a crash (#49, #50).
- **Couldn't edit a transaction's amount** — opening an existing transaction
  prefilled the keypad with its amount (e.g. "15.44"), which already has two
  decimal digits — the keypad's own two-decimal-place guard then rejected
  every digit tap from the moment the screen opened, so only backspace
  appeared to work. The first tap after loading now clears the stale value
  and starts fresh, same as a calculator after a result (#45).
- **Goals from a 1.3.0 → 1.4.0 upgrade could open "already funded"** — that
  migration seeded a goal's starting balance from its old linked account's
  whole balance, with nothing to explain how it got there. Goal detail's ⋮
  menu now has "Fix starting amount" to correct it directly (#44).
- **No way back in from Download Data** — that screen could export a JSON
  backup but not import one, and a file exported from it wasn't recognised
  as a "known backup" anywhere else in the app either. Download Data now has
  its own Import action, sharing the exact same restore path as the Backup
  screen.

### Added
- **Share a bank SMS straight into XPENC** — pick XPENC from the Share sheet
  on a message in your SMS/bank app and it's parsed into the Review Inbox,
  same as auto-capture — a Play-compliant way in that needs no READ_SMS
  permission at all (#26).
- **Import transactions from a bank CSV statement** — a signed Amount column
  or separate Withdrawal/Deposit columns are both auto-detected from the
  file's own headers (covers most Indian bank exports), with a mapping
  screen to check or correct before anything is imported. New entry point
  in Download Data (#17).
- **Split payment across accounts** — one purchase paid from more than one
  account (part bank, part cash, ...) posts as linked transactions sharing
  one category, with a banner on each leg's detail page pointing at the
  others so the full picture is always one tap away (#43).
- **Quick add from a notification** — an opt-in (Settings → Notifications)
  standing notification with "Add expense" / "Add income" buttons. Reply
  with an amount and it posts immediately — no need to open the app.
  Deliberately uncategorised (there's no UI for that in a reply) and posts
  to an account you choose in Settings, defaulting to your first one (#38).
- **Two new home-screen widgets** — Budgets (your top budgets, closest to
  their limit first) and Quick Add (just the "+ Expense" / "+ Income"
  shortcuts, enlarged), alongside the existing Balance widget. New
  Settings → Widgets screen to add any of them straight from the app where
  the launcher supports it.
- **Calendar "today" button** — jumps straight back to the current month
  (#46).
- **Archive inactive Auto rules** — paused rules collapse into a single "N
  paused" row instead of crowding out what's still running, with a tap to
  reveal them (#51).
- **Configurable PIN length** — Settings → Security now offers a 4, 5 or
  6-digit passcode instead of a fixed 4 (#18).
- **Subcategory spending breakdown** — Stats' "Spending by category" pie can
  now show every subcategory individually instead of only rolling up to its
  parent (#40).

## [1.4.0] — 2026-08-08

### Fixed
- **Release signing** — every GitHub release build was falling back to a
  fresh, randomly-generated debug key because no permanent release keystore
  existed. Each release was signed differently from the last, so Android
  refused to install an update over a previous version and forced an
  uninstall. From this release on, every build (beta and stable) is signed
  with the same permanent key. **One-time migration:** anyone updating from
  v1.3.0 or earlier must back up (Settings → Backup), uninstall, install
  this version, then restore — this is the last time that'll be necessary.

### Added
- **Envelope Mode** — an opt-in, per-account "every rupee has a job" budget.
  Turn it on for one account (Settings live on that account's own detail
  page) and every expense on it needs a category, whose balance is funded
  from that account's own Ready to Assign. A transfer or lending payment out
  of an envelope account that would dip into an already-claimed category
  now asks which one to draw the difference from, instead of letting the
  envelope silently keep claiming money that already left. Dashboard shows
  Ready to Assign per envelope account.
- **Budget Detail page** — tapping a category on Budgets now opens a
  dedicated page: every transaction in it this period, an Edit shortcut, and
  its own PDF statement download.
- **Combined account statement** — a new Statement action on the Accounts
  screen exports every account's transactions in one PDF, merged
  chronologically rather than grouped by account, with transfers clearly
  marked.
- **Onboarding**: a currency step up front, and first-launch auto-detection
  of an existing XPENC backup on the phone — offers to restore it (with the
  usual folder-access confirmation) before you ever fill in an account.
- **Biweekly recurring rules** — a frequency between weekly and monthly, for
  a loan repayment or anything else that lands every two weeks (#24).
- **Variable-amount recurring rules** — a rule (e.g. a salary that depends on
  hours worked) can be marked "amount varies each time": it still posts on
  schedule using the usual amount as a placeholder, but the posted
  transaction is flagged for review instead of silently trusting a guess
  (#19).
- **Screenshot blocking** — a Settings toggle that blocks screenshots and
  screen recording, and blanks the recent-apps thumbnail, via Android's
  native `FLAG_SECURE` (#15).
- **Savings Goals redesign** — a goal is now a real account, funded and
  drawn down by ordinary transfers, instead of a passive tracker that only
  read another account's balance. Counts toward net worth and stays out of
  income/expense automatically, same as every other account. Start a fresh
  goal, or turn an existing account into one; Add funds / Withdraw
  shortcuts sit right on the goal screen (#30).
- **Budget notes** — an optional note field on any budget, for context on
  what it's for or anything to remember about it (#34).
- Two more category icons: bar chart and currency exchange (#31).

### Fixed
- Every amount field that hardcoded the ₹ symbol now reads the currency you
  actually picked in Settings — it was wrong for anyone not using rupees,
  most visibly on the Persons lending/borrowing screen (#33).
- Several bottom sheets only left room for the keyboard, never the system
  navigation bar, so content could sit flush against — or behind — a
  3-button nav bar. Invisible on gesture navigation, obvious on a real
  button bar (#14).
- The calendar view now shows a plain dot per direction (income/expense)
  instead of the actual amount — reads clearer at a glance and shows
  nothing if the screen is glimpsed by someone else (#28).
- Dropped the unused `ACCESS_NETWORK_STATE` permission — a WorkManager
  default XPENC never needed, since the app makes no network calls (#27).

## [1.3.0] — 2026-08-05

Full backward compatible: the database migrates itself in place (v8 → v18,
additive columns and five new tables), so updating over an existing install
keeps every account, transaction and setting.

### Added
- **Passcode lock** — **Settings → Security**: a 4–6 digit PIN gates the app
  on open, with an optional biometric (fingerprint/face) unlock on top. A
  backup taken before a passcode existed never silently turns the lock off
  on restore — the passcode is device-local and survives a backup/restore
  untouched.
- **Home screen widget** — an Android widget showing net worth at a glance,
  updated whenever the ledger changes; tapping it opens the app.
- **Savings goals** — a new **Goals** hub for saving toward a target amount,
  with progress and a running history of contributions.
- **Tags** — free-form labels on any transaction, beyond category. A **Tags**
  shortcut sits in the Add Transaction app bar (always visible, not buried
  below the keypad) with an autocomplete drawn from tags already used.
- **Receipt attachments** — attach a photo to any transaction from the same
  always-visible app-bar shortcut. Picked through the system file picker, not
  the camera, so no new permission is needed; the image is copied into the
  app's own storage immediately.
- **Shopping lists** — shopping is now shopping *lists*: named, colour-coded
  lists instead of one flat list. Existing items migrate onto a default list
  automatically.
- **Archived Accounts / Archived Persons** — dedicated screens (**More →
  Accounts/Persons → Archived**) to review and unarchive anything archived
  earlier, instead of it just disappearing.
- **Prepaid Balance account type** — for a canteen key fob, gift card or
  transit card: money you already loaded onto it. Unlike Pay-later, it is
  **not** a liability — spending it draws down a real balance, exactly like
  Cash or Bank.
- **Durable, automatic backups** — backups now live in the public
  `Download/BACKUP XPENC` folder (via Android's MediaStore), so they survive
  the app being uninstalled — no storage permission needed. An optional
  schedule (daily / monthly / custom) runs opportunistically on app open,
  with configurable retention. "Find existing backups" recovers the on-device
  index after a reinstall with one folder-picker consent.
- **Clear all data** — **Settings → Clear all data** wipes the ledger back to
  the same defaults a new install gets (after an automatic safety backup).
  Preferences and backup history are left alone.
- **Income & Expense Report PDF** — download a period summary (category
  breakdown plus the same headline numbers Stats shows) from the Stats
  screen, alongside the existing per-account and per-budget statement PDFs.
- **Editable person ledger entries** — tap an entry on a person's ledger to
  edit it (direction, account, amount, date), instead of only delete-and-redo.
- **Budget parent/child cap** — a subcategory's budget can no longer exceed
  its parent's, in either direction (raising a child above its parent, or
  shrinking a parent below an existing child). The Budgets screen threads
  subcategories under their parent, indented with a connecting line.

### Changed
- Tags and Receipt moved to always-visible app-bar shortcuts on Add
  Transaction, instead of cards buried at the bottom of a scrollable list —
  every feature now stays reachable without scrolling past the keypad.

### Fixed
- The on-screen numpad no longer overlaps the system keyboard when entering a
  split expense's per-category amount.
- Editing any existing budget no longer crashes — `upsertBudget`'s
  insert-on-conflict only ever targeted the primary key, so the real
  constraint (one budget per category) raised an uncaught database error
  instead of updating the row.
- **Budget totals no longer double-count a parent and its children.** A
  subcategory's budget is a sub-allocation within its parent's cap, not
  additional spend — Food ₹2,000 with Junk food ₹1,000 and Dinner ₹1,000
  now reads ₹2,000 budgeted, not ₹4,000. Fixed in both the Budgets screen's
  "This month" summary and the budget statement PDF.
- **Backup/restore no longer drops Recurring Rules.** The Auto (recurring
  payments/income) feature was missing from the backup format entirely, so
  restoring a backup silently deleted every recurring rule. It now round-trips
  like everything else.

### Upgrade notes
- **No reinstall needed.** The schema migrates automatically (v8 → v18,
  additive only). Existing data is untouched; new features start empty
  (no tags, no goals, no passcode, auto-backup off) until you use them.

## [1.2.1] — 2026-07-30

Full backward compatible: the database migrates itself in place (v6 → v8,
additive columns and one new table), so updating over an existing install
keeps every account, transaction and setting.

### Added
- **Payee** — record who an expense was paid to, with autocomplete drawn from
  past entries. Searchable/visible on the Transactions list and transaction
  detail. A new **Payees** hub (**More → Payees**) lists everyone you've paid,
  ranked by total spent, with a tap-through history and a rename action that
  merges two spellings of the same payee into one.
- **Auto** (recurring payments) — a new **Auto** hub (**More → Auto**) for
  fixed expenses and income that post themselves on a schedule (daily,
  weekly, or monthly on a chosen day), with no confirmation step. Notifies a
  configurable number of days ahead of the balance an auto-payment will need.
  Missed occurrences (app closed for a few days) are backfilled with their
  correct historical dates the next time the app opens. A rule can be paused
  or deleted without touching transactions it already posted.
- **Account removal** — holding an account now offers **Archive** (reversible,
  hides it) or **Remove** (permanent). Removal only succeeds on an account
  nothing has touched yet — one with no transaction history, no debit card
  drawing from it, and no reminder, merchant rule or Auto rule naming it;
  anything used must be archived instead.
- **Statements** — download a PDF from any account's detail screen (This
  month / Last month / a custom range) shaped like a bank statement: opening
  balance, a dated Debit/Credit/Balance table, closing balance. The Budgets
  screen can similarly download a per-month budget statement (Budgeted /
  Spent / Remaining per category). Both go through the same local-file →
  share-sheet flow as the existing CSV/JSON export — nothing leaves the
  device unless you choose to send it.

### Upgrade notes
- **No reinstall needed.** The schema migrates automatically (v6 → v8,
  additive only). Existing transactions simply have no payee and no
  recurring-rule link until you use the new features.

## [1.2.0] — 2026-07-21

The first **feature** release since 1.1.0 — subcategories, money you're owed on
the dashboard, any world currency, and one-tap import to move to a new phone.
Fully backward compatible: the database migrates itself in place, so updating
over an existing install keeps every account, transaction and setting.

### Added
- **Subcategories** — categories can now nest one level deep (e.g. *Food →
  Groceries, Restaurants*). A subcategory's spending rolls up into its parent
  across the dashboard, Stats and reports, and a budget set on a parent covers
  its whole subtree. Manage them in **More → Categories**; pick them while
  adding a transaction by drilling into a parent.
- **Dues & owes on the dashboard** — a new **People** section shows what you'll
  get and what you'll pay, over the people who still owe you or whom you owe.
- **All world currencies** — choose from ~90 currencies (Bangladeshi Taka
  included) in **Settings → Currency**. Amounts reformat everywhere instantly.
  A **Show currency symbol** switch renders plain numbers for any currency
  whose symbol isn't carried.
- **Import a backup file** — **More → Backup & Restore → Import from file**
  loads a backup the app didn't write, so you can move your whole ledger from
  one phone to another: export on the old phone, send the file across, import
  on the new one. A safety copy of current data is saved before every import.

### Changed
- **Spending breakdowns group by top-level category.** With subcategories in
  play, the dashboard *Spending* card and the Stats pie now attribute a child's
  spend to its parent.
- `share_plus` pinned to `^12.0.2` so it shares `win32 ^5` with the new
  `file_picker` dependency. No behavioural change.

### Upgrade notes
- **No reinstall needed.** The schema migrates automatically (v4 → v6, additive
  columns only). Existing categories become top-level; currency stays INR with
  its symbol shown until you change it.
- **Export a backup first anyway** (**More → Download Data → Export JSON**). If
  you install a build signed with a *different* key than the one on your phone,
  Android forces an uninstall, which wipes data — import the backup afterwards.
- See the [Upgrade Guide](wiki/Upgrade-Guide.md) and
  [Release Notes](wiki/Release-Notes-1.2.0.md) for the full walkthrough.

## [1.1.3] — 2026-07-14

Packaging fix for F-Droid, from the fdroiddata review. **No functional
changes** since 1.1.2.

### Changed
- The Android Gradle Plugin's **"Dependency metadata" signing block** is now
  excluded from the APK (`dependenciesInfo { includeInApk = false }` in
  `android/app/build.gradle.kts`). F-Droid's APK scanner rejects that block;
  it has no effect on the app.

## [1.1.2] — 2026-07-14

Packaging release for F-Droid, addressing the maintainer's review of the
fdroiddata submission. **No functional changes** since 1.1.1.

### Changed
- **Per-ABI versionCode scheme** is now `base × 10 + ABI` (armeabi-v7a = 1,
  arm64-v8a = 2, x86_64 = 3), overriding Flutter's default split offsets so the
  codes match F-Droid's standard `VercodeOperation`. Set in
  `android/app/build.gradle.kts`.
- The Flutter version in `.github/workflows/release.yml` is single-quoted so the
  F-Droid recipe can extract it and build with the same Flutter as CI.

### Note for sideload users
Because the versionCode scheme changed, installing 1.1.2 over a 1.1.1 APK from
GitHub may require an uninstall/reinstall. Your data survives via
**Backup → export** before, restore after.

## [1.1.1] — 2026-07-13

First release distributed on **Google Play** and **F-Droid**. No functional
changes since 1.1.0 — the app still requests no SMS and no internet permission,
runs no analytics, and shows no ads. This release adds the store metadata,
signing and tooling needed to publish.

### Added
- **F-Droid submission kit** — [docs/fdroid/](docs/fdroid/): inclusion-criteria
  audit, draft fdroiddata build recipe, submission guide; plus in-repo
  [fastlane metadata](fastlane/metadata/android/en-US/) (texts, per-versionCode
  changelogs, icon, feature graphic) that F-Droid reads directly.
- **Privacy policy** — [PRIVACY.md](PRIVACY.md), live at
  [xpenc.in/privacy](https://xpenc.in/privacy) and linked
  from the website footer.
- **Play Store submission kit** — [docs/playstore/](docs/playstore/): store
  listing copy, Data safety answers, content rating, declarations and a release
  checklist, all verified against Google's July 2026 requirements.
- `tool/generate_playstore_assets.py` — generates the 1024×500 Play feature
  graphic from the same geometry as the launcher icons.
- Release builds sign with the upload keystore when `android/key.properties`
  exists, falling back to debug signing otherwise (so `flutter run --release`
  still works for contributors).

### Fixed
- `tool/verify_apk.sh` had a stale, inverted check that **failed** the build
  when `READ_SMS` was absent (the 1.0 rule). It now fails if any SMS permission
  reappears — matching 1.1.0 and Play policy.
- `SECURITY.md` no longer claims the app reads bank SMS.
- Phone screenshots for the store listings (padded to 2:1 so the same set is
  valid on both Google Play and F-Droid).

## [1.1.0] — 2026-07-12

### Changed
- **Bank-SMS auto-capture is paused (coming back).** The `READ_SMS` permission
  made Google Play Protect block direct APK installs — users had to pause
  protection just to install the app. This build requests **no SMS permission
  at all**, so it installs cleanly. The capture pipeline (parser, dedupe,
  Review Inbox, learned rules) is intact behind the `MessageSource` interface
  and will return in a Play-compliant form; cards detected by 1.0.x remain
  reviewable.
- The Message Capture screen now explains the pause instead of offering
  controls; the app-wide **Notifications** toggle moved to Settings.
- Onboarding no longer promises SMS matching when adding a bank.

### Removed
- `READ_SMS` permission, the Kotlin SMS platform channel, and the Dart
  `SmsSource`. A regression test now fails the build if SMS permissions or
  SMS code ever reappear silently.

## [1.0.0] — 2026-07-12

First public release. 🎉

### Added
- **Accounts** — Cash / Bank / Card with opening balances; debit cards & UPI
  linked to their bank so money is never double-counted; credit cards carry
  their own (negative = owed) balance.
- **Transactions** — Income / Expense / Transfer, day-wise grouped list with
  daily totals, filters and search. Transfers are neither income nor expense.
- **Dashboard** — net worth, month in/out, account balances, recent activity.
- **Budgets** — per-category with period windows, live progress and
  once-per-period threshold (80%) / overspend alerts.
- **Bank-SMS auto-capture** — on-device parsing (IPPB template first) into a
  Review Inbox; account matching by last-4; UPI double-SMS dedupe;
  learned merchant rules with **Auto-Approve** (exact match only) and a real
  **Undo** that reverses the posted transaction.
- **Persons (dues & loans)** — they-owe / I-owe entries, optional real account
  movement, partial settlements, running balances. Lending is never expense.
- **Calendar & Cash Reminders** — day-wise in/out grid; reminders that post
  nothing until you confirm ("Mark as paid" opens a prefilled transaction).
- **Insights** — category pie, income vs expense bars, net-worth trend,
  per-account reports — one charting engine, several views.
- **Backup & export** — JSON backup/restore (symmetric — includes the review
  inbox), CSV export shaped for accountants / Tally.
- **Onboarding** — currency, first accounts, seeded default categories.
- Monochrome black/white theme with a true-black AMOLED dark mode.

### Security / correctness highlights
- All amounts stored as **integer paise** — no floating-point money anywhere.
- Ledger is the single source of truth; `recalculateBalances()` repair function.
- 116+ tests including invariant tests (transfers net-zero, no debit-card
  double-count, lending ≠ expense) and regression tests for the 8 defects found
  in the adversarial audit (see structure.md §11.5).
- `tool/verify_apk.sh` gates every shipped APK against the missing
  `libsqlite3.so` class of crash.

[Unreleased]: https://github.com/PATILYASHH/XPENC/compare/v1.6.8...HEAD
[1.6.8]: https://github.com/PATILYASHH/XPENC/compare/v1.6.7...v1.6.8
[1.6.7]: https://github.com/PATILYASHH/XPENC/compare/v1.6.6...v1.6.7
[1.6.6]: https://github.com/PATILYASHH/XPENC/compare/v1.6.5...v1.6.6
[1.6.5]: https://github.com/PATILYASHH/XPENC/compare/v1.6.4...v1.6.5
[1.6.4]: https://github.com/PATILYASHH/XPENC/compare/v1.6.3...v1.6.4
[1.6.3]: https://github.com/PATILYASHH/XPENC/compare/v1.6.2...v1.6.3
[1.6.2]: https://github.com/PATILYASHH/XPENC/compare/v1.6.1...v1.6.2
[1.6.1]: https://github.com/PATILYASHH/XPENC/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/PATILYASHH/XPENC/compare/v1.5.1...v1.6.0
[1.5.1]: https://github.com/PATILYASHH/XPENC/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/PATILYASHH/XPENC/compare/v1.4.5...v1.5.0
[1.4.5]: https://github.com/PATILYASHH/XPENC/compare/v1.4.4...v1.4.5
[1.4.4]: https://github.com/PATILYASHH/XPENC/compare/v1.4.3...v1.4.4
[1.4.3]: https://github.com/PATILYASHH/XPENC/compare/v1.4.2...v1.4.3
[1.4.2]: https://github.com/PATILYASHH/XPENC/compare/v1.4.1...v1.4.2
[1.4.1]: https://github.com/PATILYASHH/XPENC/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/PATILYASHH/XPENC/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/PATILYASHH/XPENC/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/PATILYASHH/XPENC/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/PATILYASHH/XPENC/compare/v1.1.3...v1.2.0
[1.1.3]: https://github.com/PATILYASHH/XPENC/compare/v1.1.2...v1.1.3
[1.1.2]: https://github.com/PATILYASHH/XPENC/compare/v1.1.1...v1.1.2
[1.1.1]: https://github.com/PATILYASHH/XPENC/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/PATILYASHH/XPENC/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/PATILYASHH/XPENC/releases/tag/v1.0.0
