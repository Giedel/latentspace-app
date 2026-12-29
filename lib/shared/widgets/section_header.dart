import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// Section title with an optional trailing action.
///
/// Quiet, and the same size as the day headers, so page content keeps the
/// visual hierarchy: large editorial headlines first, then small grouped
/// content headings.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showAction = actionLabel != null && onAction != null;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xs,
        right: AppSpacing.xs,
        // The action's touch target already adds this space.
        bottom: showAction ? 0 : AppSpacing.sm,
      ),
      // Wraps, so with large text the action moves below the title.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (showAction)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                minimumSize: Size.zero,
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}
