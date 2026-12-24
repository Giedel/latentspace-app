import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_models.dart';

import 'memory_service_test_support.dart';

void main() {
  setUp(setUpMemoryService);
  tearDown(() => database.close());

  group('contribute', () {
    test('creates the item, event, tags and links in one write', () async {
      final result = await service.contribute(
        contribution(
          value: '  Prefers dark mode  ',
          memoryKey: 'Theme Preference',
          tags: ['UI', '#ui', 'Evening'],
          links: [
            const MemoryLinkInput(
              targetType: 'conversation',
              targetId: 'c-1',
              relationship: MemoryLinkRelationship.derivedFrom,
            ),
          ],
          confidence: 0.75,
        ),
      );

      expect(result.outcome, MemoryWriteOutcome.created);
      final item = result.item;
      expect(item.id, 'id-1');
      expect(item.value, 'Prefers dark mode');
      expect(item.kind, 'preference');
      expect(item.memoryKey, 'theme-preference');
      expect(item.sourceType, 'user');
      expect(item.sourceLabel, 'User');
      expect(item.origin, 'user');
      expect(item.sensitivity, 'normal');
      expect(item.confidence, 0.75);
      expect(item.revision, 1);
      expect(item.state, 'active');
      expect(item.createdAt, base);
      expect(item.updatedAt, base);
      expect(item.lastAccessedAt, isNull);
      expect(item.deletedAt, isNull);
      expect(item.expiresAt, isNull);

      expect(await service.getTags(item.id), ['evening', 'ui']);
      final links = await service.getLinks(item.id);
      expect(links, hasLength(1));
      expect(links.single.targetType, 'conversation');
      expect(links.single.targetId, 'c-1');
      expect(links.single.relationship, 'derived_from');

      final events = await eventsOf(item.id);
      expect(events, hasLength(1));
      expect(events.single.action, 'created');
      expect(events.single.actor, 'user');
      expect(events.single.newValue, 'Prefers dark mode');
      expect(events.single.at, base);
    });

    test('records an agent actor for inferred memories', () async {
      final result = await service.contribute(
        contribution(origin: MemoryOrigin.agent, value: 'Usually works late'),
      );

      final events = await eventsOf(result.item.id);
      expect(events.single.actor, 'agent');
    });

    test('computes the SHA-256 of the normalized value', () async {
      final result = await service.contribute(contribution(value: ' hello '));

      expect(
        result.item.contentHash,
        '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824',
      );
    });

    test('keeps the source id and label', () async {
      final result = await service.contribute(
        contribution(
          source: const MemorySource(
            type: MemorySourceType.notes,
            id: 'note-7',
            label: 'Grocery list',
          ),
        ),
      );

      expect(result.item.sourceType, 'notes');
      expect(result.item.sourceId, 'note-7');
      expect(result.item.sourceLabel, 'Grocery list');
    });

    test('stores a restricted request as restricted', () async {
      final result = await service.contribute(
        contribution(sensitivity: MemorySensitivity.restricted),
      );

      expect(result.item.sensitivity, 'restricted');
    });

    test('raises finance rules to sensitive', () async {
      final result = await service.contribute(
        contribution(kind: MemoryKind.financeRule, value: 'Save 20% monthly'),
      );

      expect(result.item.sensitivity, 'sensitive');
    });

    test('gives derived memories the retention expiry', () async {
      final result = await service.contribute(
        contribution(origin: MemoryOrigin.agent),
      );

      expect(result.item.expiresAt, base.add(const Duration(days: 90)));
    });

    test('keeps explicit user memories without expiry', () async {
      final result = await service.contribute(contribution());

      expect(result.item.expiresAt, isNull);
    });

    test('honors an explicit expiry', () async {
      final expiresAt = base.add(const Duration(days: 3));
      final result = await service.contribute(
        contribution(origin: MemoryOrigin.agent, expiresAt: expiresAt),
      );

      expect(result.item.expiresAt, expiresAt);
    });

    test('rejects an expiry in the past', () async {
      await expectLater(
        service.contribute(
          contribution(expiresAt: base.subtract(const Duration(minutes: 1))),
        ),
        throwsMemory(MemoryErrorCode.invalidExpiry),
      );
      expect(await allItems(), isEmpty);
    });

    test('rejects invalid content without writing anything', () async {
      const cases = {
        '': MemoryErrorCode.emptyValue,
        '   ': MemoryErrorCode.emptyValue,
        '<b>x</b>': MemoryErrorCode.htmlContent,
        'password: hunter2': MemoryErrorCode.credentialLikeContent,
      };
      for (final entry in cases.entries) {
        await expectLater(
          service.contribute(contribution(value: entry.key)),
          throwsMemory(entry.value),
          reason: entry.key,
        );
      }
      expect(await allItems(), isEmpty);
    });

    test('rejects a missing source label', () async {
      await expectLater(
        service.contribute(
          contribution(
            source: const MemorySource(
              type: MemorySourceType.user,
              label: '  ',
            ),
          ),
        ),
        throwsMemory(MemoryErrorCode.invalidSource),
      );
      expect(await allItems(), isEmpty);
    });

    test('rejects out-of-range confidence', () async {
      await expectLater(
        service.contribute(contribution(confidence: 1.5)),
        throwsMemory(MemoryErrorCode.invalidConfidence),
      );
    });

    test('a duplicate key and value is a no-op', () async {
      final first = await service.contribute(
        contribution(memoryKey: 'theme', value: 'Dark mode'),
      );
      now = base.add(const Duration(minutes: 5));
      final second = await service.contribute(
        contribution(memoryKey: 'theme', value: ' Dark mode '),
      );

      expect(second.outcome, MemoryWriteOutcome.duplicate);
      expect(second.item.id, first.item.id);
      expect(await allItems(), hasLength(1));
      expect(await eventsOf(first.item.id), hasLength(1));
    });

    test('a duplicate value without a key is a no-op', () async {
      final first = await service.contribute(contribution());
      final second = await service.contribute(contribution());

      expect(second.outcome, MemoryWriteOutcome.duplicate);
      expect(second.item.id, first.item.id);
      expect(await allItems(), hasLength(1));
    });

    test('the same key with a different value needs an explicit update', () async {
      await service.contribute(
        contribution(memoryKey: 'theme', value: 'Dark mode'),
      );

      await expectLater(
        service.contribute(
          contribution(memoryKey: 'theme', value: 'Light mode'),
        ),
        throwsMemory(MemoryErrorCode.memoryConflict),
      );
      expect(await allItems(), hasLength(1));
    });

    test('rolls back the item and event when a child write fails', () async {
      await database.close();
      await setUpMemoryService(tags: FailingMemoryTagDao.new);

      await expectLater(
        service.contribute(contribution(tags: ['explode'])),
        throwsA(isA<StateError>()),
      );
      expect(await allItems(), isEmpty);
      expect(await eventsOf('id-1'), isEmpty);
    });
  });
}
