import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/memory_item_dao.dart';
import 'package:latentspace/core/database/daos/memory_tag_dao.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_errors.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_policy.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

import '../../helpers/test_database.dart';

/// Deterministic UUIDs so tests can assert exact ids.
class SequenceUuid extends Uuid {
  int _next = 0;

  @override
  String v4({Map<String, dynamic>? options, V4Options? config}) =>
      'id-${++_next}';
}

/// A tag DAO that fails on demand, to prove transactions roll back.
class FailingMemoryTagDao extends MemoryTagDao {
  FailingMemoryTagDao(super.db, {this.failOnTag = 'explode'});

  final String failOnTag;

  @override
  Future<void> insertTags(Iterable<MemoryTagsCompanion> tags) {
    if (tags.any((tag) => tag.tag.value == failOnTag)) {
      throw StateError('injected tag failure');
    }
    return super.insertTags(tags);
  }
}

/// An item DAO whose permanent delete always fails, to prove maintenance and
/// purge are all-or-nothing.
class FailingMemoryItemDao extends MemoryItemDao {
  FailingMemoryItemDao(super.db);

  /// How many deletes were attempted, to prove nothing is retried.
  int deleteAttempts = 0;

  @override
  Future<int> permanentlyDeleteItem(String id) {
    deleteAttempts++;
    throw SqliteException(
      extendedResultCode: 1,
      message: 'injected purge failure',
    );
  }
}

/// An item DAO whose update fails on a chosen call, to prove multi-row
/// lifecycle operations roll back atomically.
class FailingUpdateMemoryItemDao extends MemoryItemDao {
  FailingUpdateMemoryItemDao(super.db, {this.failOnUpdateCall = 2});

  final int failOnUpdateCall;
  int updateAttempts = 0;

  @override
  Future<int> updateItem(String id, MemoryItemsCompanion changes) {
    updateAttempts++;
    if (updateAttempts == failOnUpdateCall) {
      throw SqliteException(
        extendedResultCode: 1,
        message: 'injected update failure',
      );
    }
    return super.updateItem(id, changes);
  }
}

/// A settings repository whose string reads fail like a broken database.
class FailingReadSettingsRepository extends SettingsRepository {
  FailingReadSettingsRepository(super.dao);

  @override
  Future<String?> getString(String key) {
    throw SqliteException(
      extendedResultCode: 1,
      message: 'injected settings read failure',
    );
  }
}

late AppDatabase database;
late MemoryService service;
late DateTime now;

final DateTime base = DateTime.utc(2026, 2, 10, 9);

/// Creates a fresh in-memory database and service for one test.
Future<void> setUpMemoryService({
  MemoryTagDao Function(AppDatabase database)? tags,
  MemoryItemDao Function(AppDatabase database)? items,
  SettingsRepository Function(AppDatabase database)? settings,
}) async {
  database = createTestDatabase();
  now = base;
  service = MemoryService(
    items: items?.call(database) ?? database.memoryItemDao,
    tags: tags?.call(database) ?? database.memoryTagDao,
    links: database.memoryLinkDao,
    events: database.memoryEventDao,
    settings:
        settings?.call(database) ?? SettingsRepository(database.settingsDao),
    uuid: SequenceUuid(),
    clock: () => now,
  );
}

/// Inserts the workspace row that memory item foreign keys require.
Future<void> createTestWorkspace(String id) async {
  final timestamp = DateTime.utc(2026, 1, 1);
  await database.workspaceDao.insertWorkspace(
    WorkspacesCompanion.insert(
      id: id,
      name: 'Workspace $id',
      rootUri: 'content://tree/$id',
      createdAt: timestamp,
      updatedAt: timestamp,
    ),
  );
}

/// Inserts a raw stored memory row, bypassing the service's dedupe rules, to
/// build fixture states that the service itself would never create.
Future<void> insertStoredMemory({
  required String id,
  String? workspaceId,
  String? memoryKey,
  required String value,
  String? contentHash,
  required DateTime at,
}) async {
  await database.memoryItemDao.insertItem(
    MemoryItemsCompanion.insert(
      id: id,
      workspaceId: workspaceId == null
          ? const Value.absent()
          : Value(workspaceId),
      kind: 'fact',
      memoryKey: memoryKey == null ? const Value.absent() : Value(memoryKey),
      value: value,
      sourceType: 'user',
      sourceLabel: const Value('User'),
      origin: 'user',
      sensitivity: 'normal',
      confidence: 1,
      contentHash: contentHash ?? const MemoryPolicy().hashOf(value),
      state: 'active',
      createdAt: at,
      updatedAt: at,
    ),
  );
}

/// A valid contribution with overridable fields.
MemoryContribution contribution({
  String value = 'Prefers dark mode',
  MemoryKind kind = MemoryKind.preference,
  MemorySource? source,
  MemoryOrigin origin = MemoryOrigin.user,
  MemorySensitivity? sensitivity,
  double confidence = 0.9,
  String? memoryKey,
  List<String> tags = const [],
  List<MemoryLinkInput> links = const [],
  String? workspaceId,
  DateTime? expiresAt,
}) => MemoryContribution(
  value: value,
  kind: kind,
  source:
      source ?? const MemorySource(type: MemorySourceType.user, label: 'User'),
  origin: origin,
  sensitivity: sensitivity,
  confidence: confidence,
  memoryKey: memoryKey,
  tags: tags,
  links: links,
  workspaceId: workspaceId,
  expiresAt: expiresAt,
);

/// Matches a typed memory failure with [code].
Matcher throwsMemory(MemoryErrorCode code) =>
    throwsA(isA<MemoryException>().having((error) => error.code, 'code', code));

/// All live item rows, for assertions that bypass the service.
Future<List<MemoryItem>> allItems() =>
    database.memoryItemDao.getItems(includeDeleted: true, limit: 200);

/// All event rows of one memory, newest first.
Future<List<MemoryEvent>> eventsOf(String memoryId) =>
    database.memoryEventDao.getEventsForMemory(memoryId, limit: 200);
