# XPENC Privacy Policy

**Effective date:** 23 December 2026
**Applies to:** XPENC for Android (package name `com.yash.xpenc`), version 1.1.0 and later
**Developer:** Yash Patil (individual developer)
**Contact:** feedback.yashpatil@gmail.com

This policy is published at <https://xpenc.in/privacy> and mirrored in the
app's source repository at <https://github.com/PATILYASHH/XPENC/blob/master/PRIVACY.md>.

## The short version

XPENC stores everything on your phone and nothing anywhere else. The app has
**no server, no user accounts, no analytics, no crash reporting, no ads, and no
third-party SDKs that collect data**. Release builds do not request the
`INTERNET` permission, so the app is technically incapable of transmitting your
data anywhere.

## Data the app stores — on your device only

When you use XPENC you create financial records:

- accounts and their balances (cash, bank, cards)
- transactions (income, expenses, transfers) with amounts, dates, categories and notes
- budgets and budget alerts
- persons and dues/loans you record against them
- reminders and calendar entries
- app settings

All of this is stored in a private SQLite database inside the app's private
storage area, which Android sandboxes from other apps. It is **never
transmitted** to the developer or to any third party. The developer has no way
to see, access, or recover it.

## Data the app collects or shares

**Nothing beyond what you put in yourself.** XPENC collects no device
identifiers, no usage analytics, and no diagnostics, and nothing is ever
shared with anyone or transmitted anywhere. The one thing that comes from
outside the app: if you use "Pick from contacts" when adding a person and
grant the `READ_CONTACTS` permission, that one contact's name, phone number
and photo are copied into the app's own local storage — the same
never-transmitted, on-device storage as everything else in this policy. A
profile photo you choose for a person from your gallery is copied there the
same way.

## Permissions

| Permission | Why the app requests it |
|---|---|
| `POST_NOTIFICATIONS` (optional, asked at runtime) | To show budget alerts and the bill/EMI reminders you set. If you deny it, the app works normally — you just get no notifications. |
| `RECEIVE_BOOT_COMPLETED` | To re-schedule your local reminders after the phone restarts. |
| `CAMERA` (optional, asked at runtime) | Only if you tap "Take photo" when attaching a receipt to a transaction. The photo is copied straight into the app's own private storage and never leaves the device. If you deny it, or just attach from your gallery instead, the app works normally — nothing about the camera is used anywhere else. |
| `READ_CONTACTS` (optional, asked at runtime) | Only if you tap "Pick from contacts" when adding a person, to bring in that contact's name, phone number and photo. If you deny it, or turn it off later, XPENC never opens your contacts and hides every "from contacts" button — you type names and numbers by hand instead. Nothing from your address book is read except the one contact you explicitly pick, and it's copied into the app's own private storage, never transmitted anywhere. |
| `RECORD_AUDIO` (optional, asked at runtime) | Only for voice add (double-tap ➕, India only for now), and only the first time you use it. Voice add uses Android's **on-device** speech recognizer only (Android 12+) — XPENC never falls back to an online one, so the audio stays on the phone. It is never saved to storage or sent anywhere by XPENC. If you deny it, or never use voice add, nothing else changes. |
| `USE_BIOMETRIC` | Only if you turn on fingerprint/face unlock for the app lock. The app never sees your biometric data — Android only tells it whether the check passed. |

You can review each permission, and turn the optional ones on or off, in
**Settings → Permissions** inside the app.

XPENC requests **no** SMS, location, storage, or internet permission (for the
one exception, test builds of Auto money tracking, see the last section). The
microphone is used for nothing but voice add. (The final app package also contains `VIBRATE`,
`WAKE_LOCK` and `FOREGROUND_SERVICE` — standard, install-time permissions the
notifications library uses to deliver reminders on time — and an internal
Android-library permission scoped to the app itself. None of them gives access
to any of your data.)

## XPENC web and Connector

