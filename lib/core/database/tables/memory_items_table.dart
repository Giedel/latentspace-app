import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';
import 'workspaces_table.dart';

/// One durable memory the assistant can recall later.
///
/// [workspaceId] scopes a memory to a workspace; null means the memory is
/// global to the app. Rows are soft-deleted ([deletedAt]), so
/// `deleted_at IS NULL` means the row still exists for retention and audit.
/// Normalization, de-duplication, revision policy and sensitivity policy
/// belong to the Memory service; this table only enforces storage shape.
@DataClassName('MemoryItem')
class MemoryItems extends Table {
  TextColumn get id => text()();

  TextColumn get workspaceId => text().nullable().references(
    Workspaces,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// One of `fact`, `preference`, `routine`, `profile`, `note_knowledge`,
  /// `research_knowledge`, `finance_rule` or `custom`.
  TextColumn get kind => text().check(
    const CustomExpression<bool>(
      "kind IN ('fact', 'preference', 'routine', 'profile', "
      "'note_knowledge', 'research_knowledge', 'finance_rule', 'custom')",
    ),
  )();

  /// Normalized topic key used for de-duplication.
  TextColumn get memoryKey => text().nullable()();

  /// The remembered value. The table caps it at 4,000 characters; the Memory
  /// service enforces the tighter 2,000 character product limit.
  TextColumn get value => text().withLength(max: 4000)();

  /// One of `user`, `notes`, `scheduling`, `finance`, `research` or
  /// `conversation`.
  TextColumn get sourceType => text().check(
    const CustomExpression<bool>(
      "source_type IN ('user', 'notes', 'scheduling', 'finance', "
      "'research', 'conversation')",
    ),
  )();

  TextColumn get sourceId => text().nullable()();

  TextColumn get sourceLabel => text().nullable()();

  /// `user` when the user stated it, `agent` when the assistant inferred it.
  TextColumn get origin => text().check(
    const CustomExpression<bool>("origin IN ('user', 'agent')"),
  )();

  /// One of `normal`, `sensitive` or `restricted`.
  TextColumn get sensitivity => text().check(
    const CustomExpression<bool>(
      "sensitivity IN ('normal', 'sensitive', 'restricted')",
    ),
  )();

  /// Confidence in the remembered value, from 0.0 to 1.0.
  RealColumn get confidence => real().check(
    const CustomExpression<bool>('confidence >= 0.0 AND confidence <= 1.0'),
  )();

  /// Revision number of this memory, starting at 1.
  IntColumn get revision => integer()
      .withDefault(const Constant(1))
      .check(const CustomExpression<bool>('revision >= 1'))();

  /// SHA-256 of the normalized value.
  TextColumn get contentHash => text()();

  /// One of `active`, `suspended` or `orphaned`.
  TextColumn get state => text().check(
    const CustomExpression<bool>(
      "state IN ('active', 'suspended', 'orphaned')",
    ),
  )();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get lastAccessedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  IntColumn get expiresAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
