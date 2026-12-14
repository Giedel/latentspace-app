import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';

/// A titled group of settings.
///
/// Sections are separated by spacing and type only: no card outline, no bullet
/// marker before the title. A hairline divider separates the individual rows so
/// the hierarchy stays readable in both themes.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: AppSpacing.sm,
            bottom: AppSpacing.xs,
          ),
          child: Text(
            title,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              letterSpacing: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0)
            Divider(
              height: AppSpacing.lg,
              indent: AppSpacing.sm,
              endIndent: AppSpacing.sm,
              color: colors.outlineVariant.withValues(alpha: 0.35),
            ),
          children[index],
        ],
      ],
    );
  }
}
