import 'package:drift/drift.dart';

import 'memory_items_table.dart';

/// A free-form tag attached to one memory.
///
/// The composite primary key allows a tag to appear at most once per memory.
/// Tag normalization and vocabulary policy belong to the Memory service.
@DataClassName('MemoryTag')
class MemoryTags extends Table {
  TextColumn get memoryId =>
      text().references(MemoryItems, #id, onDelete: KeyAction.cascade)();

  TextColumn get tag => text()();

  @override
  Set<Column<Object>> get primaryKey => {memoryId, tag};
}
