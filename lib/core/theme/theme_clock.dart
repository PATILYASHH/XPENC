import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Seconds since it was first shown, for painters that move: they repaint
/// off it without rebuilding a widget. Stands still when not [running], when
/// the system asks for reduced motion, and on a tab that isn't showing.
class ThemeClock extends StatefulWidget {
  const ThemeClock({required this.running, required this.builder, super.key});

  final bool running;
  final Widget Function(BuildContext context, ValueListenable<double> seconds)
  builder;

  @override
  State<ThemeClock> createState() => _ThemeClockState();
}

class _ThemeClockState extends State<ThemeClock>
    with SingleTickerProviderStateMixin {
  final _seconds = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(
    (elapsed) => _seconds.value =
        _before + elapsed.inMicroseconds / Duration.microsecondsPerSecond,
  );

  /// Where it had got to when it last stopped.
  double _before = 0;

  void _sync() {
    final run = widget.running && !MediaQuery.disableAnimationsOf(context);
    if (run == _ticker.isActive) return;
    if (run) {
      _before = _seconds.value;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ThemeClock old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _seconds);
}
