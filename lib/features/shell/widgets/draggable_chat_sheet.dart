import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../controllers/assistant_overlay_controller.dart';
import 'assistant_overlay.dart';

/// Drag-aware host for the global assistant overlay.
///
/// The drag gestures are attached to the handle only, so they never compete
/// with message scrolling or text input. Dragging up expands the sheet,
/// dragging down collapses it, and tapping the handle toggles it.
class DraggableAssistantSheet extends ConsumerStatefulWidget {
  const DraggableAssistantSheet({super.key});

  @override
  ConsumerState<DraggableAssistantSheet> createState() =>
      _DraggableAssistantSheetState();
}

class _DraggableAssistantSheetState
    extends ConsumerState<DraggableAssistantSheet> {
  double _dragOffset = 0;
  bool _dragging = false;

  void _onDragStart(DragStartDetails details) {
    setState(() {
      _dragging = true;
      _dragOffset = 0;
    });
  }

  void _onDragUpdate(DragUpdateDetails details) {
    setState(() => _dragOffset += details.delta.dy);
  }

  void _onDragEnd(DragEndDetails details) {
    final controller = ref.read(assistantOverlayControllerProvider.notifier);
    if (_dragOffset < -40) {
      controller.expand();
    } else if (_dragOffset > 40) {
      controller.collapse();
    }
    setState(() {
      _dragOffset = 0;
      _dragging = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final overlayState = ref.watch(assistantOverlayControllerProvider);
    if (!overlayState.isOpen) return const SizedBox.shrink();

    final controller = ref.read(assistantOverlayControllerProvider.notifier);
    final expanded = overlayState == AssistantOverlayState.expanded;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = math.max(0.0, constraints.maxHeight - bottomInset);
        final collapsedHeight = math.min(340.0, available * 0.5);
        final expandedHeight = math.max(collapsedHeight, available * 0.9);
        final base = expanded ? expandedHeight : collapsedHeight;
        final height = (base - _dragOffset)
            .clamp(collapsedHeight, expandedHeight)
            .toDouble();

        return Stack(
          children: [
            if (expanded)
              Positioned.fill(
                child: GestureDetector(
                  onTap: controller.collapse,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.35),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomInset),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: AnimatedContainer(
                    duration: _dragging
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    height: height,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(AppRadius.xl),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 24,
                          offset: const Offset(0, -8),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: controller.toggle,
                            onVerticalDragStart: _onDragStart,
                            onVerticalDragUpdate: _onDragUpdate,
                            onVerticalDragEnd: _onDragEnd,
                            child: _SheetHandle(expanded: expanded),
                          ),
                          Expanded(
                            child: AssistantOverlay(
                              expanded: expanded,
                              onToggleExpanded: controller.toggle,
                              onClose: controller.close,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Center(
        child: Container(
          width: 44,
          height: 5,
          decoration: BoxDecoration(
            color: theme.colorScheme.outline.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
      ),
    );
  }
}
