import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/memory_tag_dao.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late MemoryTagDao dao;

  setUp(() {
    database = createTestDatabase();
    dao = database.memoryTagDao;
  });

  tearDown(() async {
    await database.close();
  });

  /// Inserts a parent memory row with raw SQL so these tests only depend on
  /// the tag table under test.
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

  MemoryTagsCompanion tag(String memoryId, String value) =>
      MemoryTagsCompanion.insert(memoryId: memoryId, tag: value);

  group('create and read', () {
    test('inserts a tag and lists it', () async {
      await insertMemory('memory-1');

      await dao.insertTag(tag('memory-1', 'work'));

      expect(await dao.getTagsForMemory('memory-1'), ['work']);
    });

    test('lists tags alphabetically', () async {
      await insertMemory('memory-1');
      await dao.insertTags([
        tag('memory-1', 'zebra'),
        tag('memory-1', 'apple'),
        tag('memory-1', 'mango'),
      ]);

      expect(await dao.getTagsForMemory('memory-1'), [
        'apple',
        'mango',
        'zebra',
      ]);
    });

    test('the same tag can belong to different memories', () async {
      await insertMemory('memory-1');
      await insertMemory('memory-2');

      await dao.insertTag(tag('memory-1', 'work'));
      await dao.insertTag(tag('memory-2', 'work'));

      expect(await dao.getTagsForMemory('memory-1'), ['work']);
      expect(await dao.getTagsForMemory('memory-2'), ['work']);
    });

    test('insertTags ignores a duplicate tag', () async {
      await insertMemory('memory-1');

      await dao.insertTags([tag('memory-1', 'work'), tag('memory-1', 'work')]);

      expect(await dao.getTagsForMemory('memory-1'), ['work']);
    });

    test('insertTag rejects a duplicate primary key', () async {
      await insertMemory('memory-1');
      await dao.insertTag(tag('memory-1', 'work'));

      await expectLater(
        dao.insertTag(tag('memory-1', 'work')),
        throwsA(isA<SqliteException>()),
      );
    });

    test('rejects a tag for a missing memory', () async {
      await expectLater(
        dao.insertTag(tag('missing', 'work')),
        throwsA(isA<SqliteException>()),
      );
    });

    test('returns an empty list for a memory without tags', () async {
      expect(await dao.getTagsForMemory('memory-1'), isEmpty);
    });
  });

  group('reverse lookup', () {
    setUp(() async {
      for (final id in ['a', 'b', 'c']) {
        await insertMemory('memory-$id');
      }
      await dao.insertTags([
        tag('memory-c', 'work'),
        tag('memory-a', 'work'),
        tag('memory-b', 'work'),
        tag('memory-a', 'personal'),
      ]);
    });

    test('returns memory ids for a tag ordered by id', () async {
      expect(await dao.getMemoryIdsForTag('work'), [
        'memory-a',
        'memory-b',
        'memory-c',
      ]);
      expect(await dao.getMemoryIdsForTag('personal'), ['memory-a']);
    });

    test('pages the lookup', () async {
      expect(await dao.getMemoryIdsForTag('work', limit: 2), [
        'memory-a',
        'memory-b',
      ]);
      expect(await dao.getMemoryIdsForTag('work', limit: 2, offset: 2), [
        'memory-c',
      ]);
    });

    test('rejects out-of-bounds limits and offsets', () {
      expect(
        () => dao.getMemoryIdsForTag('work', limit: 0),
        throwsArgumentError,
      );
      expect(
        () => dao.getMemoryIdsForTag('work', offset: -1),
        throwsArgumentError,
      );
    });
  });

  group('delete', () {
    test('deletes one tag', () async {
      await insertMemory('memory-1');
      await dao.insertTags([
        tag('memory-1', 'work'),
        tag('memory-1', 'personal'),
      ]);

      expect(await dao.deleteTag('memory-1', 'work'), 1);
      expect(await dao.deleteTag('memory-1', 'work'), 0);
      expect(await dao.getTagsForMemory('memory-1'), ['personal']);
    });

    test('deletes every tag of a memory', () async {
      await insertMemory('memory-1');
      await insertMemory('memory-2');
      await dao.insertTags([
        tag('memory-1', 'work'),
        tag('memory-1', 'personal'),
        tag('memory-2', 'work'),
      ]);

      expect(await dao.deleteTagsForMemory('memory-1'), 2);
      expect(await dao.getTagsForMemory('memory-1'), isEmpty);
      expect(await dao.getTagsForMemory('memory-2'), ['work']);
    });

    test('deleting a memory cascades to its tags', () async {
      await insertMemory('memory-1');
      await dao.insertTag(tag('memory-1', 'work'));

      await database.customStatement('DELETE FROM memory_items WHERE id = ?', [
        'memory-1',
      ]);

      expect(await dao.getTagsForMemory('memory-1'), isEmpty);
    });

    test('a tag can be re-added after a soft delete of the memory', () async {
      await insertMemory('memory-1');
      await dao.insertTag(tag('memory-1', 'work'));
      await database.customStatement(
        'UPDATE memory_items SET deleted_at = ? WHERE id = ?',
        [2000, 'memory-1'],
      );
      await insertMemory('memory-2');
      await dao.insertTag(tag('memory-2', 'work'));

      expect(await dao.getTagsForMemory('memory-2'), ['work']);
      expect(await dao.getMemoryIdsForTag('work'), hasLength(2));
    });
  });
}
