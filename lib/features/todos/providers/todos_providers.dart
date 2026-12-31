import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/database/database_providers.dart';
import '../../planner/providers/planner_providers.dart';

/// Every to-do, with the lists they are in.
class TodosData {
  TodosData({
    required List<TodoItem> todos,
    required this.lists,
    required this.now,
  }) : open = [
         for (final todo in todos)
           if (todo.completedAt == null) todo,
       ]..sort(_byDueDate),
       completed = [
         for (final todo in todos)
           if (todo.completedAt != null) todo,
       ]..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));

  /// The earliest due date first, and to-dos without one last, oldest first.
  final List<TodoItem> open;

  /// The one done last first.
  final List<TodoItem> completed;
  final List<TodoList> lists;
  final DateTime now;

  static int _byDueDate(TodoItem a, TodoItem b) {
    final (dueA, dueB) = (a.dueAt, b.dueAt);
    final byDue = switch ((dueA, dueB)) {
      (final a?, final b?) => a.compareTo(b),
      (null, null) => 0,
      (null, _) => 1,
      (_, null) => -1,
    };
    return byDue != 0 ? byDue : a.createdAt.compareTo(b.createdAt);
  }

  bool isOverdue(TodoItem todo) =>
      todo.completedAt == null && (todo.dueAt?.isBefore(now) ?? false);

  int get overdueCount => open.where(isOverdue).length;

  /// The list of [todo], or null when it is in none or its list was deleted.
  TodoList? listOf(TodoItem todo) {
    for (final list in lists) {
      if (list.id == todo.listId) return list;
    }
    return null;
  }
}

final todosProvider = FutureProvider.autoDispose<TodosData>((ref) async {
  ref.reloadWhenChanged((database) => [database.todoItems, database.todoLists]);
  final service = ref.watch(schedulingServiceProvider);
  final now = ref.watch(plannerClockProvider)();
  return TodosData(
    todos: await service.listActiveTodos(),
    lists: await service.listTodoLists(),
    now: now,
  );
});
