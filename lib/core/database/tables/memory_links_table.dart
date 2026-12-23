import 'package:drift/drift.dart';

import 'memory_items_table.dart';

/// A typed relationship from one memory to another domain record.
///
/// [targetType] and [targetId] identify the target generically, for example a
/// note or a finance transaction, so a link never depends on the target's
/// table from this schema. Link policy belongs to the Memory service.
@DataClassName('MemoryLink')
class MemoryLinks extends Table {
  TextColumn get id => text()();

  TextColumn get memoryId =>
      text().references(MemoryItems, #id, onDelete: KeyAction.cascade)();

  TextColumn get targetType => text()();

  TextColumn get targetId => text()();

  /// One of `derived_from`, `mentions` or `supersedes`.
  TextColumn get relationship => text().check(
    const CustomExpression<bool>(
      "relationship IN ('derived_from', 'mentions', 'supersedes')",
    ),
  )();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
