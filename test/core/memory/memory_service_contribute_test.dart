import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_policy.dart';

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
      };
      for (final entry in cases.entries) {
        await expectLater(
          service.contribute(contribution(value: entry.key)),
          throwsMemory(entry.value),
          reason: entry.key,
        );
      }
      final credentialValue = ['password', ': ', 'hunter2'].join();
      await expectLater(
        service.contribute(contribution(value: credentialValue)),
        throwsMemory(MemoryErrorCode.credentialLikeContent),
      );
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

    test(
      'the same key with a different value needs an explicit update',
      () async {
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
      },
    );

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

    test('identical content with a different key is a duplicate', () async {
      final first = await service.contribute(
        contribution(memoryKey: 'first-key', value: 'Dark mode'),
      );

      final second = await service.contribute(
        contribution(memoryKey: 'second-key', value: ' Dark mode '),
      );

      expect(second.outcome, MemoryWriteOutcome.duplicate);
      expect(second.item.id, first.item.id);
      expect(second.item.memoryKey, 'first-key');
      expect(await allItems(), hasLength(1));
      expect(await eventsOf(first.item.id), hasLength(1));
    });

    test('duplicate can raise but never lower sensitivity', () async {
      final restricted = await service.contribute(
        contribution(
          value: 'restricted fact',
          sensitivity: MemorySensitivity.restricted,
        ),
      );
      now = base.add(const Duration(minutes: 1));
      final lowered = await service.contribute(
        contribution(
          value: 'restricted fact',
          sensitivity: MemorySensitivity.normal,
        ),
      );
      expect(lowered.outcome, MemoryWriteOutcome.duplicate);
      expect(lowered.item.sensitivity, 'restricted');
      expect(lowered.item.updatedAt, base);
      expect(await eventsOf(restricted.item.id), hasLength(1));

      final normal = await service.contribute(
        contribution(value: 'normal fact'),
      );
      now = base.add(const Duration(minutes: 2));
      final raised = await service.contribute(
        contribution(
          value: 'normal fact',
          sensitivity: MemorySensitivity.restricted,
        ),
      );
      expect(raised.outcome, MemoryWriteOutcome.duplicate);
      expect(raised.item.id, normal.item.id);
      expect(raised.item.sensitivity, 'restricted');
      expect(raised.item.updatedAt, now);
      expect(raised.item.revision, 1);
      final events = await eventsOf(normal.item.id);
      expect(events.map((event) => event.action), ['updated', 'created']);
      expect(events.first.actor, 'user');
      expect(events.first.detailJson, contains('sensitivity_raised'));

      final agentNormal = await service.contribute(
        contribution(value: 'agent fact'),
      );
      now = base.add(const Duration(minutes: 3));
      final agentRaised = await service.contribute(
        contribution(
          value: 'agent fact',
          origin: MemoryOrigin.agent,
          sensitivity: MemorySensitivity.sensitive,
        ),
      );
      expect(agentRaised.item.id, agentNormal.item.id);
      expect(agentRaised.item.sensitivity, 'sensitive');
      final agentEvents = await eventsOf(agentNormal.item.id);
      expect(agentEvents.first.action, 'updated');
      expect(agentEvents.first.actor, 'agent');
    });

    test('deduplication is scoped to the workspace', () async {
      await createTestWorkspace('ws-a');
      await createTestWorkspace('ws-b');

      final global = await service.contribute(
        contribution(memoryKey: 'theme', value: 'Dark mode'),
      );
      final inA = await service.contribute(
        contribution(
          memoryKey: 'theme',
          value: 'Light mode',
          workspaceId: 'ws-a',
        ),
      );
      final inB = await service.contribute(
        contribution(
          memoryKey: 'theme',
          value: 'Blue mode',
          workspaceId: 'ws-b',
        ),
      );
      expect(inA.outcome, MemoryWriteOutcome.created);
      expect(inB.outcome, MemoryWriteOutcome.created);
      expect(await allItems(), hasLength(3));

      final duplicateA = await service.contribute(
        contribution(
          memoryKey: 'theme',
          value: ' Light mode ',
          workspaceId: 'ws-a',
        ),
      );
      expect(duplicateA.outcome, MemoryWriteOutcome.duplicate);
      expect(duplicateA.item.id, inA.item.id);

      await expectLater(
        service.contribute(
          contribution(
            memoryKey: 'theme',
            value: 'Other mode',
            workspaceId: 'ws-a',
          ),
        ),
        throwsMemory(MemoryErrorCode.memoryConflict),
      );

      final darkInB = await service.contribute(
        contribution(value: 'Dark mode', workspaceId: 'ws-b'),
      );
      expect(darkInB.outcome, MemoryWriteOutcome.created);

      final duplicateGlobal = await service.contribute(
        contribution(memoryKey: 'other', value: 'Dark mode'),
      );
      expect(duplicateGlobal.outcome, MemoryWriteOutcome.duplicate);
      expect(duplicateGlobal.item.id, global.item.id);
    });

    test('key dedupe scans past the DAO default page size', () async {
      final targetHash = const MemoryPolicy().hashOf('oldest value');
      for (var index = 0; index <= 50; index++) {
        final value = index == 0 ? 'oldest value' : 'value $index';
        await insertStoredMemory(
          id: 'stored-$index',
          memoryKey: 'shared-key',
          value: value,
          contentHash: index == 0
              ? targetHash
              : const MemoryPolicy().hashOf(value),
          at: base.add(Duration(minutes: index)),
        );
      }

      final result = await service.contribute(
        contribution(memoryKey: 'shared-key', value: 'oldest value'),
      );

      expect(result.outcome, MemoryWriteOutcome.duplicate);
      expect(result.item.id, 'stored-0');
    });

    test(
      'hash dedupe scans past the DAO page size across workspaces',
      () async {
        await createTestWorkspace('ws-a');
        await createTestWorkspace('ws-b');
        final sharedValue = 'shared value';
        final sharedHash = const MemoryPolicy().hashOf(sharedValue);
        for (var index = 0; index <= 50; index++) {
          await insertStoredMemory(
            id: 'other-$index',
            workspaceId: 'ws-a',
            value: sharedValue,
            contentHash: sharedHash,
            at: base.add(Duration(minutes: index + 1)),
          );
        }
        await insertStoredMemory(
          id: 'target-b',
          workspaceId: 'ws-b',
          value: sharedValue,
          contentHash: sharedHash,
          at: base,
        );

        final result = await service.contribute(
          contribution(value: sharedValue, workspaceId: 'ws-b'),
        );

        expect(result.outcome, MemoryWriteOutcome.duplicate);
        expect(result.item.id, 'target-b');
      },
    );

    test('rejects unsafe workspace ids without writing', () async {
      for (final workspace in [
        'ws 1',
        'ws\u0000x',
        '<b>ws</b>',
        'a' * (MemoryPolicy.maxWorkspaceIdLength + 1),
      ]) {
        await expectLater(
          service.contribute(contribution(workspaceId: workspace)),
          throwsMemory(MemoryErrorCode.invalidWorkspace),
          reason: workspace,
        );
      }
      expect(await allItems(), isEmpty);
    });

    test('maps a settings read failure to storageFailure', () async {
      await database.close();
      await setUpMemoryService(
        settings: (db) => FailingReadSettingsRepository(db.settingsDao),
      );

      await expectLater(
        service.contribute(contribution()),
        throwsMemory(MemoryErrorCode.storageFailure),
      );
    });
  });
}
