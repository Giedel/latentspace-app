/// What kind of thing a [TrashItem] was before it was deleted.
enum TrashKind {
  note,
  event,
  reminder,
  todo,
  todoList,
  transaction,
  budget,
  bill,
  goal,
  category,
  memory,
}

/// One deleted item that can still be restored.
class TrashItem {
  const TrashItem({
    required this.kind,
    required this.id,
    required this.title,
    required this.deletedAt,
    required this.erasedAt,
  });

  final TrashKind kind;
  final String id;
  final String title;
  final DateTime deletedAt;

  /// When the item is erased for good, unless it is restored first.
  final DateTime erasedAt;
}

/// Everything in the trash, newest deletion first.
class TrashContents {
  const TrashContents({required this.items, this.unavailable = const {}});

  final List<TrashItem> items;

  /// Kinds that could not be read. The other kinds are still in [items].
  final Set<TrashKind> unavailable;
}

/// Why an item could not be restored or erased.
enum TrashProblem {
  /// The item is not in the trash any more.
  notInTrash,

  /// Something active already takes its place, such as another budget for the
  /// same category.
  conflict,

  /// The memory is past its expiry date.
  expired,

  /// The event, to-do or category it belongs to is deleted too.
  parentDeleted,

  /// The change failed for another reason. Nothing was changed.
  failed,
}

class TrashException implements Exception {
  const TrashException(this.problem);

  final TrashProblem problem;

  @override
  String toString() => 'TrashException(${problem.name})';
}
