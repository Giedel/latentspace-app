import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../widgets/assistant_overlay.dart';

/// Draggable assistant sheet on desktop.
///
/// Desktop users can drag the ChatCompletion sheet; mobile uses touch gestures.
class DraggableAssistantSheet extends ConsumerStatefulWidget {
  const DraggableAssistantSheet({
    super.key,
    required this.expanded,
    required this.onExpanded,
    required this.onCollapsed,
    this.maxHeight = 200.0,
    this.minHeight = 0.0,
  });

  final bool expanded;
  final VoidCallback onExpanded;
  final VoidCallback onCollapsed;
  final double maxHeight;
  final double minHeight;

  @override
  ConsumerState<DraggableAssistantSheet> createState() =>
      _DraggableAssistantSheetState();
}

class _DraggableAssistantSheetState extends ConsumerState<DraggableAssistantSheet>
    with SingleTickerProviderStateMixin {
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  double _dragDistance = 0;
  double _expandedHeight = AppSizes.navigationBarHeight;
  bool _isDragging = false;

  void _onDragStart(DragStartDetails details) {
    _isDragging = true;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _dragDistance += details.delta.dy;
  }

  void _onDragEnd(DragEndDetails details) {
    if (_dragDistance < -20 || (!_isDragging && widget.expanded)) {
      // Dragged upward or explicitly expanding
      widget.onExpanded();
    } else if (_dragDistance > 20) {
      // Dragged downward or explicitly collapsing
      widget.onCollapsed();
    }
    _dragDistance = 0;
    _isDragging = false;
  }

  double get interpolatedHeight =>
      widget.expanded ? widget.maxHeight : widget.minHeight;

  @override
  Widget build(BuildContext context) {
    final sheetHeight = _dragDistance > 0
        ? widget.minHeight - _dragDistance
        : widget.expanded
            ? widget.maxHeight
            : widget.minHeight;

    return GestureDetector(
      onPanStart: _onDragStart,
      onPanUpdate: _onDragUpdate,
      onPanEnd: _onDragEnd,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        height: sheetHeight.clamp(widget.minHeight, widget.maxHeight),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.md)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 4),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .outline
                        .withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: AssistantOverlay(
                  expanded: widget.expanded,
                  onToggle: () {},
                  onClose: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
