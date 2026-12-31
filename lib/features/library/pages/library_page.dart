import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/notes/note_document.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_segmented_tabs.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_fab.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../planner/providers/planner_providers.dart';
import '../../planner/utils/complete_todo.dart';
import '../../todos/providers/todos_providers.dart';
import '../providers/library_providers.dart';
import '../utils/note_editing.dart';
import '../widgets/note_tile.dart';
import 'note_editor_page.dart';

enum _NotesSectionTab { all, notes, todos }

/// A unified checkbox row from either a standalone [TodoItem] or a [Note]
/// checklist line.
class _UnifiedCheckItem {
  const _UnifiedCheckItem({
    required this.key,
    required this.text,
    required this.isDone,
    this.todo,
    this.note,
    this.lineIndex,
  });

  final String key;
  final String text;
  final bool isDone;
  final TodoItem? todo;
  final Note? note;
  final int? lineIndex;
}

/// Notes: personal notes and connected checklist to-dos stored on this device.
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final TextEditingController _searchController = TextEditingController();
  final DetailPaneController _pane = DetailPaneController();
  _NotesSectionTab _tab = _NotesSectionTab.all;
  bool _isGridView = false;
  List<String> _todoOrder = const [];

  /// The open editor, or null while only the list is shown.
  NoteEditorPage? _editor;

  @override
  void initState() {
    super.initState();
    _loadViewPreferences();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _pane.dispose();
    super.dispose();
  }

  Future<void> _loadViewPreferences() async {
    try {
      final settings = ref.read(settingsRepositoryProvider);
      final mode = await settings.getString(PreferenceKeys.notesViewMode);
      final rawOrder = await settings.getString(PreferenceKeys.notesTodoOrder);
      List<String> order = const [];
      if (rawOrder != null && rawOrder.isNotEmpty) {
        final decoded = jsonDecode(rawOrder);
        if (decoded is List) {
          order = [for (final item in decoded) if (item is String) item];
        }
      }
      if (!mounted) return;
      setState(() {
        _isGridView = mode == 'grid';
        _todoOrder = order;
      });
    } catch (_) {
      // Keep default list layout.
    }
  }

  Future<void> _toggleViewMode() async {
    final next = !_isGridView;
    setState(() => _isGridView = next);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.notesViewMode, next ? 'grid' : 'list');
    } catch (_) {
      // Non-blocking UI preference.
    }
  }

  Future<void> _saveTodoOrder(List<String> order) async {
    setState(() => _todoOrder = order);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.notesTodoOrder, jsonEncode(order));
    } catch (_) {
      // Non-blocking UI preference.
    }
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

  Future<void> _toggleNoteCheckbox(Note note, int lineIndex) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final doc = noteDocumentOf(note);
      if (lineIndex < 0 || lineIndex >= doc.lines.length) return;
      final lines = [...doc.lines];
      final current = lines[lineIndex];
      final nextKind = current.kind == NoteLineKind.done
          ? NoteLineKind.todo
          : NoteLineKind.done;
      lines[lineIndex] = NoteLine(
        current.spans,
        kind: nextKind,
        indent: current.indent,
      );
      final updated = NoteDocument(lines);
      await ref
          .read(notesLibraryControllerProvider)
          .updateNote(
            note.id,
            content: updated.plainText,
            richContent: updated.toDelta(),
          );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The checklist item could not be updated.'),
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

  List<_UnifiedCheckItem> _extractUnifiedTodos({
    required List<Note> notes,
    required List<TodoItem> openTodos,
    required List<TodoItem> completedTodos,
    required bool includeCompleted,
    required String query,
  }) {
    final items = <_UnifiedCheckItem>[];
    for (final todo in openTodos) {
      if (query.isEmpty || todo.title.toLowerCase().contains(query)) {
        items.add(
          _UnifiedCheckItem(
            key: 'todo:${todo.id}',
            text: todo.title,
            isDone: false,
            todo: todo,
          ),
        );
      }
    }
    for (final note in notes) {
      final doc = noteDocumentOf(note);
      for (var i = 0; i < doc.lines.length; i++) {
        final line = doc.lines[i];
        final isTodo = line.kind == NoteLineKind.todo;
        final isDone = line.kind == NoteLineKind.done;
        if (!isTodo && !(includeCompleted && isDone)) continue;
        final text = line.text.trim();
        if (text.isEmpty) continue;
        if (query.isNotEmpty && !text.toLowerCase().contains(query)) continue;
        items.add(
          _UnifiedCheckItem(
            key: 'note:${note.id}:$i',
            text: text,
            isDone: isDone,
            note: note,
            lineIndex: i,
          ),
        );
      }
    }
    if (includeCompleted) {
      for (final todo in completedTodos) {
        if (query.isEmpty || todo.title.toLowerCase().contains(query)) {
          items.add(
            _UnifiedCheckItem(
              key: 'todo:${todo.id}',
              text: todo.title,
              isDone: true,
              todo: todo,
            ),
          );
        }
      }
    }
    if (_todoOrder.isNotEmpty) {
      final indexMap = {
        for (var i = 0; i < _todoOrder.length; i++) _todoOrder[i]: i,
      };
      items.sort((a, b) {
        final ia = indexMap[a.key] ?? 1 << 20;
        final ib = indexMap[b.key] ?? 1 << 20;
        return ia.compareTo(ib);
      });
    }
    return items;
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
    ref.listen(activeNotesProvider, (_, next) {
      final noteId = _editor?.noteId;
      if (noteId != null && !next.isLoading) {
        ref.invalidate(noteByIdProvider(noteId));
      }
    });

    final allNotes = notes.value ?? const <Note>[];
    final todosData = todos.value;
    final openItems = _extractUnifiedTodos(
      notes: allNotes,
      openTodos: todosData?.open ?? const <TodoItem>[],
      completedTodos: const <TodoItem>[],
      includeCompleted: false,
      query: query,
    );
    final doneItems = _extractUnifiedTodos(
      notes: allNotes,
      openTodos: const <TodoItem>[],
      completedTodos: todosData?.completed ?? const <TodoItem>[],
      includeCompleted: true,
      query: query,
    ).where((item) => item.isDone).toList();
    final totalOpenCount = _extractUnifiedTodos(
      notes: allNotes,
      openTodos: todosData?.open ?? const <TodoItem>[],
      completedTodos: const <TodoItem>[],
      includeCompleted: false,
      query: '',
    ).length;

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
              const SizedBox(width: AppSpacing.xs),
              IconButton(
                key: const ValueKey('library-view-toggle'),
                tooltip: _isGridView ? 'Row list view' : 'Bento grid view',
                onPressed: _toggleViewMode,
                icon: Icon(
                  _isGridView
                      ? Symbols.view_agenda_rounded
                      : Symbols.grid_view_rounded,
                ),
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
                label: 'To-dos ($totalOpenCount)',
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
                SectionHeader(title: 'To-dos (${openItems.length})'),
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
                else if (openItems.isEmpty &&
                    (_tab != _NotesSectionTab.todos || doneItems.isEmpty))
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
                else if (openItems.isNotEmpty)
                  AppSurface(
                    tone: AppSurfaceTone.plain,
                    elevated: true,
                    radius: AppRadius.lg,
                    padding: const EdgeInsetsDirectional.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: ReorderableListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      itemCount: openItems.length,
                      onReorderItem: (oldIndex, newIndex) {
                        final next = [...openItems];
                        final moved = next.removeAt(oldIndex);
                        next.insert(newIndex, moved);
                        unawaited(
                          _saveTodoOrder([for (final item in next) item.key]),
                        );
                      },
                      itemBuilder: (context, index) {
                        final item = openItems[index];
                        return _MinimalCheckRow(
                          key: ValueKey('unified-todo-${item.key}'),
                          index: index,
                          text: item.text,
                          isDone: false,
                          onToggle: () {
                            if (item.todo case final todo?) {
                              unawaited(
                                completeTodoWithUndo(
                                  controller: ref.read(
                                    plannerControllerProvider,
                                  ),
                                  messenger: ScaffoldMessenger.of(context),
                                  id: todo.id,
                                  title: todo.title,
                                ),
                              );
                            } else if (item.note != null &&
                                item.lineIndex != null) {
                              unawaited(
                                _toggleNoteCheckbox(item.note!, item.lineIndex!),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
                if (_tab == _NotesSectionTab.todos && doneItems.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Completed (${doneItems.length})',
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
                        for (final item in doneItems)
                          _MinimalCheckRow(
                            key: ValueKey('unified-done-${item.key}'),
                            text: item.text,
                            isDone: true,
                            onToggle: () {
                              if (item.todo case final todo?) {
                                unawaited(_reopenTodo(todo));
                              } else if (item.note != null &&
                                  item.lineIndex != null) {
                                unawaited(
                                  _toggleNoteCheckbox(
                                    item.note!,
                                    item.lineIndex!,
                                  ),
                                );
                              }
                            },
                          ),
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
                    if (_isGridView) {
                      return _BentoNotesGrid(
                        notes: items,
                        openNoteId: openNoteId,
                        onOpen: (id) => _openEditor(noteId: id),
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

/// Two-column masonry-style bento grid for Notes (like Google Keep).
class _BentoNotesGrid extends StatelessWidget {
  const _BentoNotesGrid({
    required this.notes,
    required this.openNoteId,
    required this.onOpen,
  });

  final List<Note> notes;
  final String? openNoteId;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final left = <Note>[];
    final right = <Note>[];
    for (var i = 0; i < notes.length; i++) {
      (i.isEven ? left : right).add(notes[i]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.sm,
            children: [
              for (final note in left)
                NoteTile(
                  note: note,
                  isGrid: true,
                  selected: note.id == openNoteId,
                  onTap: () => onOpen(note.id),
                ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.sm,
            children: [
              for (final note in right)
                NoteTile(
                  note: note,
                  isGrid: true,
                  selected: note.id == openNoteId,
                  onTap: () => onOpen(note.id),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Checkbox-text-only row (no subtitle or source label) with optional drag handle.
class _MinimalCheckRow extends StatelessWidget {
  const _MinimalCheckRow({
    super.key,
    required this.text,
    required this.isDone,
    required this.onToggle,
    this.index,
  });

  final String text;
  final bool isDone;
  final VoidCallback onToggle;
  final int? index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.xs,
        AppSpacing.xxs,
        AppSpacing.sm,
        AppSpacing.xxs,
      ),
      child: Row(
        children: [
          Semantics(
            label: isDone ? 'Reopen "$text"' : 'Mark "$text" done',
            child: Checkbox(
              value: isDone,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onChanged: (_) => onToggle(),
            ),
          ),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
                decoration: isDone ? TextDecoration.lineThrough : null,
                color: isDone ? colors.onSurfaceVariant : colors.onSurface,
              ),
            ),
          ),
          if (index != null)
            ReorderableDragStartListener(
              index: index!,
              child: Padding(
                padding: const EdgeInsetsDirectional.all(AppSpacing.xs),
                child: Icon(
                  Symbols.drag_indicator_rounded,
                  size: AppSizes.iconMd,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                ),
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
