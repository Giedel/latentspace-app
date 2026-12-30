import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/scheduling/scheduling_service.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../planner/models/planner_item.dart';
import '../../planner/providers/planner_providers.dart';
import '../../planner/utils/complete_todo.dart';
import '../../planner/widgets/planner_item_sheet.dart';
import '../providers/todos_providers.dart';
import '../widgets/todo_list_dialog.dart';
import '../widgets/todo_tile.dart';

/// The to-dos as a page of their own, or as a dialog on a large window.
Route<void> todosRoute({required bool isWide}) => isWide
    ? AppDialogRoute<void>(
        destination: ApplicationDestinationId.todos,
        builder: (context) {
          const page = _DialogMessages(child: TodosPage());
          // The window can become small while the dialog is open.
          return TwoPaneLayout.isWide(context)
              ? Dialog(
                  clipBehavior: Clip.antiAlias,
                  constraints: const BoxConstraints(
                    maxWidth: _dialogWidth,
                    maxHeight: _dialogHeight,
                  ),
                  child: page,
                )
              : const Dialog.fullscreen(child: page);
        },
      )
    : AppPageRoute<void>(
        destination: ApplicationDestinationId.todos,
        builder: (_) => const TodosPage(),
      );

const double _dialogWidth = 640;
const double _dialogHeight = 760;

Future<void> openTodosPage(BuildContext context) =>
    Navigator.of(context)
        .push(todosRoute(isWide: TwoPaneLayout.isWide(context)));

