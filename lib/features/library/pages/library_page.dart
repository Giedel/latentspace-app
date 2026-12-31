import 'dart:async';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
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
/// Offers All, Notes, and To-dos tabs with search, inline quick-add to-dos,
/// and the rich-text note editor.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _todoQuickController = TextEditingController();
  final DetailPaneController _pane = DetailPaneController();
  _NotesSectionTab _tab = _NotesSectionTab.all;
  bool _addingTodo = false;

  /// The open editor, or null while only the list is shown.
  NoteEditorPage? _editor;

  @override
  void dispose() {
    _searchController.dispose();
    _todoQuickController.dispose();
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

  Future<void> _addQuickTodo() async {
    final title = _todoQuickController.text.trim();
    if (title.isEmpty || _addingTodo) return;
    setState(() => _addingTodo = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(notesLibraryControllerProvider).createTodo(title);
      if (!mounted) return;
      _todoQuickController.clear();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Added "$title" to To-dos.')));
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The to-do could not be added. Nothing was changed.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _addingTodo = false);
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
                  label: const Text('Note'),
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
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<_NotesSectionTab>(
              key: const ValueKey('library-tabs'),
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(
                  value: _NotesSectionTab.all,
                  label: Text('All'),
                ),
                ButtonSegment(
                  value: _NotesSectionTab.notes,
                  label: Text('Notes (${allNotes.length})'),
                ),
                ButtonSegment(
                  value: _NotesSectionTab.todos,
                  label: Text('To-dos (${todosData?.open.length ?? 0})'),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (next) => setState(() => _tab = next.single),
            ),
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
              AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              if (showTodos) ...[
                SectionHeader(title: 'To-dos (${activeTodos.length})'),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('library-todo-quick-input'),
                        controller: _todoQuickController,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => unawaited(_addQuickTodo()),
                        decoration: const InputDecoration(
                          hintText: 'Add a to-do…',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    FilledButton.tonal(
                      key: const ValueKey('library-todo-quick-add'),
                      onPressed: _addingTodo
                          ? null
                          : () => unawaited(_addQuickTodo()),
                      child: const Text('Add'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                if (todos.isLoading && todosData == null)
                  const AppSkeleton(
                    label: 'Loading to-dos',
                    child: SkeletonTile(),
                  )
                else if (todos.hasError)
                  AppSurface(
                    tone: AppSurfaceTone.plain,
                    border: true,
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
                  AppSurface(
                    tone: AppSurfaceTone.plain,
                    border: true,
                    radius: AppRadius.lg,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
                      child: Center(
                        child: Text(
                          isSearching ? 'No matching to-dos.' : 'No open to-dos.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  for (final todo in activeTodos)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        bottom: AppSpacing.xs,
                      ),
                      child: _InlineTodoRow(
                        key: ValueKey('library-todo-${todo.id}'),
                        todo: todo,
                        data: todosData!,
                        isDone: false,
                        onToggle: () => unawaited(
                          completeTodoWithUndo(
                            controller: ref.read(plannerControllerProvider),
                            messenger: ScaffoldMessenger.of(context),
                            id: todo.id,
                            title: todo.title,
                          ),
                        ),
                      ),
                    ),
                if (_tab == _NotesSectionTab.todos &&
                    completedTodos.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Completed (${completedTodos.length})',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  for (final todo in completedTodos)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        bottom: AppSpacing.xs,
                      ),
                      child: _InlineTodoRow(
                        key: ValueKey('library-todo-done-${todo.id}'),
                        todo: todo,
                        data: todosData!,
                        isDone: true,
                        onToggle: () => unawaited(_reopenTodo(todo)),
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

    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      radius: AppRadius.md,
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
