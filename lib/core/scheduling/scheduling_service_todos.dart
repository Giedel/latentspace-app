part of 'scheduling_service.dart';

/// To-do operations of [SchedulingService].
mixin _TodoOperations on _SchedulingCore {
  /// Creates a validated todo and returns the stored row.
  ///
  /// [dueAt] is stored as a UTC instant when given. [listId] must be an active
  /// list.
  Future<TodoItem> createTodo({
    required String title,
    String? details,
    DateTime? dueAt,
    String? listId,
  }) async {
    final resolvedTitle = _validateTitle(title);
    if (listId != null) await _requireActiveList(listId);
    final now = _clock();
    final id = _uuid.v4();
    await _todos.insertTodo(
      TodoItemsCompanion.insert(
        id: id,
        title: resolvedTitle,
        details: Value(details),
        dueAt: Value(dueAt?.toUtc()),
        listId: Value(listId),
        createdAt: now,
        updatedAt: now,
      ),
    );
    return _requireTodoRow(id);
  }

  /// Returns the active todo, or null when it is missing or deleted.
  Future<TodoItem?> getTodo(String id) async {
    final todo = await _todos.findById(id);
    if (todo == null || todo.deletedAt != null) return null;
    return todo;
  }

  /// Lists active, not-completed todos in the DAO's due-date order.
  ///
  /// The Planner splits this list into overdue, later and undated entries, so
  /// callers never read the DAO directly. The filter and [limit] run in the
  /// query, so a large completed backlog is never loaded into memory.
  Future<List<TodoItem>> listOpenTodos({int? limit}) async {
    if (limit != null) _validateLimit(limit);
    return _todos.getOpenTodos(limit: limit);
  }

  /// Lists every active todo, done or not.
  Future<List<TodoItem>> listActiveTodos() => _todos.getActiveTodos();

  /// Finds open todos by the words someone used, or by id.
  ///
  /// With [orCompleted], completed ones count when no open one fits.
  Future<WordMatches<TodoItem>> findTodos(
    String words, {
    bool orCompleted = false,
  }) async {
    final byId = await getTodo(words.trim());
    if (byId != null) return (items: [byId], isCertain: true);
    WordMatches<TodoItem> find(List<TodoItem> todos) => WordMatcher.find(
      todos,
      words,
      textOf: (todo) => todo.title,
      dayOf: (todo) => todo.dueAt?.toLocal(),
      today: _clock().toLocal(),
      kindWords: const {'todo', 'todos', 'do', 'dos', 'task', 'list'},
    );
    final open = find(await listOpenTodos());
    if (open.isCertain || !orCompleted) return open;
    final all = find(await listActiveTodos());
    return all.isCertain ? all : open;
  }

  /// Updates the active todo and returns the stored row.
  ///
  /// A null argument leaves that field unchanged. Because null already means
  /// "unchanged", clearing the due date needs [clearDueAt]; setting and
  /// clearing it in the same call is rejected. The same goes for [listId] and
  /// [clearList]. An empty [details] clears the details.
  Future<TodoItem> updateTodo(
    String id, {
    String? title,
    String? details,
    DateTime? dueAt,
    bool clearDueAt = false,
    String? listId,
    bool clearList = false,
  }) async {
    if (clearDueAt && dueAt != null) {
      throw const SchedulingValidationException(
        'Cannot set and clear the due date at once',
      );
    }
    if (clearList && listId != null) {
      throw const SchedulingValidationException(
        'Cannot set and clear the list at once',
      );
    }
    await _requireActiveTodo(id);
    if (listId != null) await _requireActiveList(listId);
    final resolvedTitle = title == null ? null : _validateTitle(title);

    final Value<DateTime?> dueAtValue;
    if (clearDueAt) {
      dueAtValue = const Value(null);
    } else if (dueAt != null) {
      dueAtValue = Value(dueAt.toUtc());
    } else {
      dueAtValue = const Value.absent();
    }

    final rows = await _todos.updateTodo(
      id,
      title: resolvedTitle == null
          ? const Value.absent()
          : Value(resolvedTitle),
      details: _clearable(details),
      dueAt: dueAtValue,
      listId: clearList
          ? const Value(null)
          : listId == null
          ? const Value.absent()
          : Value(listId),
      updatedAt: _clock(),
    );
    if (rows != 1) {
      throw SchedulingValidationException('Todo $id could not be updated');
    }
    return _requireTodoRow(id);
  }

  /// Marks the active todo done and disables its linked reminders.
  ///
  /// Throws [SchedulingValidationException] when the todo is missing,
  /// deleted, or already completed.
  Future<TodoItem> completeTodo(String id) async {
    final todo = await _requireActiveTodo(id);
    if (todo.completedAt != null) {
      throw SchedulingValidationException('Todo $id is already completed');
    }
    final now = _clock();
    await _todos.transaction(() async {
      final rows = await _todos.updateTodo(
        id,
        completedAt: Value(now),
        updatedAt: now,
      );
      if (rows != 1) {
        throw SchedulingValidationException('Todo $id could not be completed');
      }
      for (final reminder in await _reminders.getRemindersForTodo(id)) {
        await _reminders.softDeleteReminder(reminder.id, deletedAt: now);
      }
    });
    return _requireTodoRow(id);
  }

  /// Reopens the completed todo and clears its completion instant.
  ///
  /// Throws [SchedulingValidationException] when the todo is missing,
  /// deleted, or still open.
  Future<TodoItem> reopenTodo(String id) async {
    final todo = await _requireActiveTodo(id);
    if (todo.completedAt == null) {
      throw SchedulingValidationException('Todo $id is not completed');
    }
    final rows = await _todos.updateTodo(
      id,
      completedAt: const Value(null),
      updatedAt: _clock(),
    );
    if (rows != 1) {
      throw SchedulingValidationException('Todo $id could not be reopened');
    }
    return _requireTodoRow(id);
  }

  /// Soft-deletes the todo and its linked active reminders.
  ///
  /// Throws [SchedulingValidationException] when the todo is missing or
  /// already deleted.
  Future<void> deleteTodo(String id) async {
    await _requireActiveTodo(id);
    final now = _clock();
    await _todos.transaction(() async {
      final rows = await _todos.softDeleteTodo(id, deletedAt: now);
      if (rows != 1) {
        throw SchedulingValidationException('Todo $id could not be deleted');
      }
      for (final reminder in await _reminders.getRemindersForTodo(id)) {
        await _reminders.softDeleteReminder(reminder.id, deletedAt: now);
      }
    });
  }

  /// Restores a soft-deleted todo.
  ///
  /// Only the todo is restored; its reminders stay disabled. Throws
  /// [SchedulingValidationException] when the todo is missing or not deleted.
  Future<void> restoreTodo(String id) async {
    final todo = await _todos.findById(id);
    if (todo == null || todo.deletedAt == null) {
      throw SchedulingValidationException('Todo $id was not found');
    }
    final rows = await _todos.restoreTodo(id, updatedAt: _clock());
    if (rows != 1) {
      throw SchedulingValidationException('Todo $id could not be restored');
    }
  }

  /// Erases a soft-deleted to-do for good, with its deleted reminders.
  ///
  /// Throws [SchedulingValidationException] when it is missing or not deleted.
  Future<void> eraseTodo(String id) async {
    await _todos.transaction(() async {
      await _reminders.permanentlyDeleteRemindersOf(todoId: id);
      if (await _todos.permanentlyDeleteTodo(id) != 1) {
        throw SchedulingValidationException('Todo $id was not found');
      }
    });
  }
}
