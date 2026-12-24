part of 'memory_service.dart';

/// Expiry, purge and revision pruning.
///
/// There is no background isolate: [runMaintenance] is the explicit entry
/// point, called at startup or by a test. The clock is injected, so every
/// decision is deterministic. Limits are read from `app_settings` and written
/// with their defaults on the first run so they become configurable.
mixin _RetentionOperations on _MemoryCore {
  /// Runs one maintenance pass in a single transaction.
  ///
  /// In order: expires due memories, purges soft-deleted memories past the
  /// window, prunes old revision events and reports the quota. All-or-nothing:
  /// a failure rolls the whole pass back and surfaces as
  /// [MemoryErrorCode.storageFailure]; nothing is retried automatically, and
  /// a second run after a success changes nothing (idempotent).
  Future<MemoryMaintenanceReport> runMaintenance() async {
    final settings = await _loadRetentionSettings();
    await _persistRetentionDefaults();
    final now = _clock();
    try {
      return await _items.transaction(() async {
        final expired = await _expireDue(now);
        final purged = await _purgeDeleted(now, settings);
        final pruned = await _pruneRevisionEvents(now, settings);
        return MemoryMaintenanceReport(
          expiredItems: expired,
          purgedItems: purged,
          prunedRevisionEvents: pruned,
          quota: await _quotaState(settings),
        );
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Writes the default limits for keys that are not configured yet.
  Future<void> _persistRetentionDefaults() async {
    Future<void> ensure(String key, int value) async {
      if (await _settings.getString(key) == null) {
        await _settings.setString(key, '$value');
      }
    }

    await ensure(
      MemorySettingKeys.derivedMemoryDays,
      MemoryRetentionSettings.defaultDerivedMemoryDays,
    );
    await ensure(
      MemorySettingKeys.deletedMemoryDays,
      MemoryRetentionSettings.defaultDeletedMemoryDays,
    );
    await ensure(
      MemorySettingKeys.revisionKeepCount,
      MemoryRetentionSettings.defaultRevisionKeepCount,
    );
    await ensure(
      MemorySettingKeys.revisionKeepDays,
      MemoryRetentionSettings.defaultRevisionKeepDays,
    );
    await ensure(
      MemorySettingKeys.activeItemSoftCap,
      MemoryRetentionSettings.defaultActiveItemSoftCap,
    );
  }

  /// Soft-deletes memories whose expiry is reached, with a `deleted` event.
  Future<int> _expireDue(DateTime now) async {
    final table = _items.attachedDatabase.memoryItems;
    final due =
        await (_items.attachedDatabase.select(table)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.expiresAt.isNotNull() &
                  t.expiresAt.isSmallerOrEqualValue(toUtcEpochMillis(now)),
            ))
            .get();
    for (final item in due) {
      await _items.softDeleteItem(item.id, deletedAt: now);
      await _recordEvent(
        memoryId: item.id,
        action: MemoryEventAction.deleted,
        actor: MemoryEventActor.system,
        at: now,
        detail: {'reason': 'expired'},
      );
    }
    return due.length;
  }

  /// Permanently deletes memories soft-deleted longer than the window ago.
  Future<int> _purgeDeleted(
    DateTime now,
    MemoryRetentionSettings settings,
  ) async {
    final cutoff = now.subtract(Duration(days: settings.deletedMemoryDays));
    final table = _items.attachedDatabase.memoryItems;
    final due =
        await (_items.attachedDatabase.select(table)..where(
              (t) =>
                  t.deletedAt.isNotNull() &
                  t.deletedAt.isSmallerOrEqualValue(toUtcEpochMillis(cutoff)),
            ))
            .get();
    for (final item in due) {
      await _recordEvent(
        memoryId: item.id,
        action: MemoryEventAction.purged,
        actor: MemoryEventActor.system,
        at: now,
      );
      await _items.permanentlyDeleteItem(item.id);
    }
    return due.length;
  }

  /// Keeps the newest revision events per memory: the configured count is
  /// always kept, and events younger than the configured days are kept too.
  Future<int> _pruneRevisionEvents(
    DateTime now,
    MemoryRetentionSettings settings,
  ) async {
    final cutoff = now.subtract(Duration(days: settings.revisionKeepDays));
    final table = _events.attachedDatabase.memoryEvents;
    final rows =
        await (_events.attachedDatabase.select(table)..where(
              (t) => t.action.isIn([
                MemoryEventAction.corrected.wire,
                MemoryEventAction.superseded.wire,
              ]),
            )
            ..orderBy([
              (t) => OrderingTerm.asc(t.memoryId),
              (t) => OrderingTerm.desc(t.at),
              (t) => OrderingTerm.desc(t.id),
            ]))
            .get();

    var pruned = 0;
    final seen = <String, int>{};
    for (final event in rows) {
      final rank = seen[event.memoryId] ?? 0;
      seen[event.memoryId] = rank + 1;
      if (rank < settings.revisionKeepCount) continue;
      if (!event.at.isBefore(cutoff)) continue;
      await (_events.attachedDatabase.delete(
        table,
      )..where((t) => t.id.equals(event.id))).go();
      pruned++;
    }
    return pruned;
  }
}
