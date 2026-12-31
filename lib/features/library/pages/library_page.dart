import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/database/app_database.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_segmented_tabs.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_fab.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../memory/pages/memory_page.dart';
import '../../planner/providers/planner_providers.dart';
import '../../planner/utils/complete_todo.dart';
import '../../todos/providers/todos_providers.dart';
import '../../todos/widgets/todo_tile.dart';
import '../providers/library_providers.dart';
import '../widgets/note_tile.dart';
import 'note_editor_page.dart';

enum _NotesSectionTab { all, notes, todos }

/// Notes: personal notes and inline to-dos stored on this device.
///
/// Offers All, Notes, and To-dos tabs with search, a floating `+` menu for
/// adding notes or to-dos, and the rich-text note editor.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final TextEditingController _searchController = TextEditingController();
  final DetailPaneController _pane = DetailPaneController();
  _NotesSectionTab _tab = _NotesSectionTab.all;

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

  Future<void> _openAddTodo() async {
    final title = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _AddTodoSheet(),
    );
    if (title == null || title.trim().isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(notesLibraryControllerProvider).createTodo(title.trim());
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Added "${title.trim()}" to To-dos.')),
        );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The to-do could not be added. Nothing was changed.'),
        ),
      );
    }
  }

  Future<void> _reopenTodo(TodoItem todo) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(plannerControllerProvider).reopenTodo(todo.id);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('"${todo.title}" reopened.')));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The to-do could not be reopened. Nothing was changed.'),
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
    final todos = ref.watch(todosProvider);
    final query = ref.watch(notesSearchQueryProvider).trim().toLowerCase();
    final isSearching = query.isNotEmpty;
    final openNoteId = TwoPaneLayout.isWide(context) ? _editor?.noteId : null;
    // The assistant can change the note that is open here.
    ref.listen(activeNotesProvider, (_, next) {
      final noteId = _editor?.noteId;
      if (noteId != null && !next.isLoading) {
        ref.invalidate(noteByIdProvider(noteId));
      }
    });

    final allNotes = notes.value ?? const <Note>[];
    final todosData = todos.value;
    final activeTodos = (todosData?.open ?? const <TodoItem>[])
        .where((t) => !isSearching || t.title.toLowerCase().contains(query))
        .toList();
    final completedTodos = (todosData?.completed ?? const <TodoItem>[])
        .where((t) => !isSearching || t.title.toLowerCase().contains(query))
        .toList();
    final showTodos =
        _tab == _NotesSectionTab.all || _tab == _NotesSectionTab.todos;
    final showNotes =
        _tab == _NotesSectionTab.all || _tab == _NotesSectionTab.notes;
    final colors = Theme.of(context).colorScheme;

    final list = Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.xl,
            AppSpacing.lg,
            AppSpacing.xl,
            AppSpacing.sm,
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
                    hintText: 'Search…',
                    prefixIcon: const Icon(
                      Symbols.search_rounded,
                      size: AppSizes.iconSm,
                    ),
                    suffixIcon: isSearching
                        ? IconButton(
                            key: const ValueKey('library-search-clear'),
                            tooltip: 'Clear search',
                            onPressed: _clearSearch,
                            icon: const Icon(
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
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.xl,
            AppSpacing.xs,
            AppSpacing.xl,
            AppSpacing.sm,
          ),
          child: AppSegmentedTabs<_NotesSectionTab>(
            key: const ValueKey('library-tabs'),
            expanded: true,
            segments: [
              const AppTabSegment(value: _NotesSectionTab.all, label: 'All'),
              AppTabSegment(
                value: _NotesSectionTab.notes,
                label: 'Notes (${allNotes.length})',
              ),
              AppTabSegment(
                value: _NotesSectionTab.todos,
                label: 'To-dos (${todosData?.open.length ?? 0})',
              ),
            ],
            selected: _tab,
            onSelected: (next) => setState(() => _tab = next),
          ),
        ),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsetsDirectional.fromSTEB(
              AppSpacing.xl,
              AppSpacing.sm,
              AppSpacing.xl,
              AppSpacing.xxxl +
                  AppSpacing.xl +
                  MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              if (showTodos) ...[
                SectionHeader(title: 'To-dos (${activeTodos.length})'),
                if (todos.isLoading && todosData == null)
                  const AppSkeleton(
                    label: 'Loading to-dos',
                    child: SkeletonTile(),
                  )
                else if (todos.hasError)
                  AppSurface(
                    tone: AppSurfaceTone.tonal,
                    radius: AppRadius.lg,
                    padding: const EdgeInsetsDirectional.all(AppSpacing.md),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text('To-dos could not be loaded.'),
                        ),
                        TextButton(
                          onPressed: () => ref.invalidate(todosProvider),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
                else if (activeTodos.isEmpty &&
                    (_tab != _NotesSectionTab.todos || completedTodos.isEmpty))
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      vertical: AppSpacing.lg,
                    ),
                    child: Center(
                      child: Text(
                        isSearching ? 'No matching to-dos.' : 'No open to-dos.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else if (activeTodos.isNotEmpty)
                  AppSurface(
                    tone: AppSurfaceTone.plain,
                    elevated: true,
                    radius: AppRadius.lg,
                    padding: const EdgeInsetsDirectional.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < activeTodos.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: AppSizes.hairline,
                              thickness: AppSizes.hairline,
                              indent: 52,
                              color: colors.outlineVariant.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          _InlineTodoRow(
                            key: ValueKey('library-todo-${activeTodos[i].id}'),
                            todo: activeTodos[i],
                            data: todosData!,
                            isDone: false,
                            onToggle: () => unawaited(
                              completeTodoWithUndo(
                                controller: ref.read(plannerControllerProvider),
                                messenger: ScaffoldMessenger.of(context),
                                id: activeTodos[i].id,
                                title: activeTodos[i].title,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (_tab == _NotesSectionTab.todos &&
                    completedTodos.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Completed (${completedTodos.length})',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  AppSurface(
                    tone: AppSurfaceTone.tonal,
                    radius: AppRadius.lg,
                    padding: const EdgeInsetsDirectional.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < completedTodos.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: AppSizes.hairline,
                              thickness: AppSizes.hairline,
                              indent: 52,
                              color: colors.outlineVariant.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          _InlineTodoRow(
                            key: ValueKey(
                              'library-todo-done-${completedTodos[i].id}',
                            ),
                            todo: completedTodos[i],
                            data: todosData!,
                            isDone: true,
                            onToggle: () =>
                                unawaited(_reopenTodo(completedTodos[i])),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (showNotes) const SizedBox(height: AppSpacing.xl),
              ],
              if (showNotes) ...[
                const SectionHeader(title: 'Notes'),
                notes.when(
                  skipLoadingOnRefresh: true,
                  skipLoadingOnReload: true,
                  loading: () => const AppSkeleton(
                    label: 'Loading notes',
                    child: SkeletonTile(lines: 3),
                  ),
                  error: (_, _) => EmptyState(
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
                  data: (items) {
                    if (items.isEmpty) {
                      return EmptyState(
                        icon: isSearching
                            ? Symbols.search_off_rounded
                            : Symbols.note_stack_rounded,
                        title: isSearching
                            ? 'No matching notes'
                            : 'No notes yet',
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
                      );
                    }
                    return Column(
                      children: [
                        for (final note in items)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              bottom: AppSpacing.sm,
                            ),
                            child: NoteTile(
                              note: note,
                              selected: note.id == openNoteId,
                              onTap: () => _openEditor(noteId: note.id),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );

    return Stack(
      children: [
        TwoPaneLayout(
          controller: _pane,
          list: list,
          detail: _editor,
          onCloseDetail: () => _show(null),
          placeholder: const EmptyState(
            icon: Symbols.edit_note_rounded,
            title: 'Select a note',
            message: 'It opens here, beside your list.',
          ),
        ),
        SectionFab(
          fabKey: const ValueKey('library-add-fab'),
          tooltip: 'Add to notes',
          actions: [
            SectionFabAction(
              key: const ValueKey('library-new-note'),
              icon: Symbols.edit_note_rounded,
              label: 'Note',
              onPressed: () => unawaited(_openEditor()),
            ),
            SectionFabAction(
              key: const ValueKey('library-new-todo'),
              icon: Symbols.check_box_rounded,
              label: 'To-do',
              onPressed: () => unawaited(_openAddTodo()),
            ),
          ],
        ),
      ],
    );
  }
}

class _InlineTodoRow extends StatelessWidget {
  const _InlineTodoRow({
    super.key,
    required this.todo,
    required this.data,
    required this.isDone,
    required this.onToggle,
  });

  final TodoItem todo;
  final TodosData data;
  final bool isDone;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isOverdue = !isDone && data.isOverdue(todo);
    final listName = data.listOf(todo)?.name;
    final due = todoDueLabel(
      todo,
      now: data.now,
      use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final meta = [
      if (isOverdue) 'Overdue',
      ?due,
      ?listName,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.xs,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.xxs,
      ),
      child: Row(
        children: [
          Semantics(
            label: isDone
                ? 'Reopen "${todo.title}"'
                : 'Mark "${todo.title}" done',
            child: Checkbox(
              value: isDone,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onChanged: (_) => onToggle(),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  todo.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                    color: isDone ? colors.onSurfaceVariant : colors.onSurface,
                  ),
                ),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isOverdue ? colors.error : colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AddTodoSheet extends StatefulWidget {
  const _AddTodoSheet();

  @override
  State<_AddTodoSheet> createState() => _AddTodoSheetState();
}

class _AddTodoSheetState extends State<_AddTodoSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _controller.text.trim();
    if (title.isEmpty) return;
    Navigator.of(context).pop(title);
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.xl + viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('New to-do', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('library-todo-quick-input'),
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(hintText: 'What needs doing?'),
          ),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              key: const ValueKey('library-todo-quick-add'),
              onPressed: _submit,
              child: const Text('Add'),
            ),
          ),
        ],
      ),
    );
  }
}
