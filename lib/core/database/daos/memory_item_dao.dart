import 'package:drift/drift.dart';

import '../app_database.dart';
import '../converters/utc_epoch_millis_converter.dart';
import '../tables/memory_items_table.dart';

part 'memory_item_dao.g.dart';

/// Persistence access for memory items.
///
/// Normalization, de-duplication, revision policy, sensitivity policy and
/// lifecycle transitions belong to the Memory service; this DAO only performs
/// typed reads and writes.
@DriftAccessor(tables: [MemoryItems])
class MemoryItemDao extends DatabaseAccessor<AppDatabase>
    with _$MemoryItemDaoMixin {
  MemoryItemDao(super.db);

  /// Page size used when a caller does not ask for one.
  static const int defaultLimit = 50;

  /// Largest page a caller may ask for.
  static const int maxLimit = 200;

  /// Deterministic ordering: newest update first, then id.
  List<OrderingTerm Function($MemoryItemsTable)> get _newestFirst => [
    (t) => OrderingTerm.desc(t.updatedAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  void _validatePage(int limit, int offset) {
    if (limit < 1 || limit > maxLimit) {
      throw ArgumentError.value(
        limit,
        'limit',
        'Must be between 1 and $maxLimit',
      );
    }
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative');
    }
  }

  Future<void> insertItem(MemoryItemsCompanion item) =>
      into(memoryItems).insert(item);

  /// Returns the item regardless of its soft-delete state, or null.
  Future<MemoryItem?> findById(String id) =>
      (select(memoryItems)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Non-deleted items matching every given filter, newest first.
  ///
  /// Null filters match everything. When [globalOnly] is true, only rows with
  /// a null `workspace_id` match; it cannot be combined with a non-null
  /// [workspaceId]. Deleted items are excluded unless [includeDeleted] is true.
  Future<List<MemoryItem>> getItems({
    String? state,
    String? sensitivity,
    String? kind,
    String? sourceType,
    String? sourceId,
    String? workspaceId,
    bool globalOnly = false,
    bool includeDeleted = false,
    DateTime? notExpiredAt,
    int limit = defaultLimit,
    int offset = 0,
  }) {
    _validatePage(limit, offset);
    if (globalOnly && workspaceId != null) {
      throw ArgumentError('globalOnly cannot be combined with workspaceId');
    }
    final query = select(memoryItems)
      ..where(
        (t) => _matches(
          t,
          state: state,
          sensitivity: sensitivity,
          kind: kind,
          sourceType: sourceType,
          sourceId: sourceId,
          workspaceId: workspaceId,
          globalOnly: globalOnly,
          includeDeleted: includeDeleted,
          notExpiredAt: notExpiredAt,
        ),
      )
      ..orderBy(_newestFirst)
      ..limit(limit, offset: offset);
    return query.get();
  }

  Expression<bool> _matches(
    $MemoryItemsTable t, {
    required String? state,
    required String? sensitivity,
    required String? kind,
    required String? sourceType,
    required String? sourceId,
    required String? workspaceId,
    required bool globalOnly,
    required bool includeDeleted,
    required DateTime? notExpiredAt,
  }) {
    Expression<bool> expression = const Constant(true);
    if (!includeDeleted) expression = expression & t.deletedAt.isNull();
    if (notExpiredAt != null) {
      expression =
          expression &
          (t.expiresAt.isNull() |
              t.expiresAt.isBiggerThanValue(toUtcEpochMillis(notExpiredAt)));
    }
    if (state != null) expression = expression & t.state.equals(state);
    if (sensitivity != null) {
      expression = expression & t.sensitivity.equals(sensitivity);
    }
    if (kind != null) expression = expression & t.kind.equals(kind);
    if (sourceType != null) {
      expression = expression & t.sourceType.equals(sourceType);
    }
    if (sourceId != null) expression = expression & t.sourceId.equals(sourceId);
    if (globalOnly) {
      expression = expression & t.workspaceId.isNull();
    } else if (workspaceId != null) {
      expression = expression & t.workspaceId.equals(workspaceId);
    }
    return expression;
  }

  /// Active, non-deleted items with one sensitivity level, newest first.
  ///
  /// This is the retrieval query shape: it is backed by
  /// `(state, sensitivity, updated_at)`. Exposed so a test can assert the
  /// query plan.
  SimpleSelectStatement<$MemoryItemsTable, MemoryItem> buildRetrievalQuery({
    required String sensitivity,
    int limit = defaultLimit,
    int offset = 0,
  }) {
    _validatePage(limit, offset);
    return select(memoryItems)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.state.equals('active') &
            t.sensitivity.equals(sensitivity),
      )
      ..orderBy(_newestFirst)
      ..limit(limit, offset: offset);
  }

  /// Runs the retrieval query shape, newest first.
  Future<List<MemoryItem>> getRetrievalCandidates({
    required String sensitivity,
    int limit = defaultLimit,
    int offset = 0,
  }) => buildRetrievalQuery(
    sensitivity: sensitivity,
    limit: limit,
    offset: offset,
  ).get();

  /// Non-deleted items with [memoryKey], newest first. Backed by the partial
  /// index that only covers non-deleted rows.
  Future<List<MemoryItem>> findActiveByMemoryKey(
    String memoryKey, {
    int limit = defaultLimit,
    int offset = 0,
  }) {
    _validatePage(limit, offset);
    return (select(memoryItems)
          ..where((t) => t.deletedAt.isNull() & t.memoryKey.equals(memoryKey))
          ..orderBy(_newestFirst)
          ..limit(limit, offset: offset))
        .get();
  }

  /// Non-deleted items with [contentHash], newest first. Backed by the partial
  /// index that only covers non-deleted rows.
  Future<List<MemoryItem>> findActiveByContentHash(
    String contentHash, {
    int limit = defaultLimit,
    int offset = 0,
  }) {
    _validatePage(limit, offset);
    return (select(memoryItems)
          ..where(
            (t) => t.deletedAt.isNull() & t.contentHash.equals(contentHash),
          )
          ..orderBy(_newestFirst)
          ..limit(limit, offset: offset))
        .get();
  }

  /// Writes [changes] to a non-deleted item. Returns 0 when the row is missing
  /// or deleted.
  Future<int> updateItem(String id, MemoryItemsCompanion changes) => (update(
    memoryItems,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(changes);

  /// Records a retrieval without changing the item's content timestamps.
  ///
  /// Returns 0 when the row is missing or deleted.
  Future<int> markAccessed(String id, {required DateTime accessedAt}) =>
      (update(memoryItems)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .write(MemoryItemsCompanion(lastAccessedAt: Value(accessedAt)));

  /// Marks a non-deleted item deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteItem(String id, {required DateTime deletedAt}) =>
      (update(
        memoryItems,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
        MemoryItemsCompanion(
          deletedAt: Value(deletedAt),
          updatedAt: Value(deletedAt),
        ),
      );

  /// Soft-deleted items, most recently deleted first.
  ///
  /// Returns global items plus those of [workspaceId]. Another workspace's
  /// items are never included.
  Future<List<MemoryItem>> getDeletedItems({
    String? workspaceId,
    int limit = defaultLimit,
    int offset = 0,
  }) {
    _validatePage(limit, offset);
    return (select(memoryItems)
          ..where((t) {
            final visible = workspaceId == null
                ? t.workspaceId.isNull()
                : t.workspaceId.isNull() | t.workspaceId.equals(workspaceId);
            return t.deletedAt.isNotNull() & visible;
          })
          ..orderBy([
            (t) => OrderingTerm.desc(t.deletedAt),
            (t) => OrderingTerm.asc(t.id),
          ])
          ..limit(limit, offset: offset))
        .get();
  }

  /// Clears the soft-delete marker. Returns 0 when the item is missing or
  /// already active.
  Future<int> restoreItem(String id, {required DateTime updatedAt}) =>
      (update(
        memoryItems,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
        MemoryItemsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(updatedAt),
        ),
      );

  /// Permanently removes one item. Tags, links and events cascade. Callers own
  /// retention decisions.
  Future<int> permanentlyDeleteItem(String id) =>
      (delete(memoryItems)..where((t) => t.id.equals(id))).go();
}
