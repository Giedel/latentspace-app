import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// One option inside [AppSegmentedTabs].
class AppTabSegment<T> {
  const AppTabSegment({
    required this.value,
    required this.label,
    this.key,
  });

  final T value;
  final String label;
  final Key? key;
}

/// Pill-shaped segmented tab control matching the redesign prototype.
///
/// Uses a quiet pill track with a hairline border and elevates the active
/// segment with a crisp lowest-surface pill and hairline shadow.
class AppSegmentedTabs<T> extends StatelessWidget {
  const AppSegmentedTabs({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.expanded = false,
  });

  final List<AppTabSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  /// When true, stretches to fill the available width with equal segments.
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

    final track = Container(
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.xxs),
            if (expanded)
              Expanded(
                child: _SegmentButton(
                  key: segments[i].key,
                  label: segments[i].label,
                  selected: segments[i].value == selected,
                  duration: duration,
                  onTap: () => onSelected(segments[i].value),
                ),
              )
            else
              _SegmentButton(
                key: segments[i].key,
                label: segments[i].label,
                selected: segments[i].value == selected,
                duration: duration,
                onTap: () => onSelected(segments[i].value),
              ),
          ],
        ],
      ),
    );

    if (expanded) return track;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: track,
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.duration,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          hoverColor: colors.onSurface.withValues(alpha: 0.04),
          splashColor: colors.primary.withValues(alpha: 0.08),
          child: AnimatedContainer(
            duration: duration,
            curve: AppMotion.standard,
            constraints: const BoxConstraints(
              minHeight: AppSizes.minTapTarget,
              minWidth: AppSizes.minTapTarget,
            ),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14,
              vertical: 7,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? colors.surfaceContainerLowest
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              boxShadow: selected && !isDark ? AppElevation.hairline : null,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
