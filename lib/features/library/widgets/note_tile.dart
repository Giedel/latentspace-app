import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../utils/note_display.dart';

/// One note in the Notes list: title, optional pin badge, preview, and time.
class NoteTile extends StatelessWidget {
  const NoteTile({
    super.key,
    required this.note,
    required this.onTap,
    this.onTogglePin,
    this.selected = false,
  });

  final Note note;
  final VoidCallback onTap;
  final VoidCallback? onTogglePin;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final preview = notePreview(note.content);
    final isPinned = note.pinnedAt != null;

    return AppSurface(
      tone: AppSurfaceTone.plain,
      elevated: true,
      selected: selected,
      radius: AppRadius.lg,
      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
      onTap: onTap,
      semanticLabel: '${isPinned ? 'Pinned note' : 'Note'}: ${note.title}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  note.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isPinned) ...[
                const SizedBox(width: AppSpacing.sm),
                ExcludeSemantics(
                  child: Icon(
                    Symbols.keep_rounded,
                    fill: 1,
                    size: AppSizes.iconSm,
                    color: colors.primary,
                  ),
                ),
              ],
            ],
          ),
          if (preview.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  Symbols.schedule_rounded,
                  size: AppSizes.iconSm,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  formatNoteUpdatedAt(note.updatedAt),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
