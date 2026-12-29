import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/trash/trash_models.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../utils/trash_display.dart';

/// One deleted item with its time left and its two actions.
class TrashTile extends StatelessWidget {
  const TrashTile({
    super.key,
    required this.item,
    required this.now,
    required this.onRestore,
    required this.onErase,
  });

  final TrashItem item;
  final DateTime now;

  /// Null while an action on this item is running.
  final VoidCallback? onRestore;
  final VoidCallback? onErase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      radius: AppRadius.lg,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          AppIconBadge(
            icon: trashKindIcon(item.kind),
            size: 40,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '${trashKindLabel(item.kind)} · '
                  '${trashTimeLeftLabel(item.erasedAt, now: now)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Restore ${item.title}',
            onPressed: onRestore,
            color: colors.primary,
            icon: const Icon(Symbols.restore_from_trash_rounded),
          ),
          IconButton(
            tooltip: 'Delete ${item.title} forever',
            onPressed: onErase,
            icon: const Icon(Symbols.delete_forever_rounded),
          ),
        ],
      ),
    );
  }
}
