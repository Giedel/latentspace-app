import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/memory/memory_models.dart';
import '../../../core/theme/app_tokens.dart';

/// Displays one saved memory with category, sensitivity, source, and dates.
class MemoryTile extends StatelessWidget {
  const MemoryTile({super.key, required this.hit, required this.onTap});

  final MemoryHit hit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final item = hit.item;
    final sensitivity =
        MemorySensitivity.fromWire(item.sensitivity) ??
        MemorySensitivity.normal;

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.value,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  _Badge(
                    label: memoryKindLabel(item.kind),
                    background: colors.secondaryContainer,
                    foreground: colors.onSecondaryContainer,
                  ),
                  _Badge(
                    label: memorySensitivityLabel(sensitivity),
                    icon: sensitivity == MemorySensitivity.normal
                        ? null
                        : Symbols.lock_rounded,
                    background: _sensitivityBackground(colors, sensitivity),
                    foreground: _sensitivityForeground(colors, sensitivity),
                  ),
                  if (hit.tags.isNotEmpty)
                    for (final tag in hit.tags.take(3))
                      _Badge(
                        label: '#$tag',
                        background: colors.surfaceContainerHighest,
                        foreground: colors.onSurfaceVariant,
                      ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Source: ${item.sourceLabel ?? item.sourceType} · Updated ${_formatDate(item.updatedAt)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

Color _sensitivityBackground(ColorScheme colors, MemorySensitivity level) =>
    switch (level) {
      MemorySensitivity.normal => colors.surfaceContainerHighest,
      MemorySensitivity.sensitive => colors.tertiaryContainer,
      MemorySensitivity.restricted => colors.errorContainer,
    };

Color _sensitivityForeground(ColorScheme colors, MemorySensitivity level) =>
    switch (level) {
      MemorySensitivity.normal => colors.onSurfaceVariant,
      MemorySensitivity.sensitive => colors.onTertiaryContainer,
      MemorySensitivity.restricted => colors.onErrorContainer,
    };

String memoryKindLabel(String wire) => switch (MemoryKind.fromWire(wire)) {
  MemoryKind.fact => 'Fact',
  MemoryKind.preference => 'Preference',
  MemoryKind.routine => 'Routine',
  MemoryKind.profile => 'Profile',
  MemoryKind.noteKnowledge => 'Note',
  MemoryKind.researchKnowledge => 'Research',
  MemoryKind.financeRule => 'Finance',
  MemoryKind.custom => 'Custom',
  null => wire,
};

String memorySensitivityLabel(MemorySensitivity level) => switch (level) {
  MemorySensitivity.normal => 'Normal',
  MemorySensitivity.sensitive => 'Sensitive',
  MemorySensitivity.restricted => 'Restricted',
};

String _formatDate(DateTime value) {
  final local = value.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}
