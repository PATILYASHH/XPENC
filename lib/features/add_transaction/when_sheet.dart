import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
import '../../core/widgets/app_surfaces.dart';
import 'date_time_combine.dart';

/// The date and the time of an entry, chosen together: Today / Yesterday /
/// the day last used, a calendar, and the time beneath it. Pops
/// `(at:, now: false)` on Done, or `(at:, now: true)` for "Now" — the entry
/// going back to the clock.
class WhenSheet extends StatefulWidget {
  const WhenSheet({
    required this.initial,
    required this.isNow,
    this.lastUsed,
    super.key,
  });

  final DateTime initial;

  /// Whether the entry is following the clock, nothing chosen yet.
  final bool isNow;

  /// The day the last entry was saved for ([lastEntryDayProvider]) — a
  /// third pill when it's neither today nor yesterday (GitHub #231).
  final DateTime? lastUsed;

  @override
  State<WhenSheet> createState() => _WhenSheetState();
}

class _WhenSheetState extends State<WhenSheet> {
  late DateTime _at = widget.initial;

  void _setDay(DateTime day) => setState(
    () => _at = combineDateAndTime(day, TimeOfDay.fromDateTime(_at)),
  );

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (picked == null || !mounted) return;
    setState(() => _at = combineDateAndTime(_at, picked));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final day = DateUtils.dateOnly(_at);
    final lastUsed = widget.lastUsed == null
        ? null
        : DateUtils.dateOnly(widget.lastUsed!);
    final offerLastUsed =
        lastUsed != null && lastUsed != today && lastUsed != yesterday;
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(_at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Tr(
                    'Date & time',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!widget.isNow)
                  TextButton(
                    key: const Key('whenNow'),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                    onPressed: () => Navigator.pop(context, (
                      at: DateTime.now(),
                      now: true,
                    )),
                    child: const Tr('Now'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Tr('Today'),
                  selected: day == today,
                  onSelected: (_) => _setDay(today),
                ),
                ChoiceChip(
                  label: const Tr('Yesterday'),
                  selected: day == yesterday,
                  onSelected: (_) => _setDay(yesterday),
                ),
                if (offerLastUsed)
                  ChoiceChip(
                    key: const Key('whenLastUsed'),
                    avatar: const AppIcon(Icons.history_rounded, size: 18),
                    tooltip: tr('Last used date'),
                    label: Text(
                      DateFormat(
                        lastUsed.year == today.year ? 'd MMM' : 'd MMM yyyy',
                      ).format(lastUsed),
                    ),
                    selected: day == lastUsed,
                    onSelected: (_) => _setDay(lastUsed),
                  ),
              ],
            ),
            CalendarDatePicker(
              // A chip's pick moves the calendar to it too.
              key: ValueKey(day),
              initialDate: day,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              onDateChanged: _setDay,
            ),
            OutlinedButton.icon(
              key: const Key('whenTime'),
              onPressed: _pickTime,
              icon: const AppIcon(Icons.schedule_rounded, size: 18),
              label: Text(tr('Time · {0}', [time])),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('whenDone'),
              onPressed: () => Navigator.pop(context, (at: _at, now: false)),
              child: const Tr('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
