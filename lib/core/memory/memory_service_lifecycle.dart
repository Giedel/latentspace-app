part of 'memory_service.dart';

/// State changes other than content correction: soft delete, restore,
/// permanent delete, suspension, orphaning and reattachment.
///
/// Each change writes its `memory_events` row in the same transaction as the
/// row update, so a memory never changes without its audit entry. Permanent
/// purge is the deliberate exception: it erases the item, tags, links and all
/// audit rows through the foreign-key cascades, so no event can survive.
mixin _LifecycleOperations on _MemoryCore {
  /// Soft-deletes a live memory and records a `deleted` event.
  Future<MemoryItem> softDelete(
    String id, {
    MemoryEventActor actor = MemoryEventActor.user,
  }) async {
    final now = _clock();
    try {
      final deleted = await _items.transaction(() async {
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
      _publishMemoryChange(DomainDataOperation.delete, deleted.id);
      return deleted;
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Clears a soft delete and records a `restored` event.
  ///
  /// Restoring is rejected with [MemoryErrorCode.invalidExpiry] when the
  /// memory is already expired, and with [MemoryErrorCode.memoryConflict]
  /// when a non-deleted memory in the same workspace already holds the same
  /// memory key or content hash.
  Future<MemoryItem> restore(
    String id, {
    MemoryEventActor actor = MemoryEventActor.user,
  }) async {
    final now = _clock();
    try {
      final restored = await _items.transaction(() async {
        final item = await _requireItem(id);
        if (item.deletedAt == null) {
          throw MemoryException(
            MemoryErrorCode.invalidStateTransition,
            'Memory is not deleted',
            memoryId: id,
          );
        }
        final expiresAt = item.expiresAt;
        if (expiresAt != null && !expiresAt.isAfter(now)) {
          throw MemoryException(
            MemoryErrorCode.invalidExpiry,
            'Memory has expired',
            memoryId: id,
          );
        }
        final key = item.memoryKey;
        if (key != null) {
          final sameKey = await _findActiveInWorkspaceByKey(
            key,
            item.workspaceId,
          );
          if (sameKey != null) {
            throw MemoryException(
              MemoryErrorCode.memoryConflict,
              'A live memory already uses this key in the workspace',
              memoryId: id,
              memoryKey: key,
            );
          }
        }
        final sameContent = await _findActiveInWorkspaceByHash(
          item.contentHash,
          item.workspaceId,
        );
        if (sameContent != null) {
          throw MemoryException(
            MemoryErrorCode.memoryConflict,
            'A live memory with this value already exists in the workspace',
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
      _publishMemoryChange(DomainDataOperation.restore, restored.id);
      return restored;
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Permanently deletes a memory.
  ///
  /// Permanent purge deliberately erases the item, its tags, its links and
  /// all of its audit rows through the table foreign-key cascades. No
  /// `purged` event is written because it would belong to the erased item and
  /// be deleted by the cascade with it; [actor] is kept for API compatibility
  /// only. The operation is all-or-nothing: either the memory and all its rows
  /// are gone, or nothing changed.
  Future<void> purge(
    String id, {
    MemoryEventActor actor = MemoryEventActor.system,
  }) async {
    // `actor` is intentionally unused: permanent purge leaves no event row.
    try {
      await _items.transaction(() async {
        await _requireItem(id);
        await _items.permanentlyDeleteItem(id);
      });
      _publishMemoryChange(DomainDataOperation.delete, id);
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

    try {
      return await _items.transaction(() async {
        var changed = 0;
        for (final id in await _idsForSource(sourceType, sourceId)) {
          final item = await _items.findById(id);
          if (item == null || item.deletedAt != null) continue;
          final current = MemoryState.fromWire(item.state);
          if (current == target || !allowedFrom.contains(current)) continue;
          await _setStateInTransaction(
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
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Makes every suspended or orphaned memory of one source active again,
  /// for example when the source record is restored.
  ///
  /// Idempotent. Returns how many memories changed.
  Future<int> reattachSource({
    required MemorySourceType sourceType,
    required String sourceId,
  }) async {
    try {
      return await _items.transaction(() async {
        var changed = 0;
        for (final id in await _idsForSource(sourceType, sourceId)) {
          final item = await _items.findById(id);
          if (item == null || item.deletedAt != null) continue;
          final current = MemoryState.fromWire(item.state);
          if (current == MemoryState.active) continue;
          await _setStateInTransaction(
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
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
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

  /// Moves one live memory to [target] and records [action] in its own
  /// transaction.
  Future<MemoryItem> _setState({
    required String id,
    required MemoryState target,
    required MemoryEventAction action,
    required Set<MemoryState> allowedFrom,
    required MemoryEventActor actor,
    required String reason,
  }) async {
    try {
      return await _items.transaction(
        () => _setStateInTransaction(
          id: id,
          target: target,
          action: action,
          allowedFrom: allowedFrom,
          actor: actor,
          reason: reason,
        ),
      );
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Body of [_setState] for callers that already own a transaction.
  ///
  /// Caller-supplied reasons are sanitized and bounded before they are stored
  /// in `detail_json`; unsafe values use [action]'s wire value as fallback.
  Future<MemoryItem> _setStateInTransaction({
    required String id,
    required MemoryState target,
    required MemoryEventAction action,
    required Set<MemoryState> allowedFrom,
    required MemoryEventActor actor,
    required String reason,
  }) async {
    final now = _clock();
    final item = await _requireLiveItem(id);
    final current = MemoryState.fromWire(item.state);
    if (current == target || !allowedFrom.contains(current)) {
      throw MemoryException(
        MemoryErrorCode.invalidStateTransition,
        'Memory cannot change to that state',
        memoryId: id,
      );
    }
    final safeReason = _policy.sanitizeEventReason(
      reason,
      fallback: action.wire,
    );
    await _items.updateItem(
      id,
      MemoryItemsCompanion(state: Value(target.wire), updatedAt: Value(now)),
    );
    await _recordEvent(
      memoryId: id,
      action: action,
      actor: actor,
      at: now,
      detail: {'reason': safeReason},
    );
    return (await _items.findById(id))!;
  }
}
