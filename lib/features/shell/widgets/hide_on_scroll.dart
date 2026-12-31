import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Reports whether floating controls should show while [child] scrolls.
///
/// Uses [UserScrollNotification] for steady directional changes so slow
/// upward scrolling never flickers or stalls due to sub-pixel gesture noise.
class HideOnScroll extends StatefulWidget {
  const HideOnScroll({super.key, required this.onChanged, required this.child});

  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  State<HideOnScroll> createState() => _HideOnScrollState();
}

class _HideOnScrollState extends State<HideOnScroll> {
  bool _visible = true;

  void _setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    widget.onChanged(visible);
  }

  bool _onUserScroll(UserScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (metrics.pixels <= metrics.minScrollExtent + 1) {
      _setVisible(true);
      return false;
    }
    if (metrics.pixels > metrics.maxScrollExtent) return false;

    switch (notification.direction) {
      case ScrollDirection.forward:
        _setVisible(true);
      case ScrollDirection.reverse:
        _setVisible(false);
      case ScrollDirection.idle:
        break;
    }
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.vertical &&
        metrics.maxScrollExtent <= metrics.minScrollExtent) {
      _setVisible(true);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<UserScrollNotification>(
        onNotification: _onUserScroll,
        child: widget.child,
      ),
    );
  }
}
