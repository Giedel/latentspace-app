part of 'memory_service.dart';

/// Creation and correction: the only write path for memory content.
///
/// Every method applies [MemoryPolicy] itself, so the rules hold for any
/// caller and not only for the agent tools.
mixin _ContributeOperations on _MemoryCore {
  /// Stores one memory with its tags, links and `created` event.
  ///
  /// De-duplicates by memory key and content hash: an identical memory is a
  /// no-op that returns the stored one, while the same key with a different
  /// value fails with [MemoryErrorCode.memoryConflict] because changing a
  /// memory needs [correct].
  Future<MemoryWriteResult> contribute(MemoryContribution input) async {
    final normalized = _policy.normalizeValue(input.value);
    final hash = _policy.hashOf(normalized);
    final source = _policy.validateSource(input.source);
    final key = _policy.normalizeMemoryKey(input.memoryKey);
    final tags = _policy.normalizeTags(input.tags);
    final links = _policy.validateLinks(input.links);
    final confidence = _policy.validateConfidence(input.confidence);
    final sensitivity = _policy.sensitivityFor(
      kind: input.kind,
      normalizedValue: normalized,
      requested: input.sensitivity,
    );
    final now = _clock();
    final settings = await _loadRetentionSettings();
    final expiresAt = _policy.validateExpiry(
      input.expiresAt ??
          (input.origin == MemoryOrigin.agent
              ? now.add(Duration(days: settings.derivedMemoryDays))
              : null),
      now,
    );
    final requestedWorkspace = input.workspaceId?.trim();
    final workspaceId = (requestedWorkspace == null || requestedWorkspace.isEmpty)
        ? null
        : requestedWorkspace;

    try {
      return await _items.transaction(() async {
        final existing = await _findDuplicate(key: key, hash: hash);
        if (existing != null) {
          if (existing.contentHash != hash) {
            throw MemoryException(
              MemoryErrorCode.memoryConflict,
              'A memory with this key already exists with a different value',
              memoryId: existing.id,
              memoryKey: key,
            );
          }
          return MemoryWriteResult(
            item: existing,
            outcome: MemoryWriteOutcome.duplicate,
            quota: await _quotaState(settings),
          );
        }

        final id = _uuid.v4();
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

  /// Replaces the value of one memory with a new revision.
  ///
  /// The item keeps its id; its value, hash, revision and update time change
  /// together, and a `corrected` event keeps the prior and new values. The
  /// stored sensitivity can only stay or rise. Correcting to the stored value
  /// is a no-op with [MemoryWriteOutcome.unchanged].
  Future<MemoryWriteResult> correct({
    required String id,
    required String value,
    MemorySensitivity? sensitivity,
    MemoryEventActor actor = MemoryEventActor.user,
  }) async {
    final normalized = _policy.normalizeValue(value);
    final hash = _policy.hashOf(normalized);
    final now = _clock();
    final settings = await _loadRetentionSettings();

    try {
      return await _items.transaction(() async {
        final item = await _requireLiveItem(id);
        if (item.contentHash == hash) {
          return MemoryWriteResult(
            item: item,
            outcome: MemoryWriteOutcome.unchanged,
            quota: await _quotaState(settings),
          );
        }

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
        final expiresAt = item.expiresAt == null
            ? null
            : now.add(Duration(days: settings.derivedMemoryDays));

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

  /// The non-deleted memory that already holds [key] or [hash], if any.
  ///
  /// With a key, every non-deleted memory with that key is a candidate: a
  /// matching hash means duplicate and a different hash means conflict. When
  /// the caller returned the first key match, [contribute] compares the hash.
  Future<MemoryItem?> _findDuplicate({
    required String? key,
    required String hash,
  }) async {
    if (key != null) {
      final byKey = await _items.findActiveByMemoryKey(key);
      if (byKey.isEmpty) return null;
      for (final item in byKey) {
        if (item.contentHash == hash) return item;
      }
      return byKey.first;
    }
    final byHash = await _items.findActiveByContentHash(hash);
    return byHash.isEmpty ? null : byHash.first;
  }
}
