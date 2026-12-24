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

  /// Reads the configured retention limits, falling back to the defaults for
  /// missing or malformed values.
  Future<MemoryRetentionSettings> _loadRetentionSettings() async {
    Future<int> read(String key, int fallback) async {
      final raw = await _settings.getString(key);
      if (raw == null) return fallback;
      final parsed = int.tryParse(raw);
      if (parsed == null || parsed < 0) return fallback;
      return parsed;
    }

    return MemoryRetentionSettings(
      derivedMemoryDays: await read(
        MemorySettingKeys.derivedMemoryDays,
        MemoryRetentionSettings.defaultDerivedMemoryDays,
      ),
      deletedMemoryDays: await read(
        MemorySettingKeys.deletedMemoryDays,
        MemoryRetentionSettings.defaultDeletedMemoryDays,
      ),
      revisionKeepCount: await read(
        MemorySettingKeys.revisionKeepCount,
        MemoryRetentionSettings.defaultRevisionKeepCount,
      ),
      revisionKeepDays: await read(
        MemorySettingKeys.revisionKeepDays,
        MemoryRetentionSettings.defaultRevisionKeepDays,
      ),
      activeItemSoftCap: await read(
        MemorySettingKeys.activeItemSoftCap,
        MemoryRetentionSettings.defaultActiveItemSoftCap,
      ),
    );
  }

  /// The current quota state under [settings].
  Future<MemoryQuotaState> _quotaState(MemoryRetentionSettings settings) async {
    return MemoryQuotaState(
      activeItems: await _activeItemCount(),
      softCap: settings.activeItemSoftCap,
    );
  }

  /// Converts an unexpected database failure into a typed, content-free error.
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
/// `memory_events` row per state change. Persistence stays in the four memory
/// DAOs; no other code writes the tables directly.
///
/// Writes run in one database transaction: the memory change, its tags,
/// links and its audit event succeed or roll back together. Invalid input and
/// impossible state changes fail with [MemoryException] carrying a safe
/// message, never stored content.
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
    Uuid? uuid,
    DateTime Function()? clock,
    MemoryPolicy policy = const MemoryPolicy(),
  }) : _items = items, // ignore: prefer_initializing_formals
       _tags = tags, // ignore: prefer_initializing_formals
       _links = links, // ignore: prefer_initializing_formals
       _events = events, // ignore: prefer_initializing_formals
       _settings = settings, // ignore: prefer_initializing_formals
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
  final Uuid _uuid;
  @override
  final DateTime Function() _clock;
  @override
  final MemoryPolicy _policy;
}
