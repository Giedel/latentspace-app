import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_models.dart';

import 'memory_service_test_support.dart';

void main() {
  setUp(setUpMemoryService);
  tearDown(() => database.close());

  group('correct', () {
    test(
      'creates a new revision and keeps the prior value in history',
      () async {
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
      },
    );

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
      final credentialValue = ['password', ': ', 'hunter2'].join();

      await expectLater(
        service.correct(id: created.item.id, value: credentialValue),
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

    test('keeps an explicit user expiry when corrected', () async {
      final expiresAt = base.add(const Duration(days: 5));
      final created = await service.contribute(
        contribution(value: 'v1', expiresAt: expiresAt),
      );
      now = base.add(const Duration(minutes: 10));

      final result = await service.correct(id: created.item.id, value: 'v2');

      expect(result.item.expiresAt, expiresAt);
    });

    test(
      'unchanged correction can raise but never lower sensitivity',
      () async {
        final restricted = await service.contribute(
          contribution(
            value: 'restricted value',
            sensitivity: MemorySensitivity.restricted,
          ),
        );
        now = base.add(const Duration(minutes: 1));
        final lowered = await service.correct(
          id: restricted.item.id,
          value: 'restricted value',
          sensitivity: MemorySensitivity.normal,
        );
        expect(lowered.outcome, MemoryWriteOutcome.unchanged);
        expect(lowered.item.sensitivity, 'restricted');
        expect(lowered.item.updatedAt, base);
        expect(await eventsOf(restricted.item.id), hasLength(1));

        final plain = await service.contribute(
          contribution(value: 'plain value'),
        );
        now = base.add(const Duration(minutes: 2));
        final raised = await service.correct(
          id: plain.item.id,
          value: 'plain value',
          sensitivity: MemorySensitivity.restricted,
          actor: MemoryEventActor.agent,
        );
        expect(raised.outcome, MemoryWriteOutcome.unchanged);
        expect(raised.item.sensitivity, 'restricted');
        expect(raised.item.revision, 1);
        expect(raised.item.updatedAt, now);
        final events = await eventsOf(plain.item.id);
        expect(events.map((event) => event.action), ['updated', 'created']);
        expect(events.first.actor, 'agent');
        expect(events.first.detailJson, contains('sensitivity_raised'));
      },
    );

    test('maps a settings read failure to storageFailure', () async {
      await database.close();
      await setUpMemoryService(
        settings: (db) => FailingReadSettingsRepository(db.settingsDao),
      );

      await expectLater(
        service.correct(id: 'any-id', value: 'new value'),
        throwsMemory(MemoryErrorCode.storageFailure),
      );
    });
  });
}
