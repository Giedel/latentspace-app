import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/notifications/reminder_notification_service.dart'
    show ReminderAlert;
import '../../../core/theme/app_tokens.dart';
import '../../../core/trash/trash_models.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/load_error.dart';
import '../providers/trash_providers.dart';
import '../utils/trash_display.dart';
import '../widgets/trash_tile.dart';

/// Deleted items, which can be restored for 30 days or erased at once.
class TrashPage extends ConsumerStatefulWidget {
  const TrashPage({super.key});

  @override
  ConsumerState<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends ConsumerState<TrashPage> {
  /// Items with a running action, so a second tap does nothing.
  final _busy = <(TrashKind, String)>{};

  @override
  Widget build(BuildContext context) {
    final contents = ref.watch(trashContentsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.trashTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSizes.maxContentWidth),
          child: contents.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () =>
                const SkeletonList(leading: true, label: 'Loading trash'),
            error: (_, _) => _loadError(),
            data: (contents) =>
                contents.items.isEmpty && contents.unavailable.isNotEmpty
                ? _loadError()
                : _buildList(contents),
          ),
        ),
      ),
    );
  }

  Widget _loadError() => LoadError(
    title: 'The trash is unavailable',
    message:
        'Something went wrong while looking for deleted items. Nothing was '
        'changed.',
    onRetry: () => ref.invalidate(trashContentsProvider),
  );

  Widget _buildList(TrashContents contents) {
    if (contents.items.isEmpty) {
      return const Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Symbols.delete_rounded,
            title: 'The trash is empty',
            message:
                'Items you delete stay here for 30 days, so you can restore '
                'them.',
          ),
        ),
      );
    }
    final kinds = [
      for (final kind in TrashKind.values)
        if (contents.items.any((item) => item.kind == kind)) kind,
    ];
    // The last item of a kind may just have left; then show everything.
    final selected = ref.watch(trashFilterProvider);
    final filter = kinds.contains(selected) ? selected : null;
    final shown = [
      for (final item in contents.items)
        if (filter == null || item.kind == filter) item,
    ];
    final theme = Theme.of(context);
    final now = DateTime.now();

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxxl,
      ),
      itemCount: shown.length + 1,
      itemBuilder: (context, index) {
        if (index > 0) {
          final item = shown[index - 1];
          final isBusy = _busy.contains((item.kind, item.id));
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: TrashTile(
              key: ValueKey('trash-${item.kind.name}-${item.id}'),
              item: item,
              now: now,
              onRestore: isBusy ? null : () => _restore(item),
              onErase: isBusy ? null : () => _erase(item),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                contents.unavailable.isEmpty
                    ? 'Items are erased 30 days after you delete them.'
                    : 'Items are erased 30 days after you delete them. Some '
                          'could not be loaded and are not shown.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (kinds.length > 1) ...[
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final kind in [null, ...kinds])
                      ChoiceChip(
                        key: ValueKey('trash-filter-${kind?.name ?? 'all'}'),
                        label: Text(
                          kind == null ? 'All' : trashFilterLabel(kind),
                        ),
                        selected: filter == kind,
                        onSelected: (_) =>
                            ref.read(trashFilterProvider.notifier).select(kind),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _restore(TrashItem item) => _run(item, () async {
    try {
      final alert = await ref.read(trashControllerProvider).restore(item);
      unawaited(AppHaptics.success());
      return switch (alert) {
        ReminderAlert.blocked || ReminderAlert.unavailable =>
          'Restored, but it will not alert you: notifications are off.',
        ReminderAlert.notNeeded => 'Restored. Its time has already passed.',
        _ => '${trashKindLabel(item.kind)} restored',
      };
    } on TrashException catch (error) {
      return trashRestoreError(item, error.problem);
    }
  });

  Future<void> _erase(TrashItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete forever?'),
        content: Text(
          '"${item.title}" will be erased and cannot be restored. '
          '${switch (item.kind) {
            TrashKind.event || TrashKind.todo => 'Its deleted reminders go with it. ',
            TrashKind.category => 'Its deleted budgets go with it. ',
            _ => '',
          }}'
          'Copies can remain in backups and in the assistant\'s history.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('trash-erase-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('trash-erase-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete forever'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(item, () async {
      try {
        await ref.read(trashControllerProvider).erase(item);
        unawaited(AppHaptics.deleted());
        return '${trashKindLabel(item.kind)} erased';
      } on TrashException catch (error) {
        return error.problem == TrashProblem.notInTrash
            ? 'That item is no longer in the trash.'
            : 'The item could not be erased. It is still in the trash.';
      }
    });
  }

  /// Runs one action on [item] and shows the message it returns.
  Future<void> _run(TrashItem item, Future<String> Function() action) async {
    final key = (item.kind, item.id);
    if (!_busy.add(key)) return;
    setState(() {});
    final message = await action();
    if (!mounted) return;
    setState(() => _busy.remove(key));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
