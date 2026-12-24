import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_models.dart';

import 'memory_service_test_support.dart';

void main() {
  setUp(setUpMemoryService);
  tearDown(() => database.close());

  group('query', () {
    test('returns one memory with its tags and links', () async {
      final created = await service.contribute(
        contribution(
          tags: ['work'],
          links: [
            const MemoryLinkInput(
              targetType: 'note',
              targetId: 'n-1',
              relationship: MemoryLinkRelationship.mentions,
            ),
          ],
        ),
      );

      final hit = await service.getById(created.item.id);

      expect(hit, isNotNull);
      expect(hit!.item.id, created.item.id);
      expect(hit.tags, ['work']);
      expect(hit.links, hasLength(1));
    });

    test('hides deleted memories unless asked', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      expect(await service.getById(created.item.id), isNull);
      final hit = await service.getById(created.item.id, includeDeleted: true);
      expect(hit!.item.deletedAt, isNotNull);
    });

    test('returns null for a missing memory', () async {
      expect(await service.getById('missing'), isNull);
    });

    test('filters by kind, state, sensitivity and source', () async {
      await service.contribute(
        contribution(kind: MemoryKind.fact, value: 'fact one'),
      );
      final preference = await service.contribute(
        contribution(kind: MemoryKind.preference, value: 'likes tea'),
      );
      await service.contribute(
        contribution(
          kind: MemoryKind.financeRule,
          value: 'save 10%',
          source: const MemorySource(
            type: MemorySourceType.finance,
            id: 'tx-1',
            label: 'Budget',
          ),
        ),
      );

      expect(
        (await service.query(const MemoryQuery(kind: MemoryKind.preference)))
            .single
            .item
            .id,
        preference.item.id,
      );
      expect(
        await service.query(
          const MemoryQuery(sourceType: MemorySourceType.finance),
        ),
        hasLength(1),
      );
      expect(
        await service.query(
          const MemoryQuery(sensitivity: MemorySensitivity.sensitive),
        ),
        hasLength(1),
      );
      expect(
        await service.query(const MemoryQuery(state: MemoryState.suspended)),
        isEmpty,
      );
    });

    test('validates and applies sourceId filter', () async {
      await service.contribute(
        contribution(
          source: const MemorySource(
            type: MemorySourceType.notes,
            id: 'note-1',
            label: 'Note',
          ),
        ),
      );
      await service.contribute(
        contribution(
          value: 'other',
          source: const MemorySource(
            type: MemorySourceType.notes,
            id: 'note-2',
            label: 'Note',
          ),
        ),
      );

      final hits = await service.query(const MemoryQuery(sourceId: 'note-1'));
      expect(hits, hasLength(1));
      expect(hits.single.item.sourceId, 'note-1');

      await expectLater(
        service.query(MemoryQuery(sourceId: 'a' * 5000)),
        throwsMemory(MemoryErrorCode.invalidSource),
      );
      await expectLater(
        service.query(const MemoryQuery(sourceId: '<b>bad</b>')),
        throwsMemory(MemoryErrorCode.invalidSource),
      );
      final secretSourceId = ['token', '=', 'abc123secret'].join();
      await expectLater(
        service.query(MemoryQuery(sourceId: secretSourceId)),
        throwsMemory(MemoryErrorCode.invalidSource),
      );
    });

    test('pages newest first', () async {
      for (var index = 0; index < 3; index++) {
        now = base.add(Duration(minutes: index));
        await service.contribute(contribution(value: 'memory $index'));
      }

      final page = await service.query(const MemoryQuery(limit: 2));
      expect(page, hasLength(2));
      expect(page.first.item.value, 'memory 2');
      final second = await service.query(
        const MemoryQuery(limit: 2, offset: 2),
      );
      expect(second.single.item.value, 'memory 0');
    });

    test('rejects an invalid page', () async {
      await expectLater(
        service.query(const MemoryQuery(limit: 0)),
        throwsMemory(MemoryErrorCode.invalidLimit),
      );
      await expectLater(
        service.query(const MemoryQuery(limit: 201)),
        throwsMemory(MemoryErrorCode.invalidLimit),
      );
      await expectLater(
        service.query(const MemoryQuery(offset: -1)),
        throwsMemory(MemoryErrorCode.invalidLimit),
      );
    });

    test('history is empty for an unknown memory', () async {
      expect(await service.getHistory('missing'), isEmpty);
    });

    test('history page is validated', () async {
      await expectLater(
        service.getHistory('any', limit: 0),
        throwsMemory(MemoryErrorCode.invalidLimit),
      );
    });
  });

  group('quota', () {
    test('reports the active count against the default cap', () async {
      await service.contribute(contribution());
      await service.contribute(contribution(value: 'second'));

      final quota = await service.quotaStatus();

      expect(quota.activeItems, 2);
      expect(quota.softCap, 10000);
      expect(quota.isAtOrAboveCap, isFalse);
    });

    test('counts only active non-deleted memories', () async {
      final first = await service.contribute(contribution());
      await service.contribute(contribution(value: 'second'));
      await service.softDelete(first.item.id);

      expect((await service.quotaStatus()).activeItems, 1);
    });
  });
}