**XPENC web** (<https://xpenc.in/web>) keeps your data in that browser's own
storage and, as it comes, talks to nothing but xpenc.in. It can go online only
if you turn on **Connector** yourself, in Settings → Connector. Then, to keep
it in step with XPENC on your phones, it signs you in (through the Connector
sign-in, run on Supabase, with GitHub, Google or a code by email) and keeps your
backup — the same JSON file XPENC makes — in the one place you pick:

- **ExoCloud**, run by ExoSynk Labs on Supabase. The backup is encrypted in the
  browser with a key only you have, so ExoSynk Labs can't read it. The server
  does see when it was made, its size and the browser's name ("XPENC web ·
  Chrome"). The key is kept in that browser's storage, beside your data.
- **Google Drive**, in an `EXOBACKUPS` folder of your own. The access asked for
  (`drive.file`) covers only files Connector made, never the rest of your Drive.
- **GitHub**, in a private repository of yours, `EXOBACKUPS`.

In Google Drive and GitHub the backup is encrypted only if the one it takes in
from your phones is (Encrypt backups); it then keeps that backup's key in the
browser and encrypts its own uploads the same way. It also reads your Connector
friends' usernames, to link people. Disconnect at any time; your data in the
browser and your backups stay.

**Connector friends.** On Android, if the separate Connector app is installed,
XPENC can read the list of your Connector friends from it, on the phone, to
link a person to a friend. The link — the friend's Connector id and username —
is stored only in XPENC (and in its backups). Linking sends nothing.

**Entries shared with a friend.** For a linked person, you can choose to share
an entry (on by default when adding one; the switch is on the entry). Only
then does it leave the phone: XPENC hands it to the Connector app, on the
phone, and Connector stores it on its server (Supabase) where only you and that
friend can read it — the amount, currency, date, due date, note and which of
you owes. The friend accepts or rejects it in their XPENC; once accepted it
counts the same on both sides and can't be changed, only corrected with a new
entry. The account money moved through, categories, tags and everything else
stay on your phone. Unfriending deletes your shared entries from the server;
both of you keep them as ordinary entries. XPENC still has no internet
permission — Connector does the sending.

**Dues for PLANR.** On Android, if the Connector app is installed, XPENC hands
it what's due in the next two months (and anything overdue), so PLANR,
ExoSynk Labs' offline planner, can remind you: your reminders, Auto payments,
card bills, loan EMIs and money owed between you and a person. Each due
carries only a name (the reminder's, Auto rule's, card's, loan's, goal's or
person's), an amount, a date and whether you pay or receive. Account
balances, transactions, categories, notes and everything else stay in XPENC.
Connector keeps the list in its own storage on the phone and gives it to
PLANR alone; neither Connector nor PLANR sends it anywhere, and PLANR has no
internet permission. This is on by default. Turn it off in Settings →
CONECTR → Send dues to PLANR: Connector deletes the list and PLANR
clears its XPENC reminders.

**Sharing with AI apps.** On Android you can turn on Settings → CONECTR →
Share with AI through CONECTR. It is **off by default**. While it's on, XPENC
hands the Connector app a copy of what you leave on there: your open accounts and balances, categories,
about the last 400 days of transactions (with payees, notes and tags), budgets,
Auto payments, loans, goals, the people you have a balance with (name, balance,
due date) and upcoming dues. You can turn each of these off on its own, except
the names of your categories. Connector uploads it to your CONECTR account on its
server, where the AI apps you connected and approved, such as Claude or ChatGPT,
can read it. What such an app then does with it is covered by that app's own
privacy policy. The copy is replaced each time you use XPENC. AI apps can suggest
an entry or a reminder; nothing is added until you accept it in XPENC, and your
answer goes back to them. You can turn suggestions off there too. Receipt photos, your PIN and the duress ledger are
never included. Turning it off asks Connector to delete the server's copy; if
Connector can't be reached, XPENC says so and asks again each time you open it.
What an AI app has already read can't be taken back. XPENC itself still has no
internet permission — Connector does the sending.

## Backups and exports

- **In-app backup/export (JSON and CSV):** these are created only when you tap
  the button, and are handed to the Android share sheet — you choose where the
  file goes (your files, your email, your cloud drive). Exported files contain
  your financial records in readable form, so treat them as sensitive. The
  developer never receives them.
- **Android system backup:** like most Android apps, XPENC's data may be
  included in your device's own backup (for example Google's device backup tied
  to your Google account) if you have that enabled in Android settings. That
  backup is operated by Android/Google under your device settings and Google's
  privacy policy, not by XPENC.

## Data retention and deletion

Your data stays on your device until **you** remove it. You can:

1. delete individual records inside the app,
2. clear the app's data in Android settings (*Apps → XPENC → Storage → Clear data*), or
3. uninstall the app — Android deletes the app's private storage with it.

There is no server-side copy to delete, and no "account" to close.

## Children

XPENC is a personal finance tool intended for adults. It is not directed at
children under 13, and it collects no data from anyone regardless of age.

## The website

The download website <https://xpenc.in> is a static page hosted on
Vercel. It runs no analytics or trackers. Like any web host, Vercel may keep
standard access logs (IP address, user agent) to operate the service — see
[Vercel's privacy policy](https://vercel.com/legal/privacy-policy). The page
loads fonts from Google Fonts and the latest release number from the GitHub
API; those requests are made by your **browser when you visit the website**,
never by the Android app.

## Open source

XPENC is open source under the MIT license. Every claim in this policy can be
verified by reading the code: <https://github.com/PATILYASHH/XPENC>.

## Bank-message capture (BETA, test builds only)

Version 1.0 offered on-device scanning of bank SMS to pre-fill transactions; it
was removed in version 1.1.0. The XPENC released on Google Play, F-Droid and
GitHub requests no SMS permission.

It is coming back as **Auto money tracking** (Settings → Advanced Features,
marked BETA). Only builds made specially to test it request `READ_SMS`: today
that is one opt-in file on the GitHub beta pre-release,
`xpenc-beta-sms-arm64-v8a.apk`, which you have to choose over the normal beta
APK. In every other build the screen says it isn't available. Where it works:

- it reads only messages from the bank senders you keep switched on (for
  example `JD-HDFCBK-S`), never a message from a phone number, and never a
  bank's adverts;
- it only reads: XPENC never sends, changes or deletes a message, and does
  not listen for new ones in the background (no `RECEIVE_SMS`) — it reads
  when you open the app;
- each payment it finds becomes a card in Review Inbox, stored with the rest
  of your on-device data; the message text itself is never transmitted.

Before a stable release or the Play Store version carries `READ_SMS`, it
will be announced in the release notes, and this policy and the Play Store
Data safety section will be updated **before** that release. Processing stays
fully on-device.

## Changes to this policy

Updates are published at <https://xpenc.in/privacy> with a new
effective date. Material changes will also be called out in the
[changelog](https://github.com/PATILYASHH/XPENC/blob/master/CHANGELOG.md) and
release notes.

## Contact

Questions or concerns about privacy:

- Email: **feedback.yashpatil@gmail.com**
- Bug reports: [GitHub issues](https://github.com/PATILYASHH/XPENC/issues)
- Security vulnerabilities: [private reporting](https://github.com/PATILYASHH/XPENC/security) — see [SECURITY.md](SECURITY.md)
