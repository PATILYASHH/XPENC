
<div align="center">

<img src="branding/xpenc_banner.svg" width="640" alt="XPENC — Money, tracked honestly.">

[![F-Droid](https://img.shields.io/f-droid/v/com.yash.xpenc?label=F-Droid&logo=fdroid&logoColor=white&color=white&labelColor=black)](https://f-droid.org/packages/com.yash.xpenc/)
[![Release](https://img.shields.io/github/v/release/PATILYASHH/XPENC?label=release&color=white&labelColor=black)](https://github.com/PATILYASHH/XPENC/releases/latest)
[![CI](https://github.com/PATILYASHH/XPENC/actions/workflows/ci.yml/badge.svg)](https://github.com/PATILYASHH/XPENC/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-white?labelColor=black)](LICENSE)
[![Downloads](https://img.shields.io/github/downloads/PATILYASHH/XPENC/total?color=white&labelColor=black)](https://github.com/PATILYASHH/XPENC/releases)
[![Powered by ExoSynk Labs](https://img.shields.io/badge/powered%20by-ExoSynk%20Labs-white?labelColor=black)](https://github.com/ExoSynkLabs)

### Offline-first personal finance for Android, iPhone and web.
Income, expenses, transfers, budgets and dues — all on-device. Nothing is ever uploaded.

[<img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="62">](https://play.google.com/store/apps/details?id=com.yash.xpenc)
[<img src="https://fdroid.gitlab.io/artwork/badge/get-it-on.png" alt="Get it on F-Droid" height="62">](https://f-droid.org/packages/com.yash.xpenc/)
[<img src="branding/badge_sidestore.svg" alt="Install on iPhone with SideStore" height="62">](https://xpenc.in/ios)
[<img src="branding/badge_web.svg" alt="Use XPENC Web in your browser" height="62">](https://xpenc.in/web)

[🌐 Website](https://xpenc.in) · [⬇️ Download APK](https://github.com/PATILYASHH/XPENC/releases/latest) · [💬 Discuss on Signal](https://exostore.exosynk.com/exostore/xpenc#discuss) · [🐛 Report a bug](../../issues/new?template=bug_report.yml) · [✨ Request a feature](../../issues/new?template=feature_request.yml) · [🏦 Add your bank](../../issues/new?template=bank_support.yml)

<a href="https://www.instagram.com/xpenc.in/"><img src="https://cdn.simpleicons.org/instagram/E4405F" width="30" height="30" alt="Instagram"></a>&nbsp;&nbsp;
<a href="https://discord.gg/cCajrhHez"><img src="https://cdn.simpleicons.org/discord/5865F2" width="30" height="30" alt="Discord"></a>&nbsp;&nbsp;
<a href="https://whatsapp.com/channel/0029VbDHdIx60eBiQTTW4L1y"><img src="https://cdn.simpleicons.org/whatsapp/25D366" width="30" height="30" alt="WhatsApp channel"></a>&nbsp;&nbsp;
<a href="https://www.youtube.com/@Exosynk"><img src="https://cdn.simpleicons.org/youtube/FF0000" width="30" height="30" alt="YouTube"></a>&nbsp;&nbsp;
<a href="mailto:feedback.yashpatil@gmail.com?subject=XPENC%20feedback"><img src="https://cdn.simpleicons.org/gmail/D14836" width="30" height="30" alt="Email"></a>&nbsp;&nbsp;
<a href="https://www.reddit.com/user/XPENC/"><img src="https://cdn.simpleicons.org/reddit/FF4500" width="30" height="30" alt="Reddit"></a>

</div>

> **Net worth = the sum of all account balances.** A transfer leaves it
> unchanged, income raises it, expense lowers it — enforced everywhere, so the
> ledger never lies to you. Amounts are integer **paise**, never floats.
> Full design rationale: [structure.md](structure.md).

## Highlights

- 💳 **Honest accounts** — Cash / Bank / Card / Prepaid, with debit cards & UPI as linked instruments so rupees are never double-counted
- 🎯 **Budgets & Envelope Mode** — per-category caps, live progress, 80%/overspend alerts, opt-in "every rupee has a job"
- 🐷 **Goals & Loans**, 🛍️ **Shopping lists**, 📅 **Calendar & reminders**, 🔒 **PIN + biometric lock**
- 📩 **Share it in** — bank SMS or a payment screenshot, parsed on-device (no `READ_SMS`, no network)
- 👥 **Persons** — dues/loans with running balances, group splits, UPI Pay/Request
- 📊 **Insights** — pie/trend charts, per-account reports, downloadable PDF
- 📨 **Auto money tracking** (BETA, test builds) — reads bank SMS only from the senders you pick, using the [bank templates](../../issues/new?template=bank_support.yml) people share
- 💾 **Backup & export** — JSON backup + Tally-ready CSV, with auto-backup and retention
- 🎨 **Seven themes**, 📱 **home screen widget**, ➕ customizable bottom nav

Full feature list and every decision behind it: [structure.md](structure.md) · [CHANGELOG.md](CHANGELOG.md)

## Download

**[Google Play](https://play.google.com/store/apps/details?id=com.yash.xpenc)** — the easiest install, with automatic updates.

**[F-Droid](https://f-droid.org/packages/com.yash.xpenc/)** — auto-updates too, and the app is built **from this source** by F-Droid itself.

**[iPhone, with SideStore](https://xpenc.in/ios)** — iOS 15 or later. Add the source `https://xpenc.in/ios/source.json` in SideStore (or AltStore) and new versions arrive there.

**[Web](https://xpenc.in/web)** — use it in your browser, nothing to install.

Or grab an APK from [Releases](https://github.com/PATILYASHH/XPENC/releases/latest) ([`arm64-v8a`](https://github.com/PATILYASHH/XPENC/releases/latest/download/xpenc-arm64-v8a.apk) for most phones since ~2017). Every release ships `SHA256SUMS.txt`.

GitHub APKs are signed with XPENC's release key. To verify the signer (for example with [AppVerifier](https://github.com/soupslurpr/AppVerifier)), its certificate SHA-256 is:

```
com.yash.xpenc
D4:B3:38:8C:8D:1B:28:38:37:D5:6A:18:E5:C1:63:BA:D2:E4:46:B8:34:81:9F:28:5F:88:BE:91:BF:B2:97:58
```

> Switching source (Google Play ↔ F-Droid ↔ direct APK)? Each is signed differently, so Android won't update across them — **Backup → export JSON**, uninstall, reinstall, restore.

## Privacy

Everything lives in the app's private on-device SQLite database. No SMS permission, no server, no analytics. [PRIVACY.md](PRIVACY.md) · [xpenc.in/privacy](https://xpenc.in/privacy) · [SECURITY.md](SECURITY.md)

## CONECTR — backup & sync

**CONECTR** is XPENC's optional, open-source companion app for Android. It takes the backup file XPENC already makes to **Google Drive**, **ExoCloud** (end-to-end encrypted) or a **private repo in your own GitHub account**, and brings it back on your other phones. XPENC itself still uploads nothing — CONECTR only moves the backup you already have. XPENC web has the same sync built in (Settings → Connector, through the same three places).

**[⬇️ Get CONECTR](https://github.com/PATILYASHH/CONECTR/releases/latest)** · [Source](https://github.com/PATILYASHH/CONECTR)

## Contributing

Contributions are welcome — the highest-impact one is [adding an SMS template for your bank](../../issues/new?template=bank_support.yml).

📖 [CONTRIBUTING.md](CONTRIBUTING.md) (setup & PR checklist) · 🤝 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) · 📦 [docs/RELEASING.md](docs/RELEASING.md)

## Sponsor

XPENC is free, open source, and has no ads, trackers or paid tier.

[![Sponsor XPENC](https://img.shields.io/badge/♥%20Sponsor-PATILYASHH-ea4aaa?style=for-the-badge&logo=githubsponsors&logoColor=white&labelColor=black)](https://github.com/sponsors/PATILYASHH)

Can't sponsor? A ⭐, a bug report, or [a bank SMS template](../../issues/new?template=bank_support.yml) helps just as much.

### 💚 Special thanks to our sponsors

Thank you for keeping XPENC free and independent:

- [@DeliciousShallot](https://github.com/DeliciousShallot)
- [@Ped1er](https://github.com/Ped1er)
- [@exosynk](https://github.com/exosynk)

And thank you to everyone who chose to sponsor privately.

---

<div align="center">

**[MIT](LICENSE) © 2026 Yash Patil** — GitHub [@PATILYASHH](https://github.com/PATILYASHH) · LinkedIn [in/patilyasshh](https://www.linkedin.com/in/patilyasshh/)

Powered by **[ExoSynk Labs](https://github.com/ExoSynkLabs)** · [exosynk.com](https://exosynk.com) · [More from us](https://exosynk.com/exosynk-labs)

<sub>If XPENC keeps your money honest, a ⭐ keeps the project alive.</sub>

</div>
