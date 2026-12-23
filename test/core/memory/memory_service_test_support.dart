import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/memory_item_dao.dart';
import 'package:latentspace/core/database/daos/memory_tag_dao.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_errors.dart';
import 'package:latentspace/core/memory/memory_models.dart';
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

late AppDatabase database;
late MemoryService service;
late DateTime now;

final DateTime base = DateTime.utc(2026, 2, 10, 9);

/// Creates a fresh in-memory database and service for one test.
Future<void> setUpMemoryService({
  MemoryTagDao Function(AppDatabase database)? tags,
  MemoryItemDao Function(AppDatabase database)? items,
}) async {
  database = createTestDatabase();
  now = base;
  service = MemoryService(
    items: items?.call(database) ?? database.memoryItemDao,
    tags: tags?.call(database) ?? database.memoryTagDao,
    links: database.memoryLinkDao,
    events: database.memoryEventDao,
    settings: SettingsRepository(database.settingsDao),
    uuid: SequenceUuid(),
    clock: () => now,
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
      source ??
      const MemorySource(type: MemorySourceType.user, label: 'User'),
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
Matcher throwsMemory(MemoryErrorCode code) => throwsA(
  isA<MemoryException>().having((error) => error.code, 'code', code),
);

/// All live item rows, for assertions that bypass the service.
Future<List<MemoryItem>> allItems() =>
    database.memoryItemDao.getItems(includeDeleted: true, limit: 200);

/// All event rows of one memory, newest first.
Future<List<MemoryEvent>> eventsOf(String memoryId) =>
    database.memoryEventDao.getEventsForMemory(memoryId, limit: 200);
