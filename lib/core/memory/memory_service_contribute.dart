part of 'memory_service.dart';

/// Creation and correction: the only write path for memory content.
///
/// Every method applies [MemoryPolicy] itself, so the rules hold for any
/// caller and not only for the agent tools.
mixin _ContributeOperations on _MemoryCore {
  /// Stores one memory with its tags, links and `created` event.
  ///
  /// De-duplication is scoped to the contribution's workspace: null/global
  /// contributions match only global memories, and a specific workspace
  /// matches only that workspace.
  ///
  /// Key/hash precedence within that workspace:
  /// 1. A supplied key that matches an existing live memory is a duplicate
  ///    when the content hash also matches, otherwise a
  ///    [MemoryErrorCode.memoryConflict] because changing a memory needs
  ///    [correct].
  /// 2. Identical content (same hash) is always a duplicate, even when a
  ///    different key was supplied; the supplied key is ignored and the
  ///    existing item is returned.
  /// 3. With no key match and no content match, a new memory is created.
  ///
  /// A duplicate can raise stored sensitivity (requested or computed) with an
  /// `updated` event, but never lowers it; it never changes content, key,
  /// revision or insertion.
  Future<MemoryWriteResult> contribute(MemoryContribution input) async {
    final normalized = _policy.normalizeValue(input.value);
    final hash = _policy.hashOf(normalized);
    final source = _policy.validateSource(input.source);
    final key = _policy.normalizeMemoryKey(input.memoryKey);
    final tags = _policy.normalizeTags(input.tags);
    final links = _policy.validateLinks(input.links);
    final confidence = _policy.validateConfidence(input.confidence);
    final workspaceId = _policy.validateWorkspaceId(input.workspaceId);
    final sensitivity = _policy.sensitivityFor(
      kind: input.kind,
      normalizedValue: normalized,
      requested: input.sensitivity,
    );
    final now = _clock();
    final settings = await _loadRetentionSettingsOrThrow();
    final expiresAt = _policy.validateExpiry(
      input.expiresAt ??
          (input.origin == MemoryOrigin.agent
              ? now.add(Duration(days: settings.derivedMemoryDays))
              : null),
      now,
    );

    try {
      return await _items.transaction(() async {
        final existing = await _findDuplicate(
          key: key,
          hash: hash,
          workspaceId: workspaceId,
        );
        if (existing != null) {
          if (existing.contentHash != hash) {
            throw MemoryException(
              MemoryErrorCode.memoryConflict,
              'A memory with this key already exists with a different value',
              memoryId: existing.id,
              memoryKey: key,
            );
          }
          final actor = input.origin == MemoryOrigin.user
              ? MemoryEventActor.user
              : MemoryEventActor.agent;
          final updated = await _raiseSensitivityIfNeeded(
            item: existing,
            desired: sensitivity,
            actor: actor,
            at: now,
          );
          return MemoryWriteResult(
            item: updated,
            outcome: MemoryWriteOutcome.duplicate,
            quota: await _quotaState(settings),
          );
        }

        final id = input.id ?? _uuid.v4();
        await _items.insertItem(
          MemoryItemsCompanion.insert(
            id: id,
            workspaceId: workspaceId == null
                ? const Value.absent()
                : Value(workspaceId),
            kind: input.kind.wire,
            memoryKey: key == null ? const Value.absent() : Value(key),
            value: normalized,
            sourceType: source.type.wire,
            sourceId: source.id == null
                ? const Value.absent()
                : Value(source.id),
            sourceLabel: Value(source.label),
            origin: input.origin.wire,
            sensitivity: sensitivity.wire,
            confidence: confidence,
            contentHash: hash,
            state: MemoryState.active.wire,
            createdAt: now,
            updatedAt: now,
            expiresAt: expiresAt == null
                ? const Value.absent()
                : Value(expiresAt),
          ),
        );
        if (tags.isNotEmpty) {
          await _tags.insertTags([
            for (final tag in tags)
              MemoryTagsCompanion.insert(memoryId: id, tag: tag),
          ]);
        }
        for (final link in links) {
          await _links.insertLink(
            MemoryLinksCompanion.insert(
              id: _uuid.v4(),
              memoryId: id,
              targetType: link.targetType,
              targetId: link.targetId,
              relationship: link.relationship.wire,
            ),
          );
        }
        await _recordEvent(
          memoryId: id,
          action: MemoryEventAction.created,
          actor: input.origin == MemoryOrigin.user
              ? MemoryEventActor.user
              : MemoryEventActor.agent,
          at: now,
          newValue: normalized,
          detail: {'kind': input.kind.wire, 'sourceType': source.type.wire},
        );

        final created = await _items.findById(id);
        if (created == null) _storageFailure();
        return MemoryWriteResult(
          item: created,
          outcome: MemoryWriteOutcome.created,
          quota: await _quotaState(settings),
        );
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// The live memory that [contribute] would return as a duplicate of [value] in
  /// [workspaceId], or null.
  Future<MemoryItem?> findSame(String value, {String? workspaceId}) =>
      _findActiveInWorkspaceByHash(
        _policy.hashOf(_policy.normalizeValue(value)),
        _policy.validateWorkspaceId(workspaceId),
      );

  /// Replaces the value of one memory with a new revision.
  ///
  /// The item keeps its id; its value, hash, revision and update time change
  /// together, and a `corrected` event keeps the prior and new values. The
  /// stored sensitivity can only stay or rise. Correcting to the stored value
  /// is a no-op with [MemoryWriteOutcome.unchanged], except that the caller
  /// may still raise the stored sensitivity through `sensitivity` or the
  /// computed content level; that writes only sensitivity/updatedAt and an
  /// `updated` event without incrementing the revision.
  ///
  /// Expiry handling: agent/derived memories refresh their expiry to the
  /// configured derived window, while user memories keep their explicit expiry
  /// (or remain without one).
  Future<MemoryWriteResult> correct({
    required String id,
    required String value,
    MemorySensitivity? sensitivity,
    MemoryEventActor actor = MemoryEventActor.user,
  }) async {
    final normalized = _policy.normalizeValue(value);
    final hash = _policy.hashOf(normalized);
    final now = _clock();
    final settings = await _loadRetentionSettingsOrThrow();

    try {
      return await _items.transaction(() async {
        final item = await _requireLiveItem(id);
        final existingSensitivity =
            MemorySensitivity.fromWire(item.sensitivity) ??
            MemorySensitivity.normal;
        final requested = sensitivity == null
            ? existingSensitivity
            : MemorySensitivity.strictest(existingSensitivity, sensitivity);
        final kind = MemoryKind.fromWire(item.kind) ?? MemoryKind.custom;
        final effectiveSensitivity = _policy.sensitivityFor(
          kind: kind,
          normalizedValue: normalized,
          requested: requested,
        );
        if (item.contentHash == hash) {
          final updated = await _raiseSensitivityIfNeeded(
            item: item,
            desired: effectiveSensitivity,
            actor: actor,
            at: now,
          );
          return MemoryWriteResult(
            item: updated,
            outcome: MemoryWriteOutcome.unchanged,
            quota: await _quotaState(settings),
          );
        }

        final isDerived =
            MemoryOrigin.fromWire(item.origin) == MemoryOrigin.agent;
        // Agent/derived memories get a refreshed derived window. User memories
        // keep their explicit expiry (or none) so correction never silently
        // overwrites a user-chosen expiry.
        final expiresAt = isDerived
            ? now.add(Duration(days: settings.derivedMemoryDays))
            : item.expiresAt;

        await _items.updateItem(
          id,
          MemoryItemsCompanion(
            value: Value(normalized),
            contentHash: Value(hash),
            revision: Value(item.revision + 1),
            updatedAt: Value(now),
            sensitivity: Value(effectiveSensitivity.wire),
            expiresAt: expiresAt == null
                ? const Value.absent()
                : Value(expiresAt),
          ),
        );
        await _recordEvent(
          memoryId: id,
          action: MemoryEventAction.corrected,
          actor: actor,
          at: now,
          priorValue: item.value,
          newValue: normalized,
          detail: {'revision': item.revision + 1},
        );

        final updated = await _items.findById(id);
        if (updated == null) _storageFailure();
        return MemoryWriteResult(
          item: updated,
          outcome: MemoryWriteOutcome.corrected,
          quota: await _quotaState(settings),
        );
      });
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// The non-deleted memory in [workspaceId] that holds [key] or [hash].
  ///
  /// Lookups page through every matching DAO row and filter by workspace in
  /// the service, so more than the DAO default page cannot hide a match. Null
  /// [workspaceId] matches only global memories.
  ///
  /// Key precedence: when [key] matches one or more items in the workspace, a
  /// matching hash returns that item (duplicate) and a different hash returns
  /// the key owner (conflict). Only when no item has the key is the content
  /// hash checked; a matching hash is returned as a duplicate even if the
  /// caller supplied a different key.
  Future<MemoryItem?> _findDuplicate({
    required String? key,
    required String hash,
    required String? workspaceId,
  }) async {
    if (key != null) {
      final byKey = _filterWorkspace(await _activeItemsByKey(key), workspaceId);
      if (byKey.isNotEmpty) {
        for (final item in byKey) {
          if (item.contentHash == hash) return item;
        }
        return byKey.first;
      }
    }
    final byHash = _filterWorkspace(
      await _activeItemsByHash(hash),
      workspaceId,
    );
    return byHash.isEmpty ? null : byHash.first;
  }
}
