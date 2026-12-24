import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_models.dart';

import 'memory_service_test_support.dart';

void main() {
  setUp(setUpMemoryService);
  tearDown(() => database.close());

  group('correct', () {
    test('creates a new revision and keeps the prior value in history', () async {
      final created = await service.contribute(
        contribution(value: 'Likes tea'),
      );
      now = base.add(const Duration(minutes: 10));

      final result = await service.correct(
        id: created.item.id,
        value: '  Likes green tea  ',
      );

      expect(result.outcome, MemoryWriteOutcome.corrected);
      expect(result.item.id, created.item.id);
      expect(result.item.value, 'Likes green tea');
      expect(result.item.revision, 2);
      expect(result.item.createdAt, base);
      expect(result.item.updatedAt, now);
      expect(result.item.contentHash, isNot(created.item.contentHash));

      final history = await service.getHistory(created.item.id);
      expect(history.map((event) => event.action), ['corrected', 'created']);
      expect(history.first.priorValue, 'Likes tea');
      expect(history.first.newValue, 'Likes green tea');
      expect(history.first.actor, 'user');
    });

    test('keeps incrementing the revision', () async {
      final created = await service.contribute(contribution(value: 'v1'));
      now = base.add(const Duration(minutes: 1));
      await service.correct(id: created.item.id, value: 'v2');
      now = base.add(const Duration(minutes: 2));
      final third = await service.correct(id: created.item.id, value: 'v3');

      expect(third.item.revision, 3);
    });

    test('the same value is a no-op', () async {
      final created = await service.contribute(contribution(value: 'v1'));

      final result = await service.correct(id: created.item.id, value: ' v1 ');

      expect(result.outcome, MemoryWriteOutcome.unchanged);
      expect(result.item.revision, 1);
      expect(await eventsOf(created.item.id), hasLength(1));
    });

    test('rejects a missing memory', () async {
      await expectLater(
        service.correct(id: 'missing', value: 'new'),
        throwsMemory(MemoryErrorCode.memoryNotFound),
      );
    });

    test('rejects a deleted memory', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      await expectLater(
        service.correct(id: created.item.id, value: 'new'),
        throwsMemory(MemoryErrorCode.memoryDeleted),
      );
    });

    test('rejects a credential and keeps the stored value', () async {
      final created = await service.contribute(contribution(value: 'safe'));

      await expectLater(
        service.correct(id: created.item.id, value: 'password: hunter2'),
        throwsMemory(MemoryErrorCode.credentialLikeContent),
      );
      final hit = await service.getById(created.item.id);
      expect(hit!.item.value, 'safe');
      expect(hit.item.revision, 1);
    });

    test('raises but never lowers sensitivity', () async {
      final created = await service.contribute(
        contribution(sensitivity: MemorySensitivity.restricted),
      );

      final raised = await service.correct(
        id: created.item.id,
        value: 'my email is jane@example.com',
      );
      expect(raised.item.sensitivity, 'restricted');

      final plain = await service.contribute(contribution(value: 'plain'));
      final updated = await service.correct(
        id: plain.item.id,
        value: 'takes medication for asthma',
      );
      expect(updated.item.sensitivity, 'sensitive');
    });

    test('refreshes the expiry of a derived memory', () async {
      final created = await service.contribute(
        contribution(origin: MemoryOrigin.agent),
      );
      now = base.add(const Duration(days: 10));

      final result = await service.correct(
        id: created.item.id,
        value: 'new derived value',
      );

      expect(result.item.expiresAt, now.add(const Duration(days: 90)));
    });
  });
}
