import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/load_error.dart';
import '../providers/history_providers.dart';
import '../widgets/task_history_tile.dart';
import 'task_detail_page.dart';

/// Lists finished agent tasks and opens their persisted detail view.
class TaskHistoryPage extends ConsumerWidget {
  const TaskHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(terminalTasksProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Task History')),
      body: tasks.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () =>
            const SkeletonList(leading: true, label: 'Loading tasks'),
        error: (_, _) => LoadError(
          title: 'Task history is unavailable',
          message:
              'Something went wrong while loading your finished tasks. '
              'Nothing was changed.',
          onRetry: () => ref.invalidate(terminalTasksProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: const EmptyState(
                  icon: Symbols.history_rounded,
                  title: 'No finished tasks yet',
                  message: 'Completed agent work will appear here.',
                ),
              ),
            );
          }
          return ListView.builder(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.sm,
              AppSpacing.xl,
              AppSpacing.xxxl,
            ),
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return AppReveal(child: _HistoryIntro(count: items.length));
              }
              final task = items[index - 1];
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: TaskHistoryTile(
                  task: task,
                  onTap: () {
                    Navigator.of(context).push(
                      AppPageRoute<void>(
                        destination: ApplicationDestinationId.taskDetail,
                        taskId: task.id,
                        builder: (context) => TaskDetailPage(taskId: task.id),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _HistoryIntro extends StatelessWidget {
  const _HistoryIntro({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: AppSurface(
        tone: AppSurfaceTone.plain,
        border: true,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(
                Symbols.history_rounded,
                color: colors.primary,
                size: AppSizes.iconMd,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count finished ${count == 1 ? 'task' : 'tasks'}',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'A quiet record of work the assistant completed for you.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
