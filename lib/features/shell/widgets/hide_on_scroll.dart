import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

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
  /// The direction of the user's gesture. It is steady during slow scrolling,
  /// unlike the sign of each small movement.
  ScrollDirection _direction = ScrollDirection.idle;

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    // A direction is reported once, when the gesture starts. At the top that
    // is before anything has moved, so it is applied while scrolling.
    if (notification is UserScrollNotification) {
      _direction = notification.direction;
    }
    if (metrics.pixels <= metrics.minScrollExtent + 1) {
      widget.onChanged(true);
      return false;
    }
    // Springing back from the end is not a scroll up.
    if (metrics.pixels > metrics.maxScrollExtent) return false;

    switch (_direction) {
      case ScrollDirection.forward:
        widget.onChanged(true);
      case ScrollDirection.reverse:
        widget.onChanged(false);
      case ScrollDirection.idle:
        break;
    }
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    // A list inside the page, such as the to-dos in Notes, never scrolls itself.
    if (notification.depth == 0 &&
        metrics.axis == Axis.vertical &&
        metrics.maxScrollExtent <= metrics.minScrollExtent) {
      widget.onChanged(true);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      ),
    );
  }
}
