import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/memory_link_dao.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late MemoryLinkDao dao;

  setUp(() {
    database = createTestDatabase();
    dao = database.memoryLinkDao;
  });

  tearDown(() async {
    await database.close();
  });

  /// Inserts a parent memory row with raw SQL so these tests only depend on
  /// the link table under test.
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

  MemoryLinksCompanion link({
    String id = 'link-1',
    String memoryId = 'memory-1',
    String targetType = 'note',
    String targetId = 'note-1',
    String relationship = 'mentions',
  }) => MemoryLinksCompanion.insert(
    id: id,
    memoryId: memoryId,
    targetType: targetType,
    targetId: targetId,
    relationship: relationship,
  );

  group('create and read', () {
    test('inserts and reads a link', () async {
      await insertMemory('memory-1');

      await dao.insertLink(link());

      final stored = await dao.findById('link-1');
      expect(stored, isNotNull);
      expect(stored!.memoryId, 'memory-1');
      expect(stored.targetType, 'note');
      expect(stored.targetId, 'note-1');
      expect(stored.relationship, 'mentions');
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test('lists links of one memory ordered by id', () async {
      await insertMemory('memory-1');
      await insertMemory('memory-2');
      await dao.insertLink(link(id: 'b', targetId: 'note-2'));
      await dao.insertLink(link(id: 'a'));
      await dao.insertLink(link(id: 'other', memoryId: 'memory-2'));

      final links = await dao.getLinksForMemory('memory-1');

      expect([for (final link in links) link.id], ['a', 'b']);
    });

    test('rejects a link for a missing memory', () async {
      await expectLater(
        dao.insertLink(link()),
        throwsA(isA<SqliteException>()),
      );
    });

    test('rejects an unknown relationship', () async {
      await insertMemory('memory-1');

      await expectLater(
        dao.insertLink(link(relationship: 'related_to')),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('target lookup', () {
    setUp(() async {
      for (final id in ['memory-c', 'memory-a', 'memory-b']) {
        await insertMemory(id);
      }
      await dao.insertLink(link(id: 'l1', memoryId: 'memory-c'));
      await dao.insertLink(link(id: 'l2', memoryId: 'memory-a'));
      await dao.insertLink(link(id: 'l3', memoryId: 'memory-b'));
      await dao.insertLink(
        link(id: 'l4', memoryId: 'memory-a', targetType: 'event'),
      );
    });

    test('returns links for one target ordered by memory id', () async {
      final links = await dao.getLinksToTarget(
        targetType: 'note',
        targetId: 'note-1',
      );

      expect(
        [for (final link in links) link.memoryId],
        ['memory-a', 'memory-b', 'memory-c'],
      );
    });

    test('pages the lookup', () async {
      expect(
        await dao.getLinksToTarget(
          targetType: 'note',
          targetId: 'note-1',
          limit: 2,
        ),
        hasLength(2),
      );
      final rest = await dao.getLinksToTarget(
        targetType: 'note',
        targetId: 'note-1',
        limit: 2,
        offset: 2,
      );
      expect([for (final link in rest) link.memoryId], ['memory-c']);
    });

    test('rejects out-of-bounds limits and offsets', () {
      expect(
        () => dao.getLinksToTarget(
          targetType: 'note',
          targetId: 'note-1',
          limit: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => dao.getLinksToTarget(
          targetType: 'note',
          targetId: 'note-1',
          offset: -1,
        ),
        throwsArgumentError,
      );
    });
  });

  group('delete', () {
    test('deletes one link', () async {
      await insertMemory('memory-1');
      await dao.insertLink(link());

      expect(await dao.deleteLink('link-1'), 1);
      expect(await dao.deleteLink('link-1'), 0);
      expect(await dao.findById('link-1'), isNull);
    });

    test('deletes every link of a memory', () async {
      await insertMemory('memory-1');
      await dao.insertLink(link(id: 'a'));
      await dao.insertLink(link(id: 'b'));

      expect(await dao.deleteLinksForMemory('memory-1'), 2);
      expect(await dao.getLinksForMemory('memory-1'), isEmpty);
    });

    test('deleting a memory cascades to its links', () async {
      await insertMemory('memory-1');
      await dao.insertLink(link());

      await database.customStatement('DELETE FROM memory_items WHERE id = ?', [
        'memory-1',
      ]);

      expect(await dao.findById('link-1'), isNull);
    });
  });
}
