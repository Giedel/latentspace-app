part of 'memory_service.dart';

/// Expiry, purge and revision pruning.
///
/// There is no background isolate: [runMaintenance] is the explicit entry
/// point, called at startup or by a test. The clock is injected, so every
/// decision is deterministic. Limits are read from `app_settings` and written
/// with their defaults on the first run so they become configurable. Permanent
/// purge deliberately erases the item, its tags, links and all audit rows; no
/// `purged` event survives the cascade.
mixin _RetentionOperations on _MemoryCore {
  /// Runs one maintenance pass in a single transaction.
  ///
  /// In order: loads and persists retention settings defaults, expires due
  /// memories, purges soft-deleted memories past the window, prunes old
  /// revision events and reports the quota. Settings reads/writes and every
  /// data change share the transaction. All-or-nothing: a failure (including
  /// a settings DB failure) rolls the whole pass back and surfaces as
  /// [MemoryErrorCode.storageFailure]; nothing is retried automatically, and
  /// a second run after a success changes nothing (idempotent).
  ///
  /// Memories deleted before [retentionStart] keep the full window from then
  /// on, because the user could not see or restore them earlier.
  Future<MemoryMaintenanceReport> runMaintenance({
    DateTime? retentionStart,
  }) async {
    final now = _clock();
    try {
      return await _items.transaction(() async {
        final settings = await _loadRetentionSettings();
        await _persistRetentionDefaults();
        final expired = await _expireDue(now);
        final purged = await _purgeDeleted(now, settings, retentionStart);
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

  /// Writes the default limits for keys that are missing or out of bounds.
  ///
  /// Invalid stored values are healed to the default so the stored settings
  /// stay within the same bounds enforced on read.
  Future<void> _persistRetentionDefaults() async {
    Future<void> ensure(
      String key,
      int value, {
      required int min,
      required int max,
    }) async {
      final raw = await _settings.getString(key);
      final parsed = raw == null ? null : int.tryParse(raw.trim());
      if (parsed == null || parsed < min || parsed > max) {
        await _settings.setString(key, '$value');
      }
    }

    await ensure(
      MemorySettingKeys.derivedMemoryDays,
      MemoryRetentionSettings.defaultDerivedMemoryDays,
      min: MemoryRetentionSettings.minDayWindow,
      max: MemoryRetentionSettings.maxDayWindow,
    );
    await ensure(
      MemorySettingKeys.deletedMemoryDays,
      MemoryRetentionSettings.defaultDeletedMemoryDays,
      min: MemoryRetentionSettings.minDayWindow,
      max: MemoryRetentionSettings.maxDayWindow,
    );
    await ensure(
      MemorySettingKeys.revisionKeepCount,
      MemoryRetentionSettings.defaultRevisionKeepCount,
      min: MemoryRetentionSettings.minRevisionKeepCount,
      max: MemoryRetentionSettings.maxRevisionKeepCount,
    );
    await ensure(
      MemorySettingKeys.revisionKeepDays,
      MemoryRetentionSettings.defaultRevisionKeepDays,
      min: MemoryRetentionSettings.minDayWindow,
      max: MemoryRetentionSettings.maxDayWindow,
    );
    await ensure(
      MemorySettingKeys.activeItemSoftCap,
      MemoryRetentionSettings.defaultActiveItemSoftCap,
      min: MemoryRetentionSettings.minActiveItemSoftCap,
      max: MemoryRetentionSettings.maxActiveItemSoftCap,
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
  ///
  /// The cascade erases each item's tags, links and all of its audit rows, so
  /// no `purged` event is written (it would be deleted immediately with the
  /// item).
  Future<int> _purgeDeleted(
    DateTime now,
    MemoryRetentionSettings settings,
    DateTime? retentionStart,
  ) async {
    final cutoff = now.subtract(Duration(days: settings.deletedMemoryDays));
    // No window that began at or after the start can be over yet.
    if (retentionStart != null && cutoff.isBefore(retentionStart)) return 0;
    final table = _items.attachedDatabase.memoryItems;
    final due =
        await (_items.attachedDatabase.select(table)..where(
              (t) =>
                  t.deletedAt.isNotNull() &
                  t.deletedAt.isSmallerOrEqualValue(toUtcEpochMillis(cutoff)),
            ))
            .get();
    for (final item in due) {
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
        await (_events.attachedDatabase.select(table)
              ..where(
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
