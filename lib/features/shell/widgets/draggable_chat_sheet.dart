import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../controllers/assistant_overlay_controller.dart';
import 'assistant_overlay.dart';

/// Gesture-driven host for the global assistant overlay.
///
/// The assistant grows directly out of the floating navigation bar: the pill
/// expands upward into the conversation and collapses back into the bar when
/// closed. The panel opens at a comfortable 75% height and can be dragged up
/// to nearly full screen or down to collapse and dismiss. Only the handle is
/// draggable, so message scrolling and text input are never intercepted.
class DraggableAssistantSheet extends ConsumerStatefulWidget {
  const DraggableAssistantSheet({super.key});

  @override
  ConsumerState<DraggableAssistantSheet> createState() =>
      _DraggableAssistantSheetState();
}

class _DraggableAssistantSheetState
    extends ConsumerState<DraggableAssistantSheet>
    with SingleTickerProviderStateMixin {
  static const Key handleKey = Key('assistant-sheet-handle');

  /// Height of the floating navigation bar capsule that the sheet grows from.
  static const double _closedHeight = AppSizes.navigationBarHeight + 8;

  /// The conversation needs a minimum layout height even while the panel is
  /// collapsed, so the composer and message list never overflow.
  static const double _minChatHeight = 320;

  /// -1 = expanded to full height, 0 = compact (75% height), 1 = collapsed
  /// into the navigation bar.
  late final AnimationController _position = AnimationController(
    vsync: this,
    duration: AppMotion.sheet,
    lowerBound: -1,
    upperBound: 1,
    value: 1,
  );

  double _compactHeight = 0;

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    _position.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_compactHeight == 0) return;
    _position.value = (_position.value + details.delta.dy / _compactHeight)
        .clamp(-1.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dy;
    final shouldDismiss = _position.value > 0.28 || velocity > 700;
    final shouldExpand = _position.value <= -0.22 || velocity < -500;

    if (shouldDismiss) {
      _dismiss();
    } else if (shouldExpand) {
      _settle(-1);
    } else {
      _settle(0);
    }
  }

  void _settle(double target) {
    _position.animateTo(
      target,
      duration: AppMotion.sheet,
      curve: AppMotion.standard,
    );
  }

  Future<void> _dismiss() async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await _position.animateTo(
        1,
        duration: AppMotion.sheet,
        curve: AppMotion.standard,
      );
    } on TickerCanceled {
      return;
    }
    if (!mounted || _position.value < 1) return;
    ref.read(assistantOverlayControllerProvider.notifier).close();
  }

  /// Height of the panel for the current drag position. Positive positions
  /// shrink it toward the navigation-bar capsule; negative positions expand it.
  double _heightFor(double available, double topInset) {
    final compact = available * 0.75;
    final expanded = math.max(compact, available - topInset - AppSpacing.md);
    final position = _position.value;
    if (position >= 0) return _lerp(compact, _closedHeight, position);
    return _lerp(compact, expanded, -position);
  }

  @override
  Widget build(BuildContext context) {
    final overlayState = ref.watch(assistantOverlayControllerProvider);
    final isOpen = overlayState.isOpen;
    final media = MediaQuery.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    ref.listen(assistantOverlayControllerProvider, (previous, next) {
      if (next.isOpen) {
        _settle(0);
      } else if (previous?.isOpen == true && _position.value < 1) {
        _settle(1);
      }
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        // The panel floats above the system inset, exactly where the floating
        // navigation bar sits, so the morph starts and ends in its place.
        final bottomSpace = math.max(
          media.viewInsets.bottom,
          media.padding.bottom,
        );
        final available = math.max(0.0, constraints.maxHeight - bottomSpace);
        final topInset = media.padding.top + AppSpacing.sm;
        _compactHeight = available * 0.75;

        return AnimatedBuilder(
          animation: _position,
          builder: (context, _) {
            final position = _position.value;
            final closedness = position.clamp(0.0, 1.0);
            final expansion = (-position).clamp(0.0, 1.0);
            final sheetHeight = _heightFor(available, topInset);
            final contentHeight = math.max(_minChatHeight, sheetHeight);
            final contentOpacity = (1 - closedness / 0.86).clamp(0.0, 1.0);
            final panelVisible = isOpen || position < 0.999;
            final radius = _lerp(AppRadius.xxxl, _closedHeight / 2, closedness);
            final surface = Color.lerp(
              colors.surface,
              colors.surfaceContainerLowest.withValues(alpha: 0.92),
              closedness,
            )!;
            final borderAlpha = 0.3 * closedness;
            final backdropOpacity = 0.3 * (1 - closedness);

            return Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !isOpen || closedness > 0.6,
                    child: GestureDetector(
                      onTap: _dismiss,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: backdropOpacity),
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      bottomSpace + AppSpacing.md,
                    ),
                    child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSizes.assistantSheetMaxWidth,
                        ),
                        child: Opacity(
                          opacity: panelVisible ? 1 : 0,
                          child: IgnorePointer(
                            ignoring: !isOpen,
                            child: ExcludeFocus(
                              excluding: !isOpen,
                              child: ExcludeSemantics(
                                excluding: !isOpen,
                                child: SizedBox(
                                  height: sheetHeight,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: surface,
                                      borderRadius: BorderRadius.circular(
                                        radius,
                                      ),
                                      border: Border.all(
                                        color: colors.outlineVariant.withValues(
                                          alpha: borderAlpha,
                                        ),
                                      ),
                                      boxShadow: AppElevation.floating,
                                    ),
                                    child: Material(
                                      type: MaterialType.transparency,
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          radius,
                                        ),
                                        child: OverflowBox(
                                          alignment: Alignment.topCenter,
                                          minHeight: contentHeight,
                                          maxHeight: contentHeight,
                                          child: Opacity(
                                            opacity: contentOpacity,
                                            child: IgnorePointer(
                                              ignoring: contentOpacity < 0.05,
                                              child: Column(
                                                children: [
                                                  GestureDetector(
                                                    key: handleKey,
                                                    behavior:
                                                        HitTestBehavior.opaque,
                                                    onVerticalDragStart:
                                                        _onDragStart,
                                                    onVerticalDragUpdate:
                                                        _onDragUpdate,
                                                    onVerticalDragEnd:
                                                        _onDragEnd,
                                                    child: _SheetHandle(
                                                      expanded: expansion > 0.5,
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: AssistantOverlay(
                                                      onClose: _dismiss,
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
      },
    );
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: expanded
          ? 'Drag down to collapse the assistant'
          : 'Drag up to expand or down to close the assistant',
      child: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.md,
          bottom: AppSpacing.sm,
        ),
        child: Center(
          child: AnimatedContainer(
            duration: AppMotion.base,
            curve: AppMotion.standard,
            width: expanded ? 44 : 38,
            height: 5,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(
                alpha: expanded ? 0.4 : 0.28,
              ),
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
          ),
        ),
      ),
    );
  }
}
