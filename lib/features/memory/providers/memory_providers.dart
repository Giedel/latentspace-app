import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';
import '../../../core/memory/memory_models.dart';
import '../../../core/memory/memory_service.dart';
import '../../../core/services/service_providers.dart';

/// Current text filter for the Shared Memory page.
class MemorySearchQuery extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;

  void clear() => state = '';
}

final memorySearchQueryProvider = NotifierProvider<MemorySearchQuery, String>(
  MemorySearchQuery.new,
);

/// Optional category filter for the Shared Memory page.
class MemoryKindFilter extends Notifier<MemoryKind?> {
  @override
  MemoryKind? build() => null;

  void setKind(MemoryKind? kind) => state = kind;
}

final memoryKindFilterProvider =
    NotifierProvider<MemoryKindFilter, MemoryKind?>(MemoryKindFilter.new);

/// Non-deleted memories matching the active kind and search filters.
///
/// Reads go through [MemoryService] and never touch the DAOs directly.
/// Queries up to [MemoryQuery.maxLimit] (200) items across workspaces and
/// applies text search client-side over that page.
final memoriesListProvider = FutureProvider.autoDispose<List<MemoryHit>>((
  ref,
) async {
  ref.reloadWhenChanged(
    (database) => [database.memoryItems, database.memoryTags],
  );
  final service = ref.watch(memoryServiceProvider);
  final kind = ref.watch(memoryKindFilterProvider);
  final query = ref.watch(memorySearchQueryProvider).trim().toLowerCase();

  final items = await service.query(
    MemoryQuery(kind: kind, limit: MemoryQuery.maxLimit),
  );
  if (query.isEmpty) return items;

  return items
      .where((hit) {
        final item = hit.item;
        if (item.value.toLowerCase().contains(query)) return true;
        if (item.memoryKey?.toLowerCase().contains(query) ?? false) return true;
        if (item.sourceLabel?.toLowerCase().contains(query) ?? false) {
          return true;
        }
        return hit.tags.any((tag) => tag.toLowerCase().contains(query));
      })
      .toList(growable: false);
});

/// Write side for user-initiated Memory UI actions.
class MemoryUiController {
  MemoryUiController(this._ref);

  final Ref _ref;

  MemoryService get _service => _ref.read(memoryServiceProvider);

  Future<MemoryWriteResult> updateMemory({
    required String id,
    required String value,
  }) async {
    final result = await _service.correct(
      id: id,
      value: value,
      actor: MemoryEventActor.user,
    );
    _refresh();
    return result;
  }

  Future<void> deleteMemory(String id) async {
    await _service.softDelete(id, actor: MemoryEventActor.user);
    _refresh();
  }

  void _refresh() => _ref.invalidate(memoriesListProvider);
}

final memoryUiControllerProvider = Provider<MemoryUiController>(
  MemoryUiController.new,
);
