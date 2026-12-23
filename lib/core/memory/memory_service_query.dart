part of 'memory_service.dart';

/// Bounded reads over stored memories.
///
/// Reads never change a memory: `last_accessed_at` belongs to retrieval,
/// which is a later work stream.
mixin _QueryOperations on _MemoryCore {
  /// One memory with its tags and links, or null when it is missing (or
  /// soft-deleted and [includeDeleted] is false).
  Future<MemoryHit?> getById(String id, {bool includeDeleted = false}) async {
    final item = await _items.findById(id);
    if (item == null) return null;
    if (!includeDeleted && item.deletedAt != null) return null;
    return _hitFor(item);
  }

  /// A bounded page of memories matching [request], newest first.
  Future<List<MemoryHit>> query(MemoryQuery request) async {
    _policy.validatePage(request.limit, request.offset);
    final items = await _items.getItems(
      state: request.state?.wire,
      sensitivity: request.sensitivity?.wire,
      kind: request.kind?.wire,
      sourceType: request.sourceType?.wire,
      sourceId: request.sourceId,
      workspaceId: request.workspaceId,
      includeDeleted: request.includeDeleted,
      limit: request.limit,
      offset: request.offset,
    );
    return [for (final item in items) await _hitFor(item)];
  }

  /// Tags of one memory, sorted alphabetically.
  Future<List<String>> getTags(String memoryId) =>
      _tags.getTagsForMemory(memoryId);

  /// Links of one memory.
  Future<List<MemoryLink>> getLinks(String memoryId) =>
      _links.getLinksForMemory(memoryId);

  /// Audit events of one memory, newest first.
  Future<List<MemoryEvent>> getHistory(
    String memoryId, {
    int limit = MemoryQuery.defaultLimit,
    int offset = 0,
  }) async {
    _policy.validatePage(limit, offset);
    return _events.getEventsForMemory(memoryId, limit: limit, offset: offset);
  }

  /// The current active-item count against the soft cap.
  Future<MemoryQuotaState> quotaStatus() async =>
      _quotaState(await _loadRetentionSettings());

  Future<MemoryHit> _hitFor(MemoryItem item) async => MemoryHit(
    item: item,
    tags: await _tags.getTagsForMemory(item.id),
    links: await _links.getLinksForMemory(item.id),
  );
}