/// Shows messages inside the dialog instead of on the page behind it.
class _DialogMessages extends StatelessWidget {
  const _DialogMessages({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(child: child);
}

/// Every to-do: add, complete, edit, and sort them into lists.
class TodosPage extends ConsumerStatefulWidget {
  const TodosPage({super.key});

  @override
  ConsumerState<TodosPage> createState() => _TodosPageState();
}

enum _ListAction { rename, delete }

class _TodosPageState extends ConsumerState<TodosPage> {
  final _title = TextEditingController();
  final _titleFocus = FocusNode();

  /// The list that is shown, or null for all to-dos.
  String? _listId;
  bool _showsCompleted = false;
  bool _isAdding = false;

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _say(String message, {SnackBarAction? action}) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message), action: action));

  Future<void> _add(String? listId) async {
    final title = _title.text.trim();
    if (title.isEmpty) return _titleFocus.requestFocus();
    if (_isAdding) return;
    setState(() => _isAdding = true);
    try {
      await ref
          .read(schedulingServiceProvider)
          .createTodo(title: title, listId: listId);
      if (!mounted) return;
      _title.clear();
      // Ready for the next one.
      _titleFocus.requestFocus();
    } catch (_) {
      if (mounted) {
        _say('The to-do could not be added. Your text is still here.');
      }
    } finally {
      if (mounted) setState(() => _isAdding = false);
    }
  }

  Future<void> _toggle(TodoItem todo) async {
    final controller = ref.read(plannerControllerProvider);
    if (todo.completedAt == null) {
      await completeTodoWithUndo(
        controller: controller,
        messenger: ScaffoldMessenger.of(context),
        id: todo.id,
        title: todo.title,
      );
      return;
    }
    try {
      await controller.reopenTodo(todo.id);
      unawaited(AppHaptics.success());
    } catch (_) {
      if (mounted) _say('The to-do could not be reopened. Nothing changed.');
    }
  }

  Future<void> _edit(TodoItem todo) async {
    final entry = PlannerEntry.fromTodo(todo);
    final PlannerDraft? draft;
    try {
      draft = await ref.read(plannerControllerProvider).loadDraft(entry);
    } catch (_) {
      if (mounted) _say('This to-do could not be opened. Nothing was changed.');
      return;
    }
    if (!mounted) return;
    if (draft == null) return _say('This to-do is no longer available.');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) =>
          PlannerItemSheet(draft: draft, onDelete: () => _delete(entry)),
    );
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('todos-delete-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  /// Asks, then deletes. Returns whether the to-do is gone.
  Future<bool> _delete(PlannerEntry entry) async {
    final confirmed = await _confirm(
      title: 'Delete to-do?',
      message: '"${entry.title}" and its reminders will be removed.',
      action: 'Delete',
    );
    if (!confirmed || !mounted) return false;
    final service = ref.read(schedulingServiceProvider);
    try {
      await ref.read(plannerControllerProvider).delete(entry);
    } catch (_) {
      if (mounted) _say('The to-do could not be deleted. Nothing was removed.');
      return false;
    }
    unawaited(AppHaptics.deleted());
    if (mounted) {
      _sayDeleted(entry.title, undo: () => service.restoreTodo(entry.sourceId));
    }
    return true;
  }

  void _sayDeleted(String name, {required Future<void> Function() undo}) {
    final messenger = ScaffoldMessenger.of(context);
    _say(
      '"$name" deleted.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          try {
            await undo();
          } catch (_) {
            if (!messenger.mounted) return;
            messenger.showSnackBar(
              SnackBar(content: Text('"$name" could not be restored.')),
            );
          }
        },
      ),
    );
  }

  Future<void> _createList() async {
    final list = await showTodoListDialog(context);
    if (list != null && mounted) setState(() => _listId = list.id);
  }

  Future<void> _deleteList(TodoList list) async {
    final confirmed = await _confirm(
      title: 'Delete list?',
      message:
          'The list "${list.name}" will be removed. Its to-dos stay under All.',
      action: 'Delete list',
    );
    if (!confirmed || !mounted) return;
    final service = ref.read(schedulingServiceProvider);
    try {
      await service.deleteList(list.id);
    } catch (_) {
      if (mounted) _say('The list could not be deleted. Nothing was removed.');
      return;
    }
    unawaited(AppHaptics.deleted());
    if (!mounted) return;
    setState(() => _listId = null);
    _sayDeleted(list.name, undo: () => service.restoreList(list.id));
  }

  @override
  Widget build(BuildContext context) {
    final todos = ref.watch(todosProvider);
    TodoList? selected;
    for (final list in todos.value?.lists ?? const <TodoList>[]) {
      if (list.id == _listId) selected = list;
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('To-dos'),
        leading: ModalRoute.of(context) is PopupRoute
            ? const CloseButton()
            : null,
        actions: [
          if (selected case final list?)
            PopupMenuButton<_ListAction>(
              key: const ValueKey('todo-list-menu'),
              tooltip: 'Actions for the list ${list.name}',
              icon: const Icon(Symbols.more_vert_rounded),
              onSelected: (action) => switch (action) {
                _ListAction.rename => showTodoListDialog(context, list: list),
                _ListAction.delete => _deleteList(list),
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: _ListAction.rename,
                  child: Text('Rename list'),
                ),
                PopupMenuItem(
                  value: _ListAction.delete,
                  child: Text('Delete list'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: todos.when(
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          loading: () => const SkeletonList(lines: 2, label: 'Loading to-dos'),
          error: (_, _) => Center(
            child: SingleChildScrollView(
              child: EmptyState(
                icon: Symbols.error_rounded,
                title: 'To-dos are unavailable',
                message:
                    'Something went wrong while loading your to-dos. They '
                    'were not changed.',
                action: TextButton(
                  onPressed: () => ref.invalidate(todosProvider),
                  child: const Text('Try again'),
                ),
              ),
            ),
          ),
          data: (data) => _content(data, selected),
        ),
      ),
    );
  }

  Widget _content(TodosData data, TodoList? selected) {
    bool isShown(TodoItem todo) =>
        selected == null || todo.listId == selected.id;
    final open = data.open.where(isShown).toList();
    final completed = data.completed.where(isShown).toList();
    final rows = <Widget>[
      _addField(selected),
      _listChips(data.lists, selected),
      if (open.isEmpty)
        EmptyState(
          icon: Symbols.checklist_rounded,
          title: completed.isEmpty ? 'No to-dos yet' : 'All done',
          message: completed.isEmpty
              ? 'Add the first one above. It appears here, and in the '
                    'Calendar when it has a due date.'
              : 'Nothing is open${selected == null ? '' : ' in this list'}.',
        ),
    ];
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxxl,
      ),
      itemCount:
          rows.length +
          open.length +
          (completed.isEmpty ? 0 : 1) +
          (_showsCompleted ? completed.length : 0),
      itemBuilder: (context, index) {
        if (index < rows.length) return rows[index];
        var at = index - rows.length;
        if (at < open.length) return _tile(open[at], data);
        at -= open.length;
        if (at == 0) return _completedHeader(completed.length);
        return _tile(completed[at - 1], data);
      },
    );
  }

  Widget _tile(TodoItem todo, TodosData data) => Padding(
    key: ValueKey('todo-${todo.id}'),
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: TodoTile(
      todo: todo,
      data: data,
      onToggle: () => _toggle(todo),
      onTap: todo.completedAt == null ? () => _edit(todo) : null,
    ),
  );

  Widget _addField(TodoList? selected) => TextField(
    key: const ValueKey('todo-add-field'),
    controller: _title,
    focusNode: _titleFocus,
    maxLength: SchedulingService.maxTitleLength,
    textCapitalization: TextCapitalization.sentences,
    textInputAction: TextInputAction.done,
    // Keeps the keyboard open for the next one.
    onEditingComplete: () {},
    onSubmitted: (_) => _add(selected?.id),
    decoration: InputDecoration(
      hintText: selected == null ? 'Add a to-do' : 'Add to ${selected.name}',
      counterText: '',
      suffixIcon: IconButton(
        key: const ValueKey('todo-add'),
        tooltip: 'Add to-do',
        onPressed: _isAdding ? null : () => _add(selected?.id),
        icon: const Icon(Symbols.add_rounded),
      ),
    ),
  );

  Widget _listChips(List<TodoList> lists, TodoList? selected) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: AppSpacing.sm,
        children: [
          ChoiceChip(
            key: const ValueKey('todo-list-all'),
            label: const Text('All'),
            selected: selected == null,
            onSelected: (_) => setState(() => _listId = null),
          ),
          for (final list in lists)
            ChoiceChip(
              key: ValueKey('todo-list-${list.id}'),
              label: Text(list.name),
              selected: list.id == selected?.id,
              onSelected: (_) => setState(() => _listId = list.id),
            ),
          ActionChip(
            key: const ValueKey('todo-list-new'),
            avatar: const Icon(Symbols.add_rounded),
            label: const Text('New list'),
            onPressed: _createList,
          ),
        ],
      ),
    ),
  );

  Widget _completedHeader(int count) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      key: const ValueKey('todos-completed'),
      onPressed: () => setState(() => _showsCompleted = !_showsCompleted),
      icon: Icon(
        _showsCompleted
            ? Symbols.expand_less_rounded
            : Symbols.expand_more_rounded,
      ),
      label: Text(
        'Completed ($count)',
        semanticsLabel: '${_showsCompleted ? 'Hide' : 'Show'} $count completed',
      ),
    ),
  );
}
