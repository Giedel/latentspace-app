import 'package:drift/drift.dart'
    show HasResultSet, InvalidDataException, Query, Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/memory_item_dao.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late MemoryItemDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() {
    database = createTestDatabase();
    dao = database.memoryItemDao;
  });

  tearDown(() async {
    await database.close();
  });

  MemoryItemsCompanion item({
    String id = 'memory-1',
    String kind = 'fact',
    String value = 'Prefers dark mode',
    String sourceType = 'user',
    String origin = 'user',
    String sensitivity = 'normal',
    double confidence = 0.9,
    String contentHash = 'hash-1',
    String state = 'active',
    String? workspaceId,
    String? memoryKey,
    String? sourceId,
    String? sourceLabel,
    int? revision,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastAccessedAt,
    DateTime? expiresAt,
    DateTime? deletedAt,
  }) {
    final created = createdAt ?? base;
    return MemoryItemsCompanion.insert(
      id: id,
      kind: kind,
      value: value,
      sourceType: sourceType,
      origin: origin,
      sensitivity: sensitivity,
      confidence: confidence,
      contentHash: contentHash,
      state: state,
      createdAt: created,
      updatedAt: updatedAt ?? created,
      workspaceId: workspaceId == null
          ? const Value.absent()
          : Value(workspaceId),
      memoryKey: memoryKey == null ? const Value.absent() : Value(memoryKey),
      sourceId: sourceId == null ? const Value.absent() : Value(sourceId),
      sourceLabel: sourceLabel == null
          ? const Value.absent()
          : Value(sourceLabel),
      revision: revision == null ? const Value.absent() : Value(revision),
      lastAccessedAt: lastAccessedAt == null
          ? const Value.absent()
          : Value(lastAccessedAt),
      expiresAt: expiresAt == null ? const Value.absent() : Value(expiresAt),
      deletedAt: deletedAt == null ? const Value.absent() : Value(deletedAt),
    );
  }

  Future<void> insertWorkspace(String id) =>
      database.workspaceDao.insertWorkspace(
        WorkspacesCompanion.insert(
          id: id,
          name: 'Workspace',
          rootUri: 'content://tree/$id',
          createdAt: base,
          updatedAt: base,
        ),
      );

  /// Runs EXPLAIN QUERY PLAN on the statement drift would execute.
  Future<List<String>> planOf(Query<HasResultSet, dynamic> query) async {
    final context = query.constructQuery();
    final sql = context.sql.replaceFirst(RegExp(r';$'), '');
    final rows = await database
        .customSelect(
          'EXPLAIN QUERY PLAN $sql',
          variables: [
            for (final value in context.boundVariables) Variable<Object>(value),
          ],
        )
        .get();
    return [for (final row in rows) row.data['detail'] as String];
  }

  group('create and read', () {
    test('creates and reads an item', () async {
      await insertWorkspace('workspace-1');
      await dao.insertItem(
        item(
          workspaceId: 'workspace-1',
          memoryKey: 'ui.theme',
          sourceId: 'source-1',
          sourceLabel: 'Settings',
        ),
      );

      final memory = await dao.findById('memory-1');

      expect(memory, isNotNull);
      expect(memory!.id, 'memory-1');
      expect(memory.workspaceId, 'workspace-1');
      expect(memory.kind, 'fact');
      expect(memory.memoryKey, 'ui.theme');
      expect(memory.value, 'Prefers dark mode');
      expect(memory.sourceType, 'user');
      expect(memory.sourceId, 'source-1');
      expect(memory.sourceLabel, 'Settings');
      expect(memory.origin, 'user');
      expect(memory.sensitivity, 'normal');
      expect(memory.confidence, 0.9);
      expect(memory.revision, 1);
      expect(memory.contentHash, 'hash-1');
      expect(memory.state, 'active');
      expect(memory.createdAt.isAtSameMomentAs(base), isTrue);
      expect(memory.updatedAt.isAtSameMomentAs(base), isTrue);
      expect(memory.lastAccessedAt, isNull);
      expect(memory.expiresAt, isNull);
      expect(memory.deletedAt, isNull);
    });

    test('round-trips nullable timestamps', () async {
      final accessed = base.add(const Duration(hours: 2));
      final expires = base.add(const Duration(days: 30));
      await dao.insertItem(item(lastAccessedAt: accessed, expiresAt: expires));

      final memory = (await dao.findById('memory-1'))!;

      expect(memory.lastAccessedAt!.isAtSameMomentAs(accessed), isTrue);
      expect(memory.expiresAt!.isAtSameMomentAs(expires), isTrue);
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test('stores the revision the caller supplies', () async {
      await dao.insertItem(item(revision: 3));

      expect((await dao.findById('memory-1'))!.revision, 3);
    });

    test('rejects a value longer than the schema maximum', () async {
      await expectLater(
        dao.insertItem(item(value: 'a' * 4001)),
        throwsA(isA<InvalidDataException>()),
      );
      await dao.insertItem(item(value: 'a' * 4000));
      expect(await dao.findById('memory-1'), isNotNull);
    });
  });

  group('filters', () {
    setUp(() async {
      await insertWorkspace('workspace-1');
      await dao.insertItem(
        item(
          id: 'active-normal',
          state: 'active',
          sensitivity: 'normal',
          updatedAt: base,
        ),
      );
      await dao.insertItem(
        item(
          id: 'active-sensitive',
          state: 'active',
          sensitivity: 'sensitive',
          updatedAt: base.add(const Duration(minutes: 1)),
        ),
      );
      await dao.insertItem(
        item(
          id: 'suspended',
          state: 'suspended',
          updatedAt: base.add(const Duration(minutes: 2)),
        ),
      );
      await dao.insertItem(
        item(
          id: 'notes-fact',
          kind: 'note_knowledge',
          sourceType: 'notes',
          sourceId: 'note-1',
          workspaceId: 'workspace-1',
          updatedAt: base.add(const Duration(minutes: 3)),
        ),
      );
      await dao.insertItem(
        item(
          id: 'deleted',
          updatedAt: base.add(const Duration(minutes: 4)),
          deletedAt: base.add(const Duration(minutes: 4)),
        ),
      );
    });

    List<String> idsOf(List<MemoryItem> items) => [
      for (final item in items) item.id,
    ];

    test('filters by state', () async {
      final items = await dao.getItems(state: 'suspended');
      expect(idsOf(items), ['suspended']);
    });

    test('filters by sensitivity', () async {
      final items = await dao.getItems(sensitivity: 'sensitive');
      expect(idsOf(items), ['active-sensitive']);
    });

    test('filters by kind', () async {
      final items = await dao.getItems(kind: 'note_knowledge');
      expect(idsOf(items), ['notes-fact']);
    });

    test('filters by source type and id', () async {
      final items = await dao.getItems(sourceType: 'notes', sourceId: 'note-1');
      expect(idsOf(items), ['notes-fact']);
      expect(await dao.getItems(sourceId: 'note-2'), isEmpty);
    });

    test('filters by workspace', () async {
      final items = await dao.getItems(workspaceId: 'workspace-1');
      expect(idsOf(items), ['notes-fact']);
    });

    test('combines filters with AND', () async {
      final items = await dao.getItems(
        state: 'active',
        sensitivity: 'normal',
        workspaceId: 'workspace-1',
      );
      expect(idsOf(items), ['notes-fact']);

      final none = await dao.getItems(
        state: 'suspended',
        sensitivity: 'sensitive',
      );
      expect(none, isEmpty);
    });

    test('excludes deleted items unless asked', () async {
      final visible = await dao.getItems();
      expect(idsOf(visible), isNot(contains('deleted')));
      expect(visible, hasLength(4));

      final all = await dao.getItems(includeDeleted: true);
      expect(idsOf(all), contains('deleted'));
      expect(all, hasLength(5));
    });
  });

  group('ordering and paging', () {
    test('orders newest update first, then id', () async {
      await dao.insertItem(item(id: 'b', updatedAt: base));
      await dao.insertItem(item(id: 'a', updatedAt: base));
      await dao.insertItem(
        item(id: 'newest', updatedAt: base.add(const Duration(days: 1))),
      );

      final items = await dao.getItems();

      expect([for (final item in items) item.id], ['newest', 'a', 'b']);
    });

    test('pages with limit and offset', () async {
      for (var i = 0; i < 5; i++) {
        await dao.insertItem(
          item(
            id: 'memory-$i',
            updatedAt: base.add(Duration(minutes: i)),
          ),
        );
      }

      final first = await dao.getItems(limit: 2);
      final second = await dao.getItems(limit: 2, offset: 2);

      expect([for (final item in first) item.id], ['memory-4', 'memory-3']);
      expect([for (final item in second) item.id], ['memory-2', 'memory-1']);
    });

    test('rejects out-of-bounds limits and offsets', () async {
      expect(() => dao.getItems(limit: 0), throwsArgumentError);
      expect(
        () => dao.getItems(limit: MemoryItemDao.maxLimit + 1),
        throwsArgumentError,
      );
      expect(() => dao.getItems(offset: -1), throwsArgumentError);
    });
  });

  group('retrieval', () {
    test('returns only active, non-deleted items of one sensitivity', () async {
      await dao.insertItem(item(id: 'normal-old', updatedAt: base));
      await dao.insertItem(
        item(id: 'normal-new', updatedAt: base.add(const Duration(minutes: 1))),
      );
      await dao.insertItem(item(id: 'sensitive', sensitivity: 'sensitive'));
      await dao.insertItem(item(id: 'suspended', state: 'suspended'));
      await dao.insertItem(
        item(id: 'deleted', deletedAt: base.add(const Duration(minutes: 2))),
      );

      final candidates = await dao.getRetrievalCandidates(
        sensitivity: 'normal',
      );

      expect(
        [for (final item in candidates) item.id],
        ['normal-new', 'normal-old'],
      );
    });

    test('retrieval query shape uses the retrieval index', () async {
      final plan = await planOf(dao.buildRetrievalQuery(sensitivity: 'normal'));

      expect(
        plan.join('\n'),
        contains('USING INDEX idx_memory_items_state_sensitivity_updated_at'),
      );
      expect(plan.join('\n'), isNot(contains('SCAN memory_items')));
    });
  });

  group('workspace scope', () {
    test('deleting a workspace clears the memory workspace id', () async {
      await insertWorkspace('workspace-1');
      await dao.insertItem(item(workspaceId: 'workspace-1'));

      await database.workspaceDao.deleteWorkspace('workspace-1');

      final memory = (await dao.findById('memory-1'))!;
      expect(memory.workspaceId, isNull);
    });
  });

  group('de-duplication lookups', () {
    test('finds non-deleted items by memory key', () async {
      await dao.insertItem(item(id: 'active', memoryKey: 'ui.theme'));
      await dao.insertItem(
        item(
          id: 'deleted',
          memoryKey: 'ui.theme',
          deletedAt: base.add(const Duration(minutes: 1)),
        ),
      );

      final matches = await dao.findActiveByMemoryKey('ui.theme');

      expect([for (final item in matches) item.id], ['active']);
    });

    test('finds non-deleted items by content hash', () async {
      await dao.insertItem(item(id: 'active', contentHash: 'hash-1'));
      await dao.insertItem(
        item(
          id: 'deleted',
          contentHash: 'hash-1',
          deletedAt: base.add(const Duration(minutes: 1)),
        ),
      );

      final matches = await dao.findActiveByContentHash('hash-1');

      expect([for (final item in matches) item.id], ['active']);
    });
  });

  group('lifecycle', () {
    test('updates a non-deleted item', () async {
      await dao.insertItem(item());

      final changed = await dao.updateItem(
        'memory-1',
        MemoryItemsCompanion(
          value: const Value('Prefers light mode'),
          revision: const Value(2),
          updatedAt: Value(base.add(const Duration(hours: 1))),
        ),
      );

      expect(changed, 1);
      final memory = (await dao.findById('memory-1'))!;
      expect(memory.value, 'Prefers light mode');
      expect(memory.revision, 2);
    });

    test('update writes nothing for a deleted or missing item', () async {
      await dao.insertItem(
        item(deletedAt: base.add(const Duration(minutes: 1))),
      );
      final changes = MemoryItemsCompanion(value: const Value('changed'));

      expect(await dao.updateItem('memory-1', changes), 0);
      expect(await dao.updateItem('missing', changes), 0);
    });

    test('markAccessed only writes the access time', () async {
      await dao.insertItem(item());
      final accessed = base.add(const Duration(hours: 3));

      expect(await dao.markAccessed('memory-1', accessedAt: accessed), 1);

      final memory = (await dao.findById('memory-1'))!;
      expect(memory.lastAccessedAt!.isAtSameMomentAs(accessed), isTrue);
      expect(memory.updatedAt.isAtSameMomentAs(base), isTrue);
    });

    test('soft deletes and restores an item', () async {
      await dao.insertItem(item());
      final deletedAt = base.add(const Duration(hours: 1));

      expect(await dao.softDeleteItem('memory-1', deletedAt: deletedAt), 1);
      expect(await dao.softDeleteItem('memory-1', deletedAt: deletedAt), 0);
      var memory = (await dao.findById('memory-1'))!;
      expect(memory.deletedAt!.isAtSameMomentAs(deletedAt), isTrue);
      expect(memory.updatedAt.isAtSameMomentAs(deletedAt), isTrue);

      final restoredAt = deletedAt.add(const Duration(hours: 1));
      expect(await dao.restoreItem('memory-1', updatedAt: restoredAt), 1);
      expect(await dao.restoreItem('memory-1', updatedAt: restoredAt), 0);
      memory = (await dao.findById('memory-1'))!;
      expect(memory.deletedAt, isNull);
      expect(memory.updatedAt.isAtSameMomentAs(restoredAt), isTrue);
    });

    test('permanently deletes an item', () async {
      await dao.insertItem(item());

      expect(await dao.permanentlyDeleteItem('memory-1'), 1);
      expect(await dao.findById('memory-1'), isNull);
      expect(await dao.permanentlyDeleteItem('memory-1'), 0);
    });
  });

  group('getDeletedItems', () {
    setUp(() async {
      await insertWorkspace('mine');
      await insertWorkspace('other');
      DateTime day(int value) => base.add(Duration(days: value));
      for (final row in [
        item(id: 'active', contentHash: 'a'),
        item(id: 'global', contentHash: 'b', deletedAt: day(1)),
        item(
          id: 'mine',
          contentHash: 'c',
          workspaceId: 'mine',
          deletedAt: day(2),
        ),
        item(
          id: 'other',
          contentHash: 'd',
          workspaceId: 'other',
          deletedAt: day(3),
        ),
      ]) {
        await dao.insertItem(row);
      }
    });

    test('returns global and own items by most recent deletion', () async {
      final items = await dao.getDeletedItems(workspaceId: 'mine');

      expect(items.map((row) => row.id), ['mine', 'global']);
    });

    test('never shows workspace items without a workspace', () async {
      final items = await dao.getDeletedItems();

      expect(items.map((row) => row.id), ['global']);
    });
  });
}
