import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/database/app_database.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../../library/pages/note_editor_page.dart';
import '../../library/utils/note_display.dart';
import '../providers/home_providers.dart';
import 'home_card.dart';

/// Pinned and recent notes, side by side when there is room.
class HomeNotesSection extends ConsumerWidget {
  const HomeNotesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    key: const ValueKey('home-notes'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(
        title: 'Notes',
        actionLabel: 'See all',
        onAction: () => ref
            .read(appNavigationGatewayProvider)
            .openDestination(ApplicationDestinationId.notes),
      ),
      ref
          .watch(homeNotesProvider)
          .when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const AppSkeleton(
              label: 'Loading notes',
              child: SkeletonTile(),
            ),
            error: (_, _) => HomeCardError(
              what: 'Your notes',
              onRetry: () => ref.invalidate(homeNotesProvider),
            ),
            data: (notes) => notes.isEmpty
                ? const AppSurface(
                    tone: AppSurfaceTone.plain,
                    border: true,
                    radius: AppRadius.lg,
                    child: HomeCardMessage(
                      icon: Symbols.note_stack_rounded,
                      text: 'Your notes appear here.',
                    ),
                  )
                : _cards(context, notes),
          ),
    ],
  );

  Widget _cards(BuildContext context, List<Note> notes) {
    if (MediaQuery.sizeOf(context).width < AppBreakpoints.medium) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [for (final note in notes) _NoteCard(note: note)],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        for (final note in notes) Expanded(child: _NoteCard(note: note)),
      ],
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note});

  final Note note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isPinned = note.pinnedAt != null;
    final updated = formatNoteUpdatedAt(note.updatedAt);
    return AppSurface(
      key: ValueKey('home-note-${note.id}'),
      tone: AppSurfaceTone.plain,
      border: true,
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(AppSpacing.md),
      semanticLabel:
          '${isPinned ? 'Pinned note' : 'Note'}: ${note.title}, $updated',
      onTap: () => Navigator.of(context).push(
        AppPageRoute<void>(
          destination: ApplicationDestinationId.notes,
          builder: (_) => NoteEditorPage(noteId: note.id),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  isPinned ? Symbols.keep_rounded : Symbols.description_rounded,
                  fill: isPinned ? 1 : 0,
                  size: AppSizes.iconSm,
                  color: isPinned ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  updated,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            note.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
        ],
      ),
    );
  }
}
