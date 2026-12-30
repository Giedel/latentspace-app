import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../memory/pages/memory_page.dart';
import '../../todos/widgets/todos_card.dart';
import '../providers/library_providers.dart';
import '../widgets/note_tile.dart';
import 'note_editor_page.dart';

/// Library: the personal Notes collection stored on this device.
///
/// Notes are listed newest update first, filtered by the search field, and
/// opened in the editor. Every write goes through the Notes domain service.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final TextEditingController _searchController = TextEditingController();
  final DetailPaneController _pane = DetailPaneController();

  /// The open editor, or null while only the list is shown.
  NoteEditorPage? _editor;

  @override
  void dispose() {
    _searchController.dispose();
    _pane.dispose();
    super.dispose();
  }

  /// Opens a note, or an empty one when [noteId] is null.
  Future<void> _openEditor({String? noteId}) async {
    if (_editor != null && noteId != null && _editor?.noteId == noteId) return;
    if (!await _pane.canLeave() || !mounted) return;
    _show(NoteEditorPage(key: UniqueKey(), noteId: noteId, onSaved: _onSaved));
  }

  void _show(NoteEditorPage? editor) {
    _pane.reset();
    setState(() => _editor = editor);
  }

  /// Returns to the list, or keeps the saved note open beside it.
  void _onSaved(Note note) {
    if (!TwoPaneLayout.isWide(context)) return _show(null);
    if (_editor?.noteId == note.id) return;
    _show(NoteEditorPage(key: UniqueKey(), noteId: note.id, onSaved: _onSaved));
  }

  Future<void> _togglePin(Note note) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(notesLibraryControllerProvider)
          .setPinned(note.id, isPinned: note.pinnedAt == null);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The pin could not be changed. Your note is safe.'),
        ),
      );
    }
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(notesSearchQueryProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final notes = ref.watch(activeNotesProvider);
    final query = ref.watch(notesSearchQueryProvider);
    final isSearching = query.trim().isNotEmpty;
    final openNoteId = TwoPaneLayout.isWide(context) ? _editor?.noteId : null;
    // The assistant can change the note that is open here.
    ref.listen(activeNotesProvider, (_, next) {
      final noteId = _editor?.noteId;
      if (noteId != null && !next.isLoading) {
        ref.invalidate(noteByIdProvider(noteId));
      }
    });

    final list = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.lg,
            AppSpacing.xl,
            AppSpacing.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('library-search'),
                  controller: _searchController,
                  onChanged: ref
                      .read(notesSearchQueryProvider.notifier)
                      .setQuery,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search notes',
                    prefixIcon: Icon(
                      Symbols.search_rounded,
                      size: AppSizes.iconSm,
                    ),
                    suffixIcon: isSearching
                        ? IconButton(
                            key: const ValueKey('library-search-clear'),
                            tooltip: 'Clear search',
                            onPressed: _clearSearch,
                            icon: Icon(
                              Symbols.close_rounded,
                              size: AppSizes.iconSm,
                            ),
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                key: const ValueKey('library-open-memory'),
                tooltip: 'Shared memory',
                onPressed: () => Navigator.of(context).push(
                  AppPageRoute<void>(
                    destination: ApplicationDestinationId.memory,
                    builder: (_) => const MemoryPage(),
                  ),
                ),
                icon: const Icon(Symbols.psychology_rounded),
              ),
              const SizedBox(width: AppSpacing.xs),
              // Beside a detail or with large text the row is short, and
              // search needs the room.
              if (TwoPaneLayout.isWide(context) || isLargeText(context))
                IconButton.filledTonal(
                  key: const ValueKey('library-new-note'),
                  tooltip: 'New note',
                  onPressed: () => _openEditor(),
                  icon: const Icon(Symbols.add_rounded),
                )
              else
                FilledButton.tonalIcon(
                  key: const ValueKey('library-new-note'),
                  onPressed: () => _openEditor(),
                  icon: const Icon(Symbols.add_rounded),
                  label: const Text('New note'),
                ),
            ],
          ),
        ),
        if (!isSearching)
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.xl,
              0,
              AppSpacing.xl,
              AppSpacing.sm,
            ),
            child: TodosCard(),
          ),
        Expanded(
          child: notes.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const SkeletonList(lines: 3, label: 'Loading notes'),
            error: (_, _) => Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom,
                ),
                child: EmptyState(
                  icon: Symbols.error_rounded,
                  title: 'Notes are unavailable',
                  message:
                      'Something went wrong while loading your notes. Your '
                      'saved notes were not changed.',
                  action: TextButton(
                    onPressed: () => ref.invalidate(activeNotesProvider),
                    child: const Text('Try again'),
                  ),
                ),
              ),
            ),
            data: (items) {
              if (items.isEmpty) {
                return Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom,
                    ),
                    child: EmptyState(
                      icon: isSearching
                          ? Symbols.search_off_rounded
                          : Symbols.note_stack_rounded,
                      title: isSearching ? 'No matching notes' : 'No notes yet',
                      message: isSearching
                          ? 'Try a different word, or clear the search.'
                          : 'Notes you create stay on this device and appear '
                                'here.',
                      action: isSearching
                          ? TextButton(
                              onPressed: _clearSearch,
                              child: const Text('Clear search'),
                            )
                          : FilledButton(
                              onPressed: () => _openEditor(),
                              child: const Text('Create a note'),
                            ),
                    ),
                  ),
                );
              }
              return ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.sm,
                  AppSpacing.xl,
                  AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final note = items[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: NoteTile(
                      note: note,
                      selected: note.id == openNoteId,
                      onTap: () => _openEditor(noteId: note.id),
                      onTogglePin: () => _togglePin(note),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );

    return TwoPaneLayout(
      controller: _pane,
      list: list,
      detail: _editor,
      onCloseDetail: () => _show(null),
      placeholder: const EmptyState(
        icon: Symbols.edit_note_rounded,
        title: 'Select a note',
        message: 'It opens here, beside your list.',
      ),
    );
  }
}
