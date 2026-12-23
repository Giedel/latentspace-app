import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';
import 'memory_items_table.dart';

/// One audit entry in a memory's history.
///
/// Events are append-only: the Memory service writes them together with the
/// change they describe. [priorValue] and [newValue] keep the value before and
/// after the change, and [detailJson] holds extra structured context.
@DataClassName('MemoryEvent')
class MemoryEvents extends Table {
  TextColumn get id => text()();

  TextColumn get memoryId =>
      text().references(MemoryItems, #id, onDelete: KeyAction.cascade)();

  /// One of `created`, `updated`, `corrected`, `superseded`, `deleted`,
  /// `restored`, `suspended`, `orphaned` or `purged`.
  TextColumn get action => text().check(
    const CustomExpression<bool>(
      "action IN ('created', 'updated', 'corrected', 'superseded', "
      "'deleted', 'restored', 'suspended', 'orphaned', 'purged')",
    ),
  )();

  /// One of `user`, `agent` or `system`.
  TextColumn get actor => text().check(
    const CustomExpression<bool>("actor IN ('user', 'agent', 'system')"),
  )();

  TextColumn get priorValue => text().nullable()();

  TextColumn get newValue => text().nullable()();

  TextColumn get detailJson => text().nullable()();

  IntColumn get at => integer().map(const UtcEpochMillisConverter())();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
