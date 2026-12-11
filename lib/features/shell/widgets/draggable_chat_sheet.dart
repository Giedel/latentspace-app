import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../controllers/assistant_overlay_controller.dart';
import 'assistant_overlay.dart';

/// Full-height, gesture-driven host for the global assistant overlay.
///
/// The drag behaves like a comment sheet: the panel follows the finger down
/// without resistance, and on release it either settles back to the top or
/// dismisses smoothly, depending on distance and velocity. Only the handle is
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

  /// 0 = fully open, 1 = fully dismissed.
  late final AnimationController _position = AnimationController(
    vsync: this,
    duration: AppMotion.sheet,
    value: 1,
  );

  double _sheetHeight = 0;

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    _position.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_sheetHeight == 0) return;
    _position.value = (_position.value + details.delta.dy / _sheetHeight).clamp(
      0.0,
      1.0,
    );
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dy;
    final shouldDismiss = _position.value > 0.28 || velocity > 700;
    if (shouldDismiss) {
      _dismiss();
    } else {
      _position.animateTo(
        0,
        duration: AppMotion.sheet,
        curve: AppMotion.standard,
      );
    }
  }

  Future<void> _dismiss() async {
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

  @override
  Widget build(BuildContext context) {
    final overlayState = ref.watch(assistantOverlayControllerProvider);
    final isOpen = overlayState.isOpen;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);

    ref.listen(assistantOverlayControllerProvider, (previous, next) {
      if (next.isOpen) {
        _position.animateTo(
          0,
          duration: AppMotion.sheet,
          curve: AppMotion.standard,
        );
      } else if (previous?.isOpen == true && _position.value < 1) {
        _position.animateTo(
          1,
          duration: AppMotion.sheet,
          curve: AppMotion.standard,
        );
      }
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = math.max(0.0, constraints.maxHeight - bottomInset);
        final sheetHeight = available * 0.75;
        _sheetHeight = sheetHeight;
        const maxWidth = AppSizes.assistantSheetMaxWidth;

        return AnimatedBuilder(
          animation: _position,
          builder: (context, _) {
            final reveal = 1 - _position.value;
            return Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !isOpen || _position.value > 0.5,
                    child: GestureDetector(
                      onTap: _dismiss,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.35 * reveal),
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
                        child: SlideTransition(
                          position: _position.drive(
                            Tween<Offset>(
                              begin: Offset.zero,
                              end: const Offset(0, 1),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              AppSpacing.lg,
                              0,
                              AppSpacing.lg,
                              bottomInset + AppSpacing.md,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: maxWidth),
                                child: SizedBox(
                                  height: sheetHeight,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.surface,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.xxl,
                                      ),
                                      boxShadow: AppElevation.floating,
                                    ),
                                    child: Material(
                                      type: MaterialType.transparency,
                                      child: SafeArea(
                                        top: false,
                                        child: Column(
                                          children: [
                                            GestureDetector(
                                              key: handleKey,
                                              behavior: HitTestBehavior.opaque,
                                              onVerticalDragStart: _onDragStart,
                                              onVerticalDragUpdate:
                                                  _onDragUpdate,
                                              onVerticalDragEnd: _onDragEnd,
                                              child: const _SheetHandle(),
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
              ],
            );
          },
        );
      },
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: 'Drag down to close the assistant',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(
          child: Container(
            width: 36,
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
