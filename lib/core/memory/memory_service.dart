import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/converters/utc_epoch_millis_converter.dart';
import '../database/daos/memory_event_dao.dart';
import '../database/daos/memory_item_dao.dart';
import '../database/daos/memory_link_dao.dart';
import '../database/daos/memory_tag_dao.dart';
import '../database/repositories/settings_repository.dart';
import '../data/domain_data_change.dart';
import 'memory_errors.dart';
import 'memory_models.dart';
import 'memory_policy.dart';

part 'memory_service_contribute.dart';
part 'memory_service_lifecycle.dart';
part 'memory_service_query.dart';
part 'memory_service_retention.dart';

/// Shared state and helpers of the memory operations.
///
/// The operations are split into mixins by area; this one holds the DAOs, the
/// injected clock and policy, and the audit and quota helpers they share.
mixin _MemoryCore {
  MemoryItemDao get _items;
  MemoryTagDao get _tags;
  MemoryLinkDao get _links;
  MemoryEventDao get _events;
  SettingsRepository get _settings;
  Uuid get _uuid;
  DateTime Function() get _clock;
  MemoryPolicy get _policy;
  DomainDataChangePublisher? get _onChanged;

  void _publishMemoryChange(DomainDataOperation operation, [String? targetId]) {
    _onChanged?.call(
      DomainDataChange(
        category: DomainDataCategory.memory,
        operation: operation,
        targetId: targetId,
      ),
    );
  }

  /// Reads one memory or fails when it does not exist.
  Future<MemoryItem> _requireItem(String id) async {
    final item = await _items.findById(id);
    if (item == null) {
      throw MemoryException(
        MemoryErrorCode.memoryNotFound,
        'Memory not found',
        memoryId: id,
      );
    }
    return item;
  }

  /// Reads one memory that is not soft-deleted.
  Future<MemoryItem> _requireLiveItem(String id) async {
    final item = await _requireItem(id);
    if (item.deletedAt != null) {
      throw MemoryException(
        MemoryErrorCode.memoryDeleted,
        'Memory is deleted',
        memoryId: id,
      );
    }
    return item;
  }

  /// Appends one audit event. Callers pass the operation timestamp so every
  /// row of one operation shares it.
  Future<void> _recordEvent({
    required String memoryId,
    required MemoryEventAction action,
    required MemoryEventActor actor,
    required DateTime at,
    String? priorValue,
    String? newValue,
    Map<String, Object?>? detail,
  }) {
    return _events.insertEvent(
      MemoryEventsCompanion.insert(
        id: _uuid.v4(),
        memoryId: memoryId,
        action: action.wire,
        actor: actor.wire,
        priorValue: priorValue == null
            ? const Value.absent()
            : Value(priorValue),
        newValue: newValue == null ? const Value.absent() : Value(newValue),
        detailJson: detail == null
            ? const Value.absent()
            : Value(jsonEncode(detail)),
        at: at,
      ),
    );
  }

  /// Counts active, non-deleted memories.
  Future<int> _activeItemCount() async {
    final table = _items.attachedDatabase.memoryItems;
    final countExpression = table.id.count();
    final query = _items.attachedDatabase.selectOnly(table)
      ..addColumns([countExpression])
      ..where(
        table.deletedAt.isNull() & table.state.equals(MemoryState.active.wire),
      );
    final row = await query.getSingle();
    return row.read(countExpression) ?? 0;
  }

  /// Reads the configured retention limits.
  ///
  /// Missing, malformed or out-of-range values fall back to the defaults. The
  /// bounds keep day windows at least one day and far below `Duration`
  /// overflow, and keep the revision count and quota cap non-negative.
  Future<MemoryRetentionSettings> _loadRetentionSettings() async {
    Future<int> read(
      String key,
      int fallback, {
      required int min,
      required int max,
    }) async {
      final raw = await _settings.getString(key);
      if (raw == null) return fallback;
      final parsed = int.tryParse(raw.trim());
      if (parsed == null || parsed < min || parsed > max) return fallback;
      return parsed;
    }

    return MemoryRetentionSettings(
      derivedMemoryDays: await read(
        MemorySettingKeys.derivedMemoryDays,
        MemoryRetentionSettings.defaultDerivedMemoryDays,
        min: MemoryRetentionSettings.minDayWindow,
        max: MemoryRetentionSettings.maxDayWindow,
      ),
      deletedMemoryDays: await read(
        MemorySettingKeys.deletedMemoryDays,
        MemoryRetentionSettings.defaultDeletedMemoryDays,
        min: MemoryRetentionSettings.minDayWindow,
        max: MemoryRetentionSettings.maxDayWindow,
      ),
      revisionKeepCount: await read(
        MemorySettingKeys.revisionKeepCount,
        MemoryRetentionSettings.defaultRevisionKeepCount,
        min: MemoryRetentionSettings.minRevisionKeepCount,
        max: MemoryRetentionSettings.maxRevisionKeepCount,
      ),
      revisionKeepDays: await read(
        MemorySettingKeys.revisionKeepDays,
        MemoryRetentionSettings.defaultRevisionKeepDays,
        min: MemoryRetentionSettings.minDayWindow,
        max: MemoryRetentionSettings.maxDayWindow,
      ),
      activeItemSoftCap: await read(
        MemorySettingKeys.activeItemSoftCap,
        MemoryRetentionSettings.defaultActiveItemSoftCap,
        min: MemoryRetentionSettings.minActiveItemSoftCap,
        max: MemoryRetentionSettings.maxActiveItemSoftCap,
      ),
    );
  }

  /// Reads retention settings and maps a DB read failure to a typed error.
  Future<MemoryRetentionSettings> _loadRetentionSettingsOrThrow() async {
    try {
      return await _loadRetentionSettings();
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Every non-deleted memory with [key], paged past the DAO page size.
  Future<List<MemoryItem>> _activeItemsByKey(String key) async {
    final items = <MemoryItem>[];
    var offset = 0;
    while (true) {
      final page = await _items.findActiveByMemoryKey(
        key,
        limit: MemoryQuery.maxLimit,
        offset: offset,
      );
      items.addAll(page);
      if (page.length < MemoryQuery.maxLimit) break;
      offset += page.length;
    }
    return items;
  }

  /// Every non-deleted memory with [hash], paged past the DAO page size.
  Future<List<MemoryItem>> _activeItemsByHash(String hash) async {
    final items = <MemoryItem>[];
    var offset = 0;
    while (true) {
      final page = await _items.findActiveByContentHash(
        hash,
        limit: MemoryQuery.maxLimit,
        offset: offset,
      );
      items.addAll(page);
      if (page.length < MemoryQuery.maxLimit) break;
      offset += page.length;
    }
    return items;
  }

  /// The subset of [items] that belong to [workspaceId] (null is global).
  List<MemoryItem> _filterWorkspace(
    Iterable<MemoryItem> items,
    String? workspaceId,
  ) => [
    for (final item in items)
      if (item.workspaceId == workspaceId) item,
  ];

  /// The first non-deleted memory with [key] in [workspaceId], if any.
  Future<MemoryItem?> _findActiveInWorkspaceByKey(
    String key,
    String? workspaceId,
  ) async {
    for (final item in await _activeItemsByKey(key)) {
      if (item.workspaceId == workspaceId) return item;
    }
    return null;
  }

  /// The first non-deleted memory with [hash] in [workspaceId], if any.
  Future<MemoryItem?> _findActiveInWorkspaceByHash(
    String hash,
    String? workspaceId,
  ) async {
    for (final item in await _activeItemsByHash(hash)) {
      if (item.workspaceId == workspaceId) return item;
    }
    return null;
  }

  /// Raises stored sensitivity to [desired] when required and records an
  /// `updated` event. It never lowers sensitivity and never touches content,
  /// revision or deletion fields.
  Future<MemoryItem> _raiseSensitivityIfNeeded({
    required MemoryItem item,
    required MemorySensitivity desired,
    required MemoryEventActor actor,
    required DateTime at,
  }) async {
    final stored =
        MemorySensitivity.fromWire(item.sensitivity) ??
        MemorySensitivity.normal;
    if (desired.rank <= stored.rank) return item;
    await _items.updateItem(
      item.id,
      MemoryItemsCompanion(
        sensitivity: Value(desired.wire),
        updatedAt: Value(at),
      ),
    );
    await _recordEvent(
      memoryId: item.id,
      action: MemoryEventAction.updated,
      actor: actor,
      at: at,
      detail: {'reason': 'sensitivity_raised', 'sensitivity': desired.wire},
    );
    final updated = await _items.findById(item.id);
    if (updated == null) _storageFailure();
    return updated;
  }

  /// The current quota state under [settings].
  Future<MemoryQuotaState> _quotaState(MemoryRetentionSettings settings) async {
    return MemoryQuotaState(
      activeItems: await _activeItemCount(),
      softCap: settings.activeItemSoftCap,
    );
  }

  /// Converts an unexpected database failure into a typed, content-free error.
  ///
  /// Diagnostic-cause limitation: raw `SqliteException` details are not
  /// preserved in the public error; callers only see the typed
  /// [MemoryErrorCode.storageFailure] and a fixed message.
  Never _storageFailure() {
    throw const MemoryException(
      MemoryErrorCode.storageFailure,
      'Memory storage operation failed',
    );
  }
}

/// Owns every memory rule and the only write path to the memory tables.
///
/// The service validates and normalizes content with [MemoryPolicy],
/// de-duplicates, versions, expires and purges memories, and records one
/// `memory_events` row per state change, except permanent purge which erases
/// all audit rows (see `purge`). Persistence stays in the four memory DAOs; no
/// other code writes the tables directly.
///
/// `database_providers.dart` still exposes the W1 memory DAO providers for
/// schema-level tests, but application code must use [MemoryService] as the
/// only write path and never mutate the memory tables through those DAOs.
///
/// Deferred hardening: duplicate lookup is service-serialized within a
/// transaction, but the schema has no unique index on key/hash because there
/// is no workspace-scoped uniqueness constraint yet. Adding one is an
/// accepted follow-up that requires a later migration.
///
/// Writes run in one database transaction: the memory change, its tags,
/// links and its audit event succeed or roll back together. Invalid input and
/// impossible state changes fail with [MemoryException] carrying a safe
/// message, never stored content.
///
/// Read authorization: reads do not enforce sensitivity or permissions; later
/// retrieval, agent tools and UI work streams must apply that gating.
class MemoryService
    with
        _MemoryCore,
        _ContributeOperations,
        _QueryOperations,
        _LifecycleOperations,
        _RetentionOperations {
  MemoryService({
    required MemoryItemDao items,
    required MemoryTagDao tags,
    required MemoryLinkDao links,
    required MemoryEventDao events,
    required SettingsRepository settings,
    DomainDataChangePublisher? onChanged,
    Uuid? uuid,
    DateTime Function()? clock,
    MemoryPolicy policy = const MemoryPolicy(),
  }) : _items = items, // ignore: prefer_initializing_formals
       _tags = tags, // ignore: prefer_initializing_formals
       _links = links, // ignore: prefer_initializing_formals
       _events = events, // ignore: prefer_initializing_formals
       _settings = settings, // ignore: prefer_initializing_formals
       _onChanged = onChanged,
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now,
       _policy = policy; // ignore: prefer_initializing_formals

  @override
  final MemoryItemDao _items;
  @override
  final MemoryTagDao _tags;
  @override
  final MemoryLinkDao _links;
  @override
  final MemoryEventDao _events;
  @override
  final SettingsRepository _settings;
  @override
  final DomainDataChangePublisher? _onChanged;
  @override
  final Uuid _uuid;
  @override
  final DateTime Function() _clock;
  @override
  final MemoryPolicy _policy;
}
