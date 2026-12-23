import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/memory_event_dao.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late MemoryEventDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() {
    database = createTestDatabase();
    dao = database.memoryEventDao;
  });

  tearDown(() async {
    await database.close();
  });

  /// Inserts a parent memory row with raw SQL so these tests only depend on
  /// the event table under test.
  Future<void> insertMemory(String id) => database.customStatement(
    'INSERT INTO memory_items '
    '(id, kind, value, source_type, origin, sensitivity, confidence, '
    'content_hash, state, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      'fact',
      'value',
      'user',
      'user',
      'normal',
      0.5,
      'hash-$id',
      'active',
      1000,
      1000,
    ],
  );

  MemoryEventsCompanion event({
    String id = 'event-1',
    String memoryId = 'memory-1',
    String action = 'created',
    String actor = 'user',
    String? priorValue,
    String? newValue,
    String? detailJson,
    DateTime? at,
  }) {
    final occurredAt = at ?? base;
    return MemoryEventsCompanion.insert(
      id: id,
      memoryId: memoryId,
      action: action,
      actor: actor,
      at: occurredAt,
      priorValue: priorValue == null ? const Value.absent() : Value(priorValue),
      newValue: newValue == null ? const Value.absent() : Value(newValue),
      detailJson: detailJson == null ? const Value.absent() : Value(detailJson),
    );
  }

  group('create and read', () {
    test('inserts an event with nullable values', () async {
      await insertMemory('memory-1');

      await dao.insertEvent(
        event(
          action: 'corrected',
          actor: 'agent',
          priorValue: 'old',
          newValue: 'new',
          detailJson: '{"reason":"user said so"}',
        ),
      );

      final stored = await dao.getEventsForMemory('memory-1');
      expect(stored, hasLength(1));
      expect(stored.single.action, 'corrected');
      expect(stored.single.actor, 'agent');
      expect(stored.single.priorValue, 'old');
      expect(stored.single.newValue, 'new');
      expect(stored.single.detailJson, '{"reason":"user said so"}');
      expect(stored.single.at.isAtSameMomentAs(base), isTrue);
    });

    test('keeps nullable values null', () async {
      await insertMemory('memory-1');
      await dao.insertEvent(event());

      final stored = (await dao.getEventsForMemory('memory-1')).single;
      expect(stored.priorValue, isNull);
      expect(stored.newValue, isNull);
      expect(stored.detailJson, isNull);
    });

    test('rejects an event for a missing memory', () async {
      await expectLater(
        dao.insertEvent(event()),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('listing', () {
    setUp(() async {
      await insertMemory('memory-1');
      await insertMemory('memory-2');
      await dao.insertEvent(event(id: 'oldest', at: base));
      await dao.insertEvent(
        event(id: 'newest', at: base.add(const Duration(hours: 2))),
      );
      await dao.insertEvent(
        event(id: 'middle', at: base.add(const Duration(hours: 1))),
      );
      await dao.insertEvent(event(id: 'other', memoryId: 'memory-2'));
    });

    test('lists one memory newest first', () async {
      final events = await dao.getEventsForMemory('memory-1');

      expect(
        [for (final event in events) event.id],
        ['newest', 'middle', 'oldest'],
      );
    });

    test('orders equal timestamps by id', () async {
      await dao.insertEvent(event(id: 'z', memoryId: 'memory-2', at: base));

      final events = await dao.getEventsForMemory('memory-2');

      expect([for (final event in events) event.id], ['other', 'z']);
    });

    test('pages the history', () async {
      final first = await dao.getEventsForMemory('memory-1', limit: 2);
      final rest = await dao.getEventsForMemory(
        'memory-1',
        limit: 2,
        offset: 2,
      );

      expect([for (final event in first) event.id], ['newest', 'middle']);
      expect([for (final event in rest) event.id], ['oldest']);
    });

    test('rejects out-of-bounds limits and offsets', () async {
      expect(
        () => dao.getEventsForMemory('memory-1', limit: 0),
        throwsArgumentError,
      );
      expect(
        () => dao.getEventsForMemory(
          'memory-1',
          limit: MemoryEventDao.maxLimit + 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => dao.getEventsForMemory('memory-1', offset: -1),
        throwsArgumentError,
      );
    });
  });

  group('cascade', () {
    test('deleting a memory removes its events', () async {
      await insertMemory('memory-1');
      await dao.insertEvent(event());

      await database.customStatement('DELETE FROM memory_items WHERE id = ?', [
        'memory-1',
      ]);

      expect(await dao.getEventsForMemory('memory-1'), isEmpty);
    });
  });
}
