import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../controllers/assistant_overlay_controller.dart';
import 'assistant_overlay.dart';

/// Gesture-driven host for the global assistant overlay.
///
/// The sheet stays mounted so closing and reopening animates smoothly and the
/// conversation draft survives. Drag gestures are attached to the handle only,
/// so they never compete with message scrolling or text input:
///
/// * drag up -> expand
/// * drag down while expanded -> collapse
/// * drag down while collapsed -> close
/// * tap the handle -> toggle
///
/// The panel floats above the page as a rounded toast-like card rather than a
/// full-width bottom sheet.
class DraggableAssistantSheet extends ConsumerStatefulWidget {
  const DraggableAssistantSheet({super.key});

  @override
  ConsumerState<DraggableAssistantSheet> createState() =>
      _DraggableAssistantSheetState();
}

class _DraggableAssistantSheetState
    extends ConsumerState<DraggableAssistantSheet> {
  static const Key handleKey = Key('assistant-sheet-handle');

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
    final expanded =
        ref.read(assistantOverlayControllerProvider) ==
        AssistantOverlayState.expanded;
    final velocity = details.velocity.pixelsPerSecond.dy;

    final shouldExpand = _dragOffset < -40 || velocity < -300;
    final shouldCollapse = _dragOffset > 40 || velocity > 300;

    if (shouldExpand) {
      controller.expand();
    } else if (shouldCollapse) {
      if (expanded) {
        controller.collapse();
      } else {
        controller.close();
      }
    }

    setState(() {
      _dragOffset = 0;
      _dragging = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final overlayState = ref.watch(assistantOverlayControllerProvider);
    final controller = ref.read(assistantOverlayControllerProvider.notifier);
    final isOpen = overlayState.isOpen;
    final expanded = overlayState == AssistantOverlayState.expanded;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = math.max(0.0, constraints.maxHeight - bottomInset);
        final collapsedHeight = math.min(320.0, available * 0.45);
        final expandedHeight = math.max(collapsedHeight, available * 0.88);
        final base = expanded ? expandedHeight : collapsedHeight;
        final height = (base - _dragOffset)
            .clamp(collapsedHeight, expandedHeight)
            .toDouble();

        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !expanded,
                child: AnimatedOpacity(
                  opacity: expanded ? 1 : 0,
                  duration: AppMotion.base,
                  curve: AppMotion.standard,
                  child: GestureDetector(
                    onTap: controller.collapse,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: IgnorePointer(
                ignoring: !isOpen,
                child: ExcludeFocus(
                  excluding: !isOpen,
                  child: ExcludeSemantics(
                    excluding: !isOpen,
                    child: AnimatedSlide(
                      offset: isOpen ? Offset.zero : const Offset(0, 1),
                      duration: AppMotion.sheet,
                      curve: AppMotion.standard,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          0,
                          AppSpacing.md,
                          bottomInset + AppSpacing.md,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: AppSizes.assistantSheetMaxWidth,
                          ),
                          child: AnimatedContainer(
                            duration: _dragging
                                ? Duration.zero
                                : AppMotion.sheet,
                            curve: AppMotion.standard,
                            height: height,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(
                                AppRadius.xxl,
                              ),
                              boxShadow: AppElevation.floating,
                            ),
                            child: Material(
                              type: MaterialType.transparency,
                              child: Column(
                                children: [
                                  GestureDetector(
                                    key: handleKey,
                                    behavior: HitTestBehavior.opaque,
                                    onTap: controller.toggle,
                                    onVerticalDragStart: _onDragStart,
                                    onVerticalDragUpdate: _onDragUpdate,
                                    onVerticalDragEnd: _onDragEnd,
                                    child: _SheetHandle(expanded: expanded),
                                  ),
                                  Expanded(
                                    child: AssistantOverlay(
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
    return Semantics(
      button: true,
      label: expanded ? 'Collapse assistant' : 'Expand assistant',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(
          child: AnimatedContainer(
            duration: AppMotion.base,
            curve: AppMotion.standard,
            width: expanded ? 36 : 32,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.outline.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
          ),
        ),
      ),
    );
  }
}
