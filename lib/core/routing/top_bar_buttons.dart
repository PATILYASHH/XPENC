/// The top bar's own buttons — the ones the person picks in Settings ▸
/// Advanced Features ▸ Customize top bar (GitHub #248). A tab's working
/// buttons (Transactions' search and filters, the Dashboard's month, …)
/// stay where they are; these come after them, on every tab.
///
/// Stored in `Settings.topBarButtons` as comma-joined [TopBarButton.name]s,
/// left to right. Null keeps the built-in set (see [defaultTopBarButtons]).
library;

enum TopBarButton {
  /// Locks XPENC now, without waiting for the timeout — needs an app lock.
  lock,

  /// Review Inbox.
  inbox,

  /// Hides or shows every amount.
  privacy,

  /// Search everything.
  search,

  /// Settings.
  settings,

  /// About XPENC.
  about,
}

/// At most this many — more and a phone's top bar runs out of room.
const kTopBarMaxButtons = 3;

/// What the editor starts from before anything was picked: what the bar
/// showed before it could be customized.
const defaultTopBarButtons = [TopBarButton.about, TopBarButton.inbox];

/// The stored value, read leniently: unknown or repeated ids are dropped
/// (a newer build's button, say), and it's cut to [kTopBarMaxButtons].
/// Null for null — the built-in set.
List<TopBarButton>? parseTopBarButtons(String? raw) {
  if (raw == null) return null;
  final byName = {for (final b in TopBarButton.values) b.name: b};
  final out = <TopBarButton>[];
  for (final part in raw.split(',')) {
    final b = byName[part.trim()];
    if (b != null && !out.contains(b)) out.add(b);
  }
  return out.take(kTopBarMaxButtons).toList();
}
