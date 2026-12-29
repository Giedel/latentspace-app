import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../memory/pages/memory_page.dart';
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openEditor({String? noteId}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => NoteEditorPage(noteId: noteId)),
    );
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

    return Column(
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
              FilledButton.tonalIcon(
                key: const ValueKey('library-new-note'),
                onPressed: () => _openEditor(),
                icon: const Icon(Symbols.add_rounded),
                label: const Text('New note'),
              ),
            ],
          ),
        ),
        Expanded(
          child: notes.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const SkeletonList(lines: 3, label: 'Loading notes'),
            error: (_, _) => Center(
              child: SingleChildScrollView(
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
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.sm,
                  AppSpacing.xl,
                  AppSpacing.xxxl,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final note = items[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: NoteTile(
                      note: note,
                      onTap: () => _openEditor(noteId: note.id),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
