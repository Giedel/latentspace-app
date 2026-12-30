import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';

/// Reports whether floating controls should show while [child] scrolls.
///
/// Scrolling down asks to hide them and scrolling up asks to show them again.
/// They always show at the top and when the content fits, because nothing
/// could be scrolled to bring them back.
class HideOnScroll extends StatefulWidget {
  const HideOnScroll({super.key, required this.onChanged, required this.child});

  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  State<HideOnScroll> createState() => _HideOnScrollState();
}

class _HideOnScrollState extends State<HideOnScroll> {
  /// Distance that counts as a scroll, so an unsteady finger changes nothing.
  static const double _threshold = AppSpacing.sm;

  /// How far the content moved in one direction; positive is down.
  double _travelled = 0;

  bool _onScroll(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (metrics.pixels <= metrics.minScrollExtent) {
      _travelled = 0;
      widget.onChanged(true);
      return false;
    }
    // Springing back from the end is not a scroll up.
    if (metrics.pixels > metrics.maxScrollExtent) return false;

    final delta = notification.scrollDelta ?? 0;
    if (delta.sign != _travelled.sign) _travelled = 0;
    _travelled += delta;
    if (_travelled.abs() >= _threshold) widget.onChanged(_travelled < 0);
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.vertical &&
        metrics.maxScrollExtent <= metrics.minScrollExtent) {
      _travelled = 0;
      widget.onChanged(true);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: _onScroll,
        child: widget.child,
      ),
    );
  }
}
