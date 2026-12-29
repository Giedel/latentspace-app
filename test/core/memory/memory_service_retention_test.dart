import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/memory/memory_models.dart';

import 'memory_service_test_support.dart';

void main() {
  setUp(setUpMemoryService);
  tearDown(() => database.close());

  Future<void> setSetting(String key, String value) =>
      database.settingsDao.setValue(key, value);

  Future<String?> readSetting(String key) => database.settingsDao.getValue(key);

  group('expiry', () {
    test('expires a derived memory when its 90 days are reached', () async {
      final created = await service.contribute(
        contribution(origin: MemoryOrigin.agent),
      );
      expect(created.item.expiresAt, base.add(const Duration(days: 90)));

      now = base.add(const Duration(days: 89));
      expect((await service.runMaintenance()).expiredItems, 0);
      expect((await service.getById(created.item.id))!.item.deletedAt, isNull);

      now = base.add(const Duration(days: 90));
      final report = await service.runMaintenance();
      expect(report.expiredItems, 1);

      final hit = await service.getById(created.item.id, includeDeleted: true);
      expect(hit!.item.deletedAt, now);
      final events = await eventsOf(created.item.id);
      expect(events.first.action, 'deleted');
      expect(events.first.actor, 'system');
      expect(events.first.detailJson, contains('expired'));
    });

    test('keeps explicit user memory until deleted', () async {
      final created = await service.contribute(contribution());
      now = base.add(const Duration(days: 1000));

      expect((await service.runMaintenance()).expiredItems, 0);
      expect((await service.getById(created.item.id))!.item.deletedAt, isNull);
    });

    test('honors a configured derived window', () async {
      await setSetting(MemorySettingKeys.derivedMemoryDays, '1');
      final created = await service.contribute(
        contribution(origin: MemoryOrigin.agent),
      );

      expect(created.item.expiresAt, base.add(const Duration(days: 1)));
      now = base.add(const Duration(days: 2));
      expect((await service.runMaintenance()).expiredItems, 1);
    });
  });

  group('soft-delete purge window', () {
    test('purges only after the 30-day window', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      now = base.add(const Duration(days: 29));
      expect((await service.runMaintenance()).purgedItems, 0);
      expect(
        await service.getById(created.item.id, includeDeleted: true),
        isNotNull,
      );

      now = base.add(const Duration(days: 30));
      expect((await service.runMaintenance()).purgedItems, 1);
      expect(
        await service.getById(created.item.id, includeDeleted: true),
        isNull,
      );
      expect(await eventsOf(created.item.id), isEmpty);
    });

    test('a memory deleted before the start keeps the full window', () async {
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);
      final start = base.add(const Duration(days: 100));

      for (final (day, purged) in [(100, 0), (129, 0), (130, 1)]) {
        now = base.add(Duration(days: day));
        final report = await service.runMaintenance(retentionStart: start);
        expect(report.purgedItems, purged, reason: 'day $day');
      }
    });

    test('honors a configured purge window', () async {
      await setSetting(MemorySettingKeys.deletedMemoryDays, '1');
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      now = base.add(const Duration(days: 2));
      expect((await service.runMaintenance()).purgedItems, 1);
    });

    test('persists the default limits on the first run', () async {
      expect(await readSetting(MemorySettingKeys.deletedMemoryDays), isNull);

      await service.runMaintenance();

      expect(await readSetting(MemorySettingKeys.derivedMemoryDays), '90');
      expect(await readSetting(MemorySettingKeys.deletedMemoryDays), '30');
      expect(await readSetting(MemorySettingKeys.revisionKeepCount), '5');
      expect(await readSetting(MemorySettingKeys.revisionKeepDays), '90');
      expect(await readSetting(MemorySettingKeys.activeItemSoftCap), '10000');
    });

    test('falls back to the default for a malformed setting', () async {
      await setSetting(MemorySettingKeys.deletedMemoryDays, 'not-a-number');
      final created = await service.contribute(contribution());
      await service.softDelete(created.item.id);

      now = base.add(const Duration(days: 29));
      expect((await service.runMaintenance()).purgedItems, 0);
      now = base.add(const Duration(days: 30));
      expect((await service.runMaintenance()).purgedItems, 1);
    });

    test(
      'falls back to defaults for zero, negative and huge settings',
      () async {
        await setSetting(MemorySettingKeys.derivedMemoryDays, '0');
        await setSetting(MemorySettingKeys.deletedMemoryDays, '-1');
        await setSetting(MemorySettingKeys.revisionKeepCount, '999999');
        await setSetting(MemorySettingKeys.revisionKeepDays, '0');
        await setSetting(MemorySettingKeys.activeItemSoftCap, '-5');

        final derived = await service.contribute(
          contribution(origin: MemoryOrigin.agent),
        );
        expect(derived.item.expiresAt, base.add(const Duration(days: 90)));
        expect(derived.quota.softCap, 10000);

        await setSetting(
          MemorySettingKeys.derivedMemoryDays,
          '999999999999999999999999999',
        );
        final deleted = await service.contribute(contribution(value: 'x'));
        await service.softDelete(deleted.item.id);
        now = base.add(const Duration(days: 29));
        expect((await service.runMaintenance()).purgedItems, 0);
        now = base.add(const Duration(days: 30));
        expect((await service.runMaintenance()).purgedItems, 1);
      },
    );
  });

  group('revision pruning', () {
    Future<String> memoryWithSevenRevisions() async {
      final created = await service.contribute(contribution(value: 'v0'));
      for (var revision = 1; revision <= 7; revision++) {
        now = base.add(Duration(minutes: revision));
        await service.correct(id: created.item.id, value: 'v$revision');
      }
      return created.item.id;
    }

    Future<int> correctedEvents(String id) async =>
        (await eventsOf(id))
            .where((event) => event.action == 'corrected')
            .length;

    test('keeps every revision inside the day window', () async {
      final id = await memoryWithSevenRevisions();

      now = base.add(const Duration(days: 10));
      final report = await service.runMaintenance();

      expect(report.prunedRevisionEvents, 0);
      expect(await correctedEvents(id), 7);
    });

    test('keeps the newest five after the window', () async {
      final id = await memoryWithSevenRevisions();

      now = base.add(const Duration(days: 91));
      final report = await service.runMaintenance();

      expect(report.prunedRevisionEvents, 2);
      expect(await correctedEvents(id), 5);
      final remaining = (await eventsOf(id))
          .where((event) => event.action == 'corrected')
          .map((event) => event.newValue)
          .toSet();
      expect(remaining, {'v3', 'v4', 'v5', 'v6', 'v7'});
    });

    test('honors a configured keep count', () async {
      await setSetting(MemorySettingKeys.revisionKeepCount, '2');
      final id = await memoryWithSevenRevisions();

      now = base.add(const Duration(days: 91));
      expect((await service.runMaintenance()).prunedRevisionEvents, 5);
      expect(await correctedEvents(id), 2);
    });

    test('prunes each memory independently and keeps created events', () async {
      final first = await memoryWithSevenRevisions();
      now = base.add(const Duration(minutes: 1));
      final second = await service.contribute(contribution(value: 'other'));
      now = base.add(Duration(minutes: 1));
      await service.correct(id: second.item.id, value: 'other v2');

      now = base.add(const Duration(days: 91));
      await service.runMaintenance();

      expect(await correctedEvents(first), 5);
      expect(await correctedEvents(second.item.id), 1);
      expect(
        (await eventsOf(second.item.id))
            .where((event) => event.action == 'created'),
        hasLength(1),
      );
    });
  });

  group('quota', () {
    test('warns at the soft cap without dropping data', () async {
      await setSetting(MemorySettingKeys.activeItemSoftCap, '2');
      final first = await service.contribute(contribution(value: 'one'));
      final second = await service.contribute(contribution(value: 'two'));
      final third = await service.contribute(contribution(value: 'three'));

      expect(first.quota.isAtOrAboveCap, isFalse);
      expect(second.quota.isAtOrAboveCap, isTrue);
      expect(third.quota.isAtOrAboveCap, isTrue);
      expect(await allItems(), hasLength(3));
    });
  });

  group('idempotency', () {
    test('a second run changes nothing', () async {
      await service.contribute(contribution(origin: MemoryOrigin.agent));
      final deleted = await service.contribute(contribution(value: 'x'));
      await service.softDelete(deleted.item.id);

      now = base.add(const Duration(days: 100));
      final first = await service.runMaintenance();
      expect(first.expiredItems, 1);
      expect(first.purgedItems, 1);

      final second = await service.runMaintenance();
      expect(second.expiredItems, 0);
      expect(second.purgedItems, 0);
      expect(second.prunedRevisionEvents, 0);
    });
  });

  group('failure handling', () {
    test('rolls back the whole pass and does not retry', () async {
      await database.close();
      final failing = FailingMemoryItemDao.new;
      late FailingMemoryItemDao dao;
      await setUpMemoryService(items: (database) => dao = failing(database));
      final derived = await service.contribute(
        contribution(origin: MemoryOrigin.agent),
      );
      final deleted = await service.contribute(contribution(value: 'x'));
      await service.softDelete(deleted.item.id);

      now = base.add(const Duration(days: 91));
      await expectLater(
        service.runMaintenance(),
        throwsMemory(MemoryErrorCode.storageFailure),
      );

      expect(dao.deleteAttempts, 1);
      final derivedHit = await service.getById(
        derived.item.id,
        includeDeleted: true,
      );
      expect(derivedHit!.item.deletedAt, isNull, reason: 'expiry rolled back');
      expect(
        await service.getById(deleted.item.id, includeDeleted: true),
        isNotNull,
        reason: 'purge rolled back',
      );
      expect(await readSetting(MemorySettingKeys.derivedMemoryDays), isNull);
      expect(await readSetting(MemorySettingKeys.deletedMemoryDays), isNull);
      expect(await readSetting(MemorySettingKeys.revisionKeepCount), isNull);
      expect(await readSetting(MemorySettingKeys.revisionKeepDays), isNull);
      expect(await readSetting(MemorySettingKeys.activeItemSoftCap), isNull);
    });

    test('maps a settings read failure to storageFailure', () async {
      await database.close();
      await setUpMemoryService(
        settings: (database) =>
            FailingReadSettingsRepository(database.settingsDao),
      );

      await expectLater(
        service.runMaintenance(),
        throwsMemory(MemoryErrorCode.storageFailure),
      );
    });
  });

  group('empty store', () {
    test('reports zeros', () async {
      final report = await service.runMaintenance();

      expect(report.expiredItems, 0);
      expect(report.purgedItems, 0);
      expect(report.prunedRevisionEvents, 0);
      expect(report.quota.activeItems, 0);
    });
  });
}
