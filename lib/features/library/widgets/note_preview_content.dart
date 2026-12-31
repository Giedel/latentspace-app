import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart' show Note;
import '../../../core/notes/note_document.dart';
import '../../../core/theme/app_tokens.dart';
import '../utils/note_editing.dart';

/// Google Keep–style multi-line preview of a [Note]'s body content.
///
/// Checklist items render as distinct checkbox rows instead of collapsing into
/// a single line of text.
class NotePreviewContent extends StatelessWidget {
  const NotePreviewContent({
    super.key,
    required this.note,
    this.maxLines = 5,
  });

  final Note note;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final doc = noteDocumentOf(note);
    final visibleLines = [
      for (final line in doc.lines)
        if (line.kind != NoteLineKind.divider && line.text.trim().isNotEmpty)
          line,
    ].take(maxLines).toList();

    if (visibleLines.isEmpty) return const SizedBox.shrink();

    final baseStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.35,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xxs + 1,
      children: [
        for (final line in visibleLines)
          if (line.kind == NoteLineKind.todo || line.kind == NoteLineKind.done)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    line.kind == NoteLineKind.done
                        ? Symbols.check_box_rounded
                        : Symbols.check_box_outline_blank_rounded,
                    size: 14,
                    color: line.kind == NoteLineKind.done
                        ? colors.primary
                        : colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    line.text.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: baseStyle?.copyWith(
                      decoration: line.kind == NoteLineKind.done
                          ? TextDecoration.lineThrough
                          : null,
                      color: line.kind == NoteLineKind.done
                          ? colors.onSurfaceVariant.withValues(alpha: 0.7)
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            )
          else if (line.kind == NoteLineKind.bullet)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: baseStyle),
                Expanded(
                  child: Text(
                    line.text.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: baseStyle,
                  ),
                ),
              ],
            )
          else
            Text(
              line.text.trim(),
              maxLines: visibleLines.length == 1 ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: baseStyle,
            ),
      ],
    );
  }
}
