part of 'memory_service.dart';

/// Bounded reads over stored memories.
///
/// Reads never change a memory: `last_accessed_at` belongs to retrieval,
/// which is a later work stream.
///
/// Read contract: these reads do not enforce authorization or sensitivity
/// permissions. Retrieval, agent tools and UI (later work streams, including
/// W4) must apply sensitivity/permission gating before returning results to a
/// user or model.
mixin _QueryOperations on _MemoryCore {
  /// One memory with its tags and links, or null when it is missing (or
  /// soft-deleted and [includeDeleted] is false).
  Future<MemoryHit?> getById(String id, {bool includeDeleted = false}) async {
    try {
      final item = await _items.findById(id);
      if (item == null) return null;
      if (!includeDeleted && item.deletedAt != null) return null;
      return await _hitFor(item);
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// A bounded page of memories matching [request], newest first.
  Future<List<MemoryHit>> query(MemoryQuery request) async {
    _policy.validatePage(request.limit, request.offset);
    final workspaceId = _policy.validateWorkspaceId(request.workspaceId);
    if (request.globalOnly && workspaceId != null) {
      throw const MemoryException(
        MemoryErrorCode.invalidWorkspace,
        'globalOnly cannot be combined with workspaceId',
      );
    }
    final sourceId = _policy.validateSourceIdFilter(request.sourceId);
    try {
      final items = await _items.getItems(
        state: request.state?.wire,
        sensitivity: request.sensitivity?.wire,
        kind: request.kind?.wire,
        sourceType: request.sourceType?.wire,
        sourceId: sourceId,
        workspaceId: workspaceId,
        globalOnly: request.globalOnly,
        includeDeleted: request.includeDeleted,
        limit: request.limit,
        offset: request.offset,
      );
      return [for (final item in items) await _hitFor(item)];
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Tags of one memory, sorted alphabetically.
  Future<List<String>> getTags(String memoryId) async {
    try {
      return await _tags.getTagsForMemory(memoryId);
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Links of one memory.
  Future<List<MemoryLink>> getLinks(String memoryId) async {
    try {
      return await _links.getLinksForMemory(memoryId);
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// Audit events of one memory, newest first.
  Future<List<MemoryEvent>> getHistory(
    String memoryId, {
    int limit = MemoryQuery.defaultLimit,
    int offset = 0,
  }) async {
    _policy.validatePage(limit, offset);
    try {
      return await _events.getEventsForMemory(
        memoryId,
        limit: limit,
        offset: offset,
      );
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  /// The current active-item count against the soft cap.
  Future<MemoryQuotaState> quotaStatus() async {
    try {
      return await _quotaState(await _loadRetentionSettings());
    } on MemoryException {
      rethrow;
    } on SqliteException {
      _storageFailure();
    }
  }

  Future<MemoryHit> _hitFor(MemoryItem item) async => MemoryHit(
    item: item,
    tags: await _tags.getTagsForMemory(item.id),
    links: await _links.getLinksForMemory(item.id),
  );
}
