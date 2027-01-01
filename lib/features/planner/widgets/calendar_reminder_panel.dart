import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/database/app_database.dart' show Note;
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/load_error.dart';
import '../../../shared/widgets/section_header.dart';
import '../../library/pages/note_editor_page.dart';
import '../../library/providers/library_providers.dart';
import '../models/planner_item.dart';
import '../providers/planner_providers.dart';
import '../providers/reminder_note_links_provider.dart';
import 'planner_item_tile.dart';

/// The next reminders, linking directly to matching checklist notes when found.
class CalendarReminderPanel extends ConsumerWidget {
  const CalendarReminderPanel({
    super.key,
    required this.onOpen,
    required this.onDelete,
  });

  final ValueChanged<PlannerEntry> onOpen;
  final ValueChanged<PlannerEntry> onDelete;

  static const _maxShown = 8;

  ({Note note, int done, int total})? _matchingChecklistNote(
    UpcomingItem item,
    List<Note> notes,
    Map<String, String> links,
  ) {
    final linkedId = links['${item.kind.name}:${item.sourceId}'];
    if (linkedId != null) {
      for (final note in notes) {
        if (note.id == linkedId) {
          final (:done, :total) = ReminderNoteLinksController.checklistProgress(
            note,
          );
          return (note: note, done: done, total: total);
        }
      }
    }
    final normalized = item.title.trim().toLowerCase();
    if (normalized.length < 3) return null;
    for (final note in notes) {
      final noteTitle = note.title.trim().toLowerCase();
      if (noteTitle.isEmpty) continue;
      final matches =
          noteTitle == normalized ||
          noteTitle.contains(normalized) ||
          normalized.contains(noteTitle);
      if (!matches) continue;
      final (:done, :total) = ReminderNoteLinksController.checklistProgress(
        note,
      );
      if (total > 0) return (note: note, done: done, total: total);
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = ref.watch(activeNotesProvider).value ?? const <Note>[];
    final links = ref.watch(reminderNoteLinksProvider);
    final colors = Theme.of(context).colorScheme;

    return ref
        .watch(plannerAgendaProvider)
        .when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => const AppSkeleton(
            label: 'Loading reminders',
            child: SkeletonTile(),
          ),
          error: (_, _) => LoadError(
            title: 'Reminders are not available',
            message: 'Nothing was changed. Try loading them again.',
            onRetry: () => ref.invalidate(plannerAgendaProvider),
          ),
          data: (data) {
            final reminders = [
              ...data.missedReminders,
              for (final item in data.upcoming)
                if (item.kind == UpcomingKind.reminder) item,
            ];
            if (reminders.isEmpty) {
              return const EmptyState(
                icon: Symbols.notifications_active_rounded,
                title: 'No reminders coming up',
                message: 'Reminders you add appear here.',
              );
            }
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.sm,
                children: [
                  const SectionHeader(title: 'Reminders'),
                  for (final (index, item)
                      in reminders.take(_maxShown).indexed) ...[
                    // The missed ones come first.
                    if (index == 0 && data.missedReminders.isNotEmpty)
                      const _GroupLabel('Missed'),
                    if (index > 0 && index == data.missedReminders.length)
                      const _GroupLabel('Coming up'),
                    Builder(
                      builder: (context) {
                        final match = _matchingChecklistNote(
                          item,
                          notes,
                          links,
                        );
                        final tile = PlannerItemTile(
                          entry: PlannerEntry.fromUpcoming(item),
                          showDay: true,
                          onTap: () => onOpen(PlannerEntry.fromUpcoming(item)),
                          onDelete: () =>
                              onDelete(PlannerEntry.fromUpcoming(item)),
                        );
                        if (match == null) return tile;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppSpacing.xs,
                          children: [
                            tile,
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: ActionChip(
                                avatar: Icon(
                                  Symbols.checklist_rounded,
                                  size: AppSizes.iconSm,
                                  color: colors.primary,
                                ),
                                label: Text(
                                  '${match.note.title} (${match.done}/${match.total})',
                                ),
                                onPressed: () => Navigator.of(context).push(
                                  AppPageRoute<void>(
                                    destination: ApplicationDestinationId.notes,
                                    builder: (_) =>
                                        NoteEditorPage(noteId: match.note.id),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            );
          },
        );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
