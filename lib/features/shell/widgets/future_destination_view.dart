import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_surface.dart';

/// A calm, intentional preview for capability areas that are still being
/// designed. It presents the future direction without fabricating data or
/// pretending the feature exists.
class FutureDestinationView extends StatelessWidget {
  const FutureDestinationView({
    super.key,
    required this.title,
    required this.tagline,
    required this.description,
    required this.icon,
    required this.capabilities,
    required this.onAsk,
  });

  final String title;
  final String tagline;
  final String description;
  final IconData icon;
  final List<FutureCapability> capabilities;
  final VoidCallback onAsk;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.xl,
        AppSpacing.xxxl,
      ),
      children: [
        AppReveal(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.primary.withValues(alpha: 0.18),
                      colors.tertiary.withValues(alpha: 0.1),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                ),
                child: Icon(icon, size: 30, color: colors.primary),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(
                tagline.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.primary,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(title, style: theme.textTheme.displaySmall),
              const SizedBox(height: AppSpacing.md),
              Text(
                description,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xxxl),
        AppReveal(
          offset: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WHAT WILL LIVE HERE',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  letterSpacing: 1.3,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              for (final capability in capabilities)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: AppSurface(
                    tone: AppSurfaceTone.plain,
                    border: true,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Row(
                      children: [
                        AppIconBadge(
                          icon: capability.icon,
                          size: 40,
                          iconSize: AppSizes.iconSm,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                capability.title,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppSpacing.xxs),
                              Text(
                                capability.description,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppReveal(
          offset: 10,
          child: AppSurface(
            tone: AppSurfaceTone.accent,
            padding: const EdgeInsets.all(AppSpacing.lg),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                colors.primary.withValues(alpha: 0.14),
                colors.tertiary.withValues(alpha: 0.08),
              ],
            ),
            child: Row(
              children: [
                Icon(
                  Symbols.auto_awesome_rounded,
                  size: AppSizes.iconMd,
                  color: colors.primary,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'Curious about what comes next? Ask the assistant.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  onPressed: onAsk,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm,
                    ),
                  ),
                  child: const Text('Ask'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One planned capability shown in a [FutureDestinationView].
class FutureCapability {
  const FutureCapability({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}
