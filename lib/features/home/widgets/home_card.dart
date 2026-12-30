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
  });

  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => AppSurface(
    tone: AppSurfaceTone.plain,
    border: true,
    radius: AppRadius.lg,
    padding: const EdgeInsets.fromLTRB(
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
            Icon(icon, size: AppSizes.iconMd, color: color),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleSmall),
            ),
            TextButton(
              onPressed: onOpen,
              child: Text('See all', semanticsLabel: 'See all: $title'),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppSpacing.md),
          child: child,
        ),
      ],
    ),
  );
}

/// A quiet line for a card without content.
class HomeCardMessage extends StatelessWidget {
  const HomeCardMessage({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Icon(icon, size: AppSizes.iconMd, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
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
