import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/memory/memory_models.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../providers/memory_providers.dart';
import '../widgets/memory_edit_sheet.dart';
import '../widgets/memory_tile.dart';

/// Shared Memory management screen.
///
/// Lets the user view, search, filter by category, edit, and soft-delete saved
/// memories while clearly surfacing sensitivity, source, and timestamps.
class MemoryPage extends ConsumerStatefulWidget {
  const MemoryPage({super.key});

  @override
  ConsumerState<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends ConsumerState<MemoryPage> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(memorySearchQueryProvider.notifier).clear();
  }

  Future<void> _openEditor(MemoryHit hit) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MemoryEditSheet(hit: hit),
    );
  }

  @override
  Widget build(BuildContext context) {
    final memories = ref.watch(memoriesListProvider);
    final query = ref.watch(memorySearchQueryProvider);
    final selectedKind = ref.watch(memoryKindFilterProvider);
    final isFiltered = query.trim().isNotEmpty || selectedKind != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Shared Memory')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.md,
              AppSpacing.xl,
              AppSpacing.sm,
            ),
            child: TextField(
              key: const ValueKey('memory-search'),
              controller: _searchController,
              onChanged: ref.read(memorySearchQueryProvider.notifier).setQuery,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search memories',
                prefixIcon: Icon(Symbols.search_rounded, size: AppSizes.iconSm),
                suffixIcon: query.trim().isNotEmpty
                    ? IconButton(
                        key: const ValueKey('memory-search-clear'),
                        tooltip: 'Clear search',
                        onPressed: _clearSearch,
                        icon: Icon(
                          Symbols.close_rounded,
                          size: AppSizes.iconSm,
                        ),
                      )
                    : null,
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: FilterChip(
                    label: const Text('All'),
                    selected: selectedKind == null,
                    onSelected: (_) => ref
                        .read(memoryKindFilterProvider.notifier)
                        .setKind(null),
                  ),
                ),
                for (final kind in MemoryKind.values)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.xs),
                    child: FilterChip(
                      label: Text(memoryKindLabel(kind.wire)),
                      selected: selectedKind == kind,
                      onSelected: (selected) => ref
                          .read(memoryKindFilterProvider.notifier)
                          .setKind(selected ? kind : null),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: memories.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: true,
              loading: () =>
                  const SkeletonList(lines: 3, label: 'Loading memories'),
              error: (_, _) => Center(
                child: SingleChildScrollView(
                  child: EmptyState(
                    icon: Symbols.error_rounded,
                    title: 'Memories are unavailable',
                    message:
                        'Something went wrong while loading saved memories. '
                        'Your data was not changed.',
                    action: TextButton(
                      onPressed: () => ref.invalidate(memoriesListProvider),
                      child: const Text('Try again'),
                    ),
                  ),
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return Center(
                    child: SingleChildScrollView(
                      child: EmptyState(
                        icon: isFiltered
                            ? Symbols.search_off_rounded
                            : Symbols.psychology_rounded,
                        title: isFiltered
                            ? 'No matching memories'
                            : 'No memories yet',
                        message: isFiltered
                            ? 'Try another search term or clear your filters.'
                            : 'Facts and preferences saved by you or the '
                                  'assistant appear here.',
                        action: isFiltered
                            ? TextButton(
                                onPressed: () {
                                  _clearSearch();
                                  ref
                                      .read(memoryKindFilterProvider.notifier)
                                      .setKind(null);
                                },
                                child: const Text('Clear filters'),
                              )
                            : null,
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl,
                    AppSpacing.xs,
                    AppSpacing.xl,
                    AppSpacing.xxxl,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final hit = items[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: MemoryTile(
                        hit: hit,
                        onTap: () => _openEditor(hit),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
