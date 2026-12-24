import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_models.dart';

import 'memory_service_test_support.dart';

void main() {
  setUp(setUpMemoryService);
  tearDown(() => database.close());

  const sourceA = MemorySource(
    type: MemorySourceType.notes,
    id: 'note-a',
    label: 'Note A',
  );

  group('soft delete and restore', () {
    test('soft delete keeps the row and records the event', () async {
      final created = await service.contribute(contribution());
      now = base.add(const Duration(minutes: 5));

      final deleted = await service.softDelete(created.item.id);

      expect(deleted.deletedAt, now);
      expect(deleted.updatedAt, now);
      final events = await eventsOf(created.item.id);
      expect(events.first.action, 'deleted');
      expect(events.first.actor, 'user');
    });

    test('soft delete of a deleted memory fails', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      await expectLater(
        service.softDelete(created.item.id),
        throwsMemory(MemoryErrorCode.memoryDeleted),
      );
    });

    test('soft delete of a missing memory fails', () async {
      await expectLater(
        service.softDelete('missing'),
        throwsMemory(MemoryErrorCode.memoryNotFound),
      );
    });

    test('restore clears the marker and records the event', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);
      now = base.add(const Duration(minutes: 6));

      final restored = await service.restore(created.item.id);

      expect(restored.deletedAt, isNull);
      expect(restored.updatedAt, now);
      final events = await eventsOf(created.item.id);
      expect(events.first.action, 'restored');
    });

    test('restore of a live memory fails', () async {
      final created = await service.contribute(contribution());

      await expectLater(
        service.restore(created.item.id),
        throwsMemory(MemoryErrorCode.invalidStateTransition),
      );
    });
  });

  group('purge', () {
    test('removes the item, tags, links and events', () async {
      final created = await service.contribute(
        contribution(
          tags: ['x'],
          links: [
            const MemoryLinkInput(
              targetType: 'note',
              targetId: 'n-1',
              relationship: MemoryLinkRelationship.mentions,
            ),
          ],
        ),
      );
      expect(await eventsOf(created.item.id), isNotEmpty);

      await service.purge(created.item.id);

      expect(await service.getById(created.item.id, includeDeleted: true), isNull);
      expect(await allItems(), isEmpty);
      expect(await service.getTags(created.item.id), isEmpty);
      expect(await service.getLinks(created.item.id), isEmpty);
      expect(await eventsOf(created.item.id), isEmpty);
    });

    test('works on a soft-deleted memory', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      await service.purge(created.item.id);

      expect(await allItems(), isEmpty);
    });

    test('fails for a missing memory', () async {
      await expectLater(
        service.purge('missing'),
        throwsMemory(MemoryErrorCode.memoryNotFound),
      );
    });

    test('rolls back when the delete fails', () async {
      await database.close();
      await setUpMemoryService(
        items: FailingMemoryItemDao.new,
      );
      final created = await service.contribute(contribution());

      await expectLater(
        service.purge(created.item.id),
        throwsMemory(MemoryErrorCode.storageFailure),
      );
      expect(await allItems(), hasLength(1));
      final events = await eventsOf(created.item.id);
      expect(events.map((event) => event.action), ['created']);
    });
  });

  group('suspend, orphan and reattach', () {
    test('suspends an active memory', () async {
      final created = await service.contribute(contribution());
      now = base.add(const Duration(minutes: 2));

      final suspended = await service.suspend(created.item.id);

      expect(suspended.state, 'suspended');
      final events = await eventsOf(created.item.id);
      expect(events.first.action, 'suspended');
      expect(events.first.detailJson, contains('suspended'));
    });

    test('cannot suspend twice', () async {
      final created = await service.contribute(contribution());
      await service.suspend(created.item.id);

      await expectLater(
        service.suspend(created.item.id),
        throwsMemory(MemoryErrorCode.invalidStateTransition),
      );
    });

    test('orphans an active or suspended memory', () async {
      final active = await service.contribute(contribution());
      final suspended = await service.contribute(contribution(value: 'other'));
      await service.suspend(suspended.item.id);

      expect((await service.orphan(active.item.id)).state, 'orphaned');
      expect((await service.orphan(suspended.item.id)).state, 'orphaned');
      await expectLater(
        service.orphan(active.item.id),
        throwsMemory(MemoryErrorCode.invalidStateTransition),
      );
    });

    test('reattaches a suspended memory', () async {
      final created = await service.contribute(contribution());
      await service.suspend(created.item.id);
      now = base.add(const Duration(minutes: 3));

      final reattached = await service.reattach(created.item.id);

      expect(reattached.state, 'active');
      final events = await eventsOf(created.item.id);
      expect(events.first.action, 'restored');
      expect(events.first.detailJson, contains('reattached'));
    });

    test('cannot reattach an active memory', () async {
      final created = await service.contribute(contribution());

      await expectLater(
        service.reattach(created.item.id),
        throwsMemory(MemoryErrorCode.invalidStateTransition),
      );
    });

    test('cannot change the state of a deleted memory', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      await expectLater(
        service.suspend(created.item.id),
        throwsMemory(MemoryErrorCode.memoryDeleted),
      );
    });
  });

  group('source removal', () {
    test('suspends on a soft source deletion and reattaches on restore', () async {
      final first = await service.contribute(
        contribution(source: sourceA, value: 'one'),
      );
      final second = await service.contribute(
        contribution(
          source: const MemorySource(type: MemorySourceType.notes, id: 'note-b', label: 'B'),
          value: 'two',
        ),
      );

      expect(
        await service.handleSourceRemoval(
          sourceType: MemorySourceType.notes,
          sourceId: 'note-a',
          permanent: false,
        ),
        1,
      );
      expect((await service.getById(first.item.id))!.item.state, 'suspended');
      expect((await service.getById(second.item.id))!.item.state, 'active');

      expect(
        await service.handleSourceRemoval(
          sourceType: MemorySourceType.notes,
          sourceId: 'note-a',
          permanent: false,
        ),
        0,
      );

      expect(
        await service.reattachSource(
          sourceType: MemorySourceType.notes,
          sourceId: 'note-a',
        ),
        1,
      );
      expect((await service.getById(first.item.id))!.item.state, 'active');
    });

    test('orphans on a hard source deletion', () async {
      final created = await service.contribute(contribution(source: sourceA));

      expect(
        await service.handleSourceRemoval(
          sourceType: MemorySourceType.notes,
          sourceId: 'note-a',
          permanent: true,
        ),
        1,
      );
      expect((await service.getById(created.item.id))!.item.state, 'orphaned');

      expect(
        await service.reattachSource(
          sourceType: MemorySourceType.notes,
          sourceId: 'note-a',
        ),
        1,
      );
      expect((await service.getById(created.item.id))!.item.state, 'active');
    });

    test('skips deleted memories', () async {
      final created = await service.contribute(contribution(source: sourceA));
      await service.softDelete(created.item.id);

      expect(
        await service.handleSourceRemoval(
          sourceType: MemorySourceType.notes,
          sourceId: 'note-a',
          permanent: false,
        ),
        0,
      );
    });
  });
}
