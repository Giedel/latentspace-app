import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';

/// One part of the day on Home, with the way to its page.
class HomeCard extends StatelessWidget {
  const HomeCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.onOpen,
    required this.child,
    this.actionLabel = 'See all',
  });

  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onOpen;
  final Widget child;
  final String actionLabel;

  @override
  Widget build(BuildContext context) => AppSurface(
    tone: AppSurfaceTone.plain,
    elevated: true,
    radius: AppRadius.lg,
    padding: const EdgeInsetsDirectional.fromSTEB(
      AppSpacing.lg,
      AppSpacing.xs,
      AppSpacing.xs,
      AppSpacing.md,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ExcludeSemantics(child: Icon(icon, size: AppSizes.iconMd, color: color)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleSmall),
            ),
            TextButton(
              onPressed: onOpen,
              child: Text(actionLabel, semanticsLabel: '$actionLabel: $title'),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
          child: child,
        ),
      ],
    ),
  );
}

/// A centered empty-state message for a card without content.
class HomeCardMessage extends StatelessWidget {
  const HomeCardMessage({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 112),
      child: Center(
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(icon, size: AppSizes.iconLg, color: color),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Says that a part could not be read, and offers to try again.
class HomeCardError extends StatelessWidget {
  const HomeCardError({super.key, required this.what, required this.onRetry});

  /// Starts the sentence, such as "Your notes".
  final String what;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: HomeCardMessage(
          icon: Symbols.cloud_off_rounded,
          text: '$what could not be loaded. Nothing was changed.',
        ),
      ),
      TextButton(onPressed: onRetry, child: const Text('Try again')),
    ],
  );
}
