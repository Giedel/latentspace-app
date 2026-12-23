part of 'memory_service.dart';

/// State changes other than content correction: soft delete, restore,
/// permanent delete, suspension, orphaning and reattachment.
///
/// Each change writes its `memory_events` row in the same transaction as the
/// row update, so a memory never changes without its audit entry.
mixin _LifecycleOperations on _MemoryCore {
  /// Soft-deletes a live memory and records a `deleted` event.
  Future<MemoryItem> softDelete(
    String id, {
    MemoryEventActor actor = MemoryEventActor.user,
  }) async {
    final now = _clock();
    try {
      return await _items.transaction(() async {
        await _requireLiveItem(id);
        await _items.softDeleteItem(id, deletedAt: now);
        await _recordEvent(
          memoryId: id,
          action: MemoryEventAction.deleted,
          actor: actor,
          at: now,
        );
        return (await _items.findById(id))!;
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Clears a soft delete and records a `restored` event.
  Future<MemoryItem> restore(
    String id, {
    MemoryEventActor actor = MemoryEventActor.user,
  }) async {
    final now = _clock();
    try {
      return await _items.transaction(() async {
        final item = await _requireItem(id);
        if (item.deletedAt == null) {
          throw MemoryException(
            MemoryErrorCode.invalidStateTransition,
            'Memory is not deleted',
            memoryId: id,
          );
        }
        await _items.restoreItem(id, updatedAt: now);
        await _recordEvent(
          memoryId: id,
          action: MemoryEventAction.restored,
          actor: actor,
          at: now,
        );
        return (await _items.findById(id))!;
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Permanently deletes a memory.
  ///
  /// Tags, links and events are removed by the table cascades. The `purged`
  /// event is written before the row is deleted, inside the same transaction;
  /// because it belongs to the deleted memory it is removed by the cascade
  /// with it. The operation is therefore all-or-nothing: either the memory
  /// and all its rows are gone, or nothing changed.
  Future<void> purge(
    String id, {
    MemoryEventActor actor = MemoryEventActor.system,
  }) async {
    final now = _clock();
    try {
      await _items.transaction(() async {
        await _requireItem(id);
        await _recordEvent(
          memoryId: id,
          action: MemoryEventAction.purged,
          actor: actor,
          at: now,
        );
        await _items.permanentlyDeleteItem(id);
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Pauses a memory, for example because its source was archived.
  Future<MemoryItem> suspend(
    String id, {
    String reason = 'suspended',
    MemoryEventActor actor = MemoryEventActor.user,
  }) => _setState(
    id: id,
    target: MemoryState.suspended,
    action: MemoryEventAction.suspended,
    allowedFrom: const {MemoryState.active},
    actor: actor,
    reason: reason,
  );

  /// Marks a memory as detached from a source that no longer exists.
  Future<MemoryItem> orphan(
    String id, {
    String reason = 'source_missing',
    MemoryEventActor actor = MemoryEventActor.user,
  }) => _setState(
    id: id,
    target: MemoryState.orphaned,
    action: MemoryEventAction.orphaned,
    allowedFrom: const {MemoryState.active, MemoryState.suspended},
    actor: actor,
    reason: reason,
  );

  /// Makes a suspended or orphaned memory active again.
  Future<MemoryItem> reattach(
    String id, {
    MemoryEventActor actor = MemoryEventActor.user,
  }) => _setState(
    id: id,
    target: MemoryState.active,
    action: MemoryEventAction.restored,
    allowedFrom: const {MemoryState.suspended, MemoryState.orphaned},
    actor: actor,
    reason: 'reattached',
  );

  /// Suspends (soft source deletion) or orphans (hard source deletion) every
  /// live memory of one source.
  ///
  /// Idempotent: memories already in the target state are skipped, so a
  /// second call writes no events. Returns how many memories changed.
  Future<int> handleSourceRemoval({
    required MemorySourceType sourceType,
    required String sourceId,
    required bool permanent,
  }) async {
    final target = permanent ? MemoryState.orphaned : MemoryState.suspended;
    final action = permanent
        ? MemoryEventAction.orphaned
        : MemoryEventAction.suspended;
    final allowedFrom = permanent
        ? const {MemoryState.active, MemoryState.suspended}
        : const {MemoryState.active};
    final reason = permanent ? 'source_deleted' : 'source_archived';

    var changed = 0;
    for (final id in await _idsForSource(sourceType, sourceId)) {
      final item = await _items.findById(id);
      if (item == null || item.deletedAt != null) continue;
      final current = MemoryState.fromWire(item.state);
      if (current == target || !allowedFrom.contains(current)) continue;
      await _setState(
        id: id,
        target: target,
        action: action,
        allowedFrom: allowedFrom,
        actor: MemoryEventActor.system,
        reason: reason,
      );
      changed++;
    }
    return changed;
  }

  /// Makes every suspended or orphaned memory of one source active again,
  /// for example when the source record is restored.
  ///
  /// Idempotent. Returns how many memories changed.
  Future<int> reattachSource({
    required MemorySourceType sourceType,
    required String sourceId,
  }) async {
    var changed = 0;
    for (final id in await _idsForSource(sourceType, sourceId)) {
      final item = await _items.findById(id);
      if (item == null || item.deletedAt != null) continue;
      final current = MemoryState.fromWire(item.state);
      if (current == MemoryState.active) continue;
      await _setState(
        id: id,
        target: MemoryState.active,
        action: MemoryEventAction.restored,
        allowedFrom: const {MemoryState.suspended, MemoryState.orphaned},
        actor: MemoryEventActor.system,
        reason: 'source_restored',
      );
      changed++;
    }
    return changed;
  }

  /// Every non-deleted memory id of one source, paged without mutating rows.
  Future<List<String>> _idsForSource(
    MemorySourceType sourceType,
    String sourceId,
  ) async {
    final ids = <String>[];
    var offset = 0;
    while (true) {
      final page = await _items.getItems(
        sourceType: sourceType.wire,
        sourceId: sourceId,
        limit: MemoryQuery.maxLimit,
        offset: offset,
      );
      ids.addAll([for (final item in page) item.id]);
      if (page.length < MemoryQuery.maxLimit) break;
      offset += page.length;
    }
    return ids;
  }

  /// Moves one live memory to [target] and records [action].
  Future<MemoryItem> _setState({
    required String id,
    required MemoryState target,
    required MemoryEventAction action,
    required Set<MemoryState> allowedFrom,
    required MemoryEventActor actor,
    required String reason,
  }) async {
    final now = _clock();
    try {
      return await _items.transaction(() async {
        final item = await _requireLiveItem(id);
        final current = MemoryState.fromWire(item.state);
        if (current == target || !allowedFrom.contains(current)) {
          throw MemoryException(
            MemoryErrorCode.invalidStateTransition,
            'Memory cannot change to that state',
            memoryId: id,
          );
        }
        await _items.updateItem(
          id,
          MemoryItemsCompanion(
            state: Value(target.wire),
            updatedAt: Value(now),
          ),
        );
        await _recordEvent(
          memoryId: id,
          action: action,
          actor: actor,
          at: now,
          detail: {'reason': reason},
        );
        return (await _items.findById(id))!;
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }
}
