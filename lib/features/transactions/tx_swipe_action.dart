/// What swiping a transaction in the list does, each way (GitHub #243) —
/// Settings ▸ Advanced Features ▸ Swipe actions. The choices are the row's
/// long-press actions.
///
/// Stored in `Settings.txSwipeActions` as `left,right` ([TxSwipeAction.name]s):
/// left is a swipe to the left (the action shows at the row's right end),
/// right the other way. Null keeps the built-in pair: Delete on a left
/// swipe, nothing on a right one.
library;

enum TxSwipeAction { none, delete, edit, duplicate, template, share }

typedef TxSwipeActions = ({TxSwipeAction left, TxSwipeAction right});

const defaultTxSwipeActions = (
  left: TxSwipeAction.delete,
  right: TxSwipeAction.none,
);

/// The stored value, read leniently: anything unknown is the built-in
/// choice for that side.
TxSwipeActions parseTxSwipeActions(String? raw) {
  if (raw == null) return defaultTxSwipeActions;
  final parts = raw.split(',');
  TxSwipeAction? named(int i) => i < parts.length
      ? TxSwipeAction.values.where((a) => a.name == parts[i].trim()).firstOrNull
      : null;
  return (
    left: named(0) ?? defaultTxSwipeActions.left,
    right: named(1) ?? defaultTxSwipeActions.right,
  );
}

String storeTxSwipeActions(TxSwipeActions a) =>
    '${a.left.name},${a.right.name}';
