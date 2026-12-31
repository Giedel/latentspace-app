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
import '../../library/widgets/note_preview_content.dart';
import '../providers/home_providers.dart';
import 'home_card.dart';

/// Recent notes rendered as squared, horizontally scrollable Keep-style cards.
class HomeNotesSection extends ConsumerWidget {
  const HomeNotesSection({super.key});

  static const _cardHeight = 184.0;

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
            data: (notes) {
              if (notes.isEmpty) {
                return const AppSurface(
                  tone: AppSurfaceTone.tonal,
                  radius: AppRadius.lg,
                  child: HomeCardMessage(
                    icon: Symbols.note_stack_rounded,
                    text: 'Your notes appear here.',
                  ),
                );
              }
              final sorted = [...notes]
                ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
              return SizedBox(
                // Grows with the text, so that large text still shows a preview.
                height: MediaQuery.textScalerOf(context).scale(_cardHeight),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSpacing.xs,
                    end: AppSpacing.xs,
                    top: AppSpacing.xxs,
                    bottom: AppSpacing.md,
                  ),
                  itemCount: sorted.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: AppSpacing.md),
                  itemBuilder: (context, index) =>
                      _NoteCard(note: sorted[index]),
                ),
              );
            },
          ),
    ],
  );
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note});

  final Note note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 168,
      child: AppSurface(
        key: ValueKey('home-note-${note.id}'),
        tone: AppSurfaceTone.plain,
        elevated: true,
        radius: AppRadius.lg,
        padding: const EdgeInsets.all(AppSpacing.lg),
        semanticLabel: 'Note: ${note.title}',
        onTap: () => Navigator.of(context).push(
          AppPageRoute<void>(
            destination: ApplicationDestinationId.notes,
            builder: (_) => NoteEditorPage(noteId: note.id),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              note.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              // Cuts off what does not fit. The card opens the whole note.
              child: ClipRect(
                child: OverflowBox(
                  alignment: AlignmentDirectional.topStart,
                  maxHeight: double.infinity,
                  child: NotePreviewContent(note: note, maxLines: 5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
