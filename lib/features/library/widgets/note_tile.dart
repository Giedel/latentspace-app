import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../utils/note_display.dart';

/// One note in the Library list: title, content preview, and updated time.
class NoteTile extends StatelessWidget {
  const NoteTile({
    super.key,
    required this.note,
    required this.onTap,
    required this.onTogglePin,
    this.selected = false,
  });

  final Note note;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final preview = notePreview(note.content);
    final isPinned = note.pinnedAt != null;

    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      selected: selected,
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(AppSpacing.lg),
      onTap: onTap,
      semanticLabel: '${isPinned ? 'Pinned note' : 'Note'}: ${note.title}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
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
                    Icon(
                      Symbols.schedule_rounded,
                      size: AppSizes.iconSm,
                      color: colors.onSurfaceVariant.withValues(alpha: 0.7),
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
          ),
          IconButton(
            key: ValueKey('note-pin-${note.id}'),
            tooltip: isPinned ? 'Unpin ${note.title}' : 'Pin ${note.title}',
            isSelected: isPinned,
            onPressed: onTogglePin,
            icon: const Icon(Symbols.keep_rounded),
            selectedIcon: const Icon(Symbols.keep_rounded, fill: 1),
          ),
        ],
      ),
    );
  }
}
