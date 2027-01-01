part of 'scheduling_service.dart';

/// To-do list operations of [SchedulingService].
///
/// Active lists have different names, whatever the case of their letters, so
/// the user and the assistant can tell them apart by name.
mixin _ListOperations on _SchedulingCore {
  /// Lists active to-do lists by name.
  Future<List<TodoList>> listTodoLists() => _lists.getActiveLists();

  /// The active list called [name], ignoring case, or null.
  Future<TodoList?> findListByName(String name) async {
    final wanted = name.trim().toLowerCase();
    for (final list in await _lists.getActiveLists()) {
      if (list.name.toLowerCase() == wanted) return list;
    }
    return null;
  }

  /// Returns the active list, or null when it is missing or deleted.
  Future<TodoList?> getList(String id) async {
    final list = await _lists.findById(id);
    return list == null || list.deletedAt != null ? null : list;
  }

  /// Finds active lists by the words someone used, or by id.
  Future<WordMatches<TodoList>> findLists(String words) async {
    final byId = await getList(words.trim());
    if (byId != null) return (items: [byId], isCertain: true);
    return WordMatcher.find(
      await _lists.getActiveLists(),
      words,
      textOf: (list) => list.name,
      today: _clock().toLocal(),
      kindWords: const {'list', 'todo', 'to', 'do'},
    );
  }

  /// Creates a list. Throws [ListNameTakenException] for a name in use.
  Future<TodoList> createList(String name, {String? id}) async {
    final resolved = _validateListName(name);
    final now = _clock();
    final newId = id ?? _uuid.v4();
    return _lists.transaction(() async {
      await _requireFreeName(resolved);
      await _lists.insertList(
        TodoListsCompanion.insert(
          id: newId,
          name: resolved,
          createdAt: now,
          updatedAt: now,
        ),
      );
      return _requireActiveList(newId);
    });
  }

  /// Renames the active list. Throws [ListNameTakenException] when another
  /// list has the name.
  Future<TodoList> renameList(String id, String name) async {
    final resolved = _validateListName(name);
    return _lists.transaction(() async {
      await _requireActiveList(id);
      await _requireFreeName(resolved, except: id);
      await _lists.updateList(
        id,
        TodoListsCompanion(name: Value(resolved), updatedAt: Value(_clock())),
      );
      return _requireActiveList(id);
    });
  }

  /// Soft-deletes the active list. Its to-dos stay and are in no list, until
  /// the list is restored.
  Future<void> deleteList(String id) async {
    await _requireActiveList(id);
    await _lists.softDeleteList(id, deletedAt: _clock());
  }

  /// Restores a soft-deleted list, and with it which to-dos were in it.
  ///
  /// Throws [ListNameTakenException] when a newer list has its name.
  Future<void> restoreList(String id) async {
    await _lists.transaction(() async {
      final list = await _lists.findById(id);
      if (list == null || list.deletedAt == null) {
        throw SchedulingValidationException('List $id was not found');
      }
      await _requireFreeName(list.name);
      await _lists.restoreList(id, updatedAt: _clock());
    });
  }

  /// Erases a soft-deleted list for good. Its to-dos stay.
  Future<void> eraseList(String id) async {
    if (await _lists.permanentlyDeleteList(id) != 1) {
      throw SchedulingValidationException('List $id was not found');
    }
  }

  String _validateListName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        trimmed.length > SchedulingService.maxListNameLength) {
      throw const SchedulingValidationException(
        'A list name must contain 1-${SchedulingService.maxListNameLength} '
        'characters',
      );
    }
    return trimmed;
  }

  Future<void> _requireFreeName(String name, {String? except}) async {
    final wanted = name.toLowerCase();
    for (final list in await _lists.getActiveLists()) {
      if (list.id != except && list.name.toLowerCase() == wanted) {
        throw const ListNameTakenException();
      }
    }
  }
}
