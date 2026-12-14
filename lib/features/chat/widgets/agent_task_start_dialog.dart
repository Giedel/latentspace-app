import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Confirms starting an Agent Task for [text].
///
/// Returns the selected filesystem access value, or `null` when cancelled.
/// The agent still follows the existing permission mode for every tool call.
Future<bool?> showAgentTaskStartDialog(BuildContext context, String text) {
  var enableFilesystem = false;

  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.xl,
            AppSpacing.md,
          ),
          contentPadding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            0,
            AppSpacing.xl,
            AppSpacing.sm,
          ),
          actionsPadding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          title: Row(
            children: [
              const AppIconBadge(
                icon: Symbols.smart_toy_rounded,
                size: 40,
                iconSize: AppSizes.iconSm,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  'Start Agent Task',
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                decoration: BoxDecoration(
                  color: colors.surfaceContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xs,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  title: const Text('Allow workspace file access'),
                  subtitle: const Text(
                    'Lets this task read and change files in the development '
                    'workspace. Destructive actions still follow your '
                    'permission mode.',
                  ),
                  value: enableFilesystem,
                  onChanged: (value) =>
                      setDialogState(() => enableFilesystem = value),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(enableFilesystem),
              child: const Text('Start'),
            ),
          ],
        );
      },
    ),
  );
}
