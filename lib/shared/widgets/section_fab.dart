import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// One pill option revealed by [SectionFab].
class SectionFabAction {
  const SectionFabAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Key? key;
}

/// Floating circular `+` button scoped to a single section.
///
/// When expanded with multiple [actions], shows pill-shaped options with icon
/// and text stacked above the button, dims the background slightly so tapping
/// outside collapses it, and swaps the `+` icon for `×`.
class SectionFab extends StatefulWidget {
  const SectionFab({
    super.key,
    required this.actions,
    this.tooltip = 'Add',
    this.fabKey,
  });

  /// Section-specific creation actions.
  final List<SectionFabAction> actions;
  final String tooltip;
  final Key? fabKey;

  @override
  State<SectionFab> createState() => _SectionFabState();
}

class _SectionFabState extends State<SectionFab> {
  bool _expanded = false;

  void _toggle() {
    if (widget.actions.length == 1) {
      widget.actions.single.onPressed?.call();
      return;
    }
    setState(() => _expanded = !_expanded);
  }

  void _close() {
    if (!_expanded) return;
    setState(() => _expanded = false);
  }

  void _runAction(SectionFabAction action) {
    _close();
    action.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    final duration = animationsDisabled ? Duration.zero : AppMotion.fast;
    // Clear the floating bottom nav bar on compact layouts.
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final bottomOffset = bottomInset + AppSpacing.lg;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_expanded)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // A screen reader closes the menu with its button instead.
              excludeFromSemantics: true,
              onTap: _close,
              child: AnimatedOpacity(
                duration: duration,
                opacity: _expanded ? 1 : 0,
                child: ColoredBox(color: colors.scrim.withValues(alpha: 0.24)),
              ),
            ),
          ),
        PositionedDirectional(
          end: AppSpacing.xl,
          bottom: bottomOffset,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_expanded) ...[
                for (final action in widget.actions) ...[
                  _FabPillOption(
                    key: action.key,
                    icon: action.icon,
                    label: action.label,
                    onPressed: action.onPressed == null
                        ? null
                        : () => _runAction(action),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                const SizedBox(height: AppSpacing.xs),
              ],
              Semantics(
                button: true,
                label: _expanded ? 'Close menu' : widget.tooltip,
                expanded: widget.actions.length > 1 ? _expanded : null,
                child: Tooltip(
                  message: _expanded ? 'Close' : widget.tooltip,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: AppElevation.floating,
                    ),
                    child: Material(
                      key: widget.fabKey,
                      color: colors.primary,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _toggle,
                        customBorder: const CircleBorder(),
                        child: SizedBox.square(
                          dimension: 56,
                          child: AnimatedSwitcher(
                            duration: duration,
                            transitionBuilder: (child, animation) =>
                                RotationTransition(
                                  turns: Tween<double>(
                                    begin: 0.75,
                                    end: 1.0,
                                  ).animate(animation),
                                  child: FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                                ),
                            child: Icon(
                              _expanded
                                  ? Symbols.close_rounded
                                  : Symbols.add_rounded,
                              key: ValueKey(_expanded),
                              color: colors.onPrimary,
                              size: 26,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FabPillOption extends StatelessWidget {
  const _FabPillOption({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = onPressed != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          boxShadow: AppElevation.soft,
        ),
        child: Material(
          color: colors.surfaceContainerLowest,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppSpacing.md,
                AppSpacing.sm + 2,
                AppSpacing.lg,
                AppSpacing.sm + 2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: AppSizes.iconMd,
                    color: enabled
                        ? colors.primary
                        : colors.onSurfaceVariant.withValues(alpha: 0.5),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: enabled
                          ? colors.onSurface
                          : colors.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
