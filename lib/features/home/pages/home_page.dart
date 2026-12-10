import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../agent/pages/agent_task_page.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../chat/pages/chat_page.dart';
import '../../history/pages/task_detail_page.dart';
import '../../history/pages/task_history_page.dart';
import '../../history/providers/history_providers.dart';
import '../../history/widgets/task_history_tile.dart';
import '../../testing/pages/ai_runtime_test_page.dart';

/// Home dashboard for the application shell.
///
/// Renders only data that already exists: the recent finished tasks from the
/// agent task repository. It intentionally omits future domain features.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final recentTasks = ref.watch(terminalTasksProvider);
    final recentConversations = ref.watch(conversationListProvider);

    void openChat([String? conversationId]) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatPage(conversationId: conversationId),
        ),
      );
    }

    void openAssistant() {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const AgentTaskPage()));
    }

    void openHistory() {
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const TaskHistoryPage()));
    }

    void openAiRuntimeTest() {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AiRuntimeTestPage()),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        _WelcomeHeader(greeting: _greetingForHour(DateTime.now().hour)),
        const SizedBox(height: AppSpacing.lg),
        FilledButton.icon(
          onPressed: () => openChat(),
          icon: const Icon(Icons.chat_bubble_outline),
          label: const Text(AppStrings.newChat),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: openAssistant,
          icon: const Icon(Icons.play_circle_outline),
          label: const Text(AppStrings.startAgentTask),
        ),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(title: AppStrings.recentChatsTitle),
        const SizedBox(height: AppSpacing.sm),
        recentConversations.when(
          data: (conversations) {
            final shown = conversations.take(3).toList();
            if (shown.isEmpty) {
              return const Card(
                child: EmptyState(
                  icon: Icons.forum_outlined,
                  title: AppStrings.recentChatsEmptyTitle,
                  message: AppStrings.recentChatsEmptyMessage,
                ),
              );
            }
            return Column(
              children: [
                for (final conversation in shown)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: Text(
                        conversation.title?.trim().isNotEmpty == true
                            ? conversation.title!.trim()
                            : AppStrings.newChat,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(formatDateTime(conversation.updatedAt)),
                      onTap: () => openChat(conversation.id),
                    ),
                  ),
              ],
            );
          },
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const Card(
            child: EmptyState(
              icon: Icons.cloud_off,
              title: AppStrings.recentTasksUnavailable,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        _AiRuntimeCard(onOpen: openAiRuntimeTest),
        const SizedBox(height: AppSpacing.xl),
        SectionHeader(
          title: AppStrings.recentTasksTitle,
          actionLabel: AppStrings.viewAllHistory,
          onAction: openHistory,
        ),
        const SizedBox(height: AppSpacing.sm),
        recentTasks.when(
          data: (tasks) {
            final shown = tasks.take(AppSizes.recentTaskLimit).toList();
            if (shown.isEmpty) {
              return const Card(
                child: EmptyState(
                  icon: Icons.check_circle_outline,
                  title: AppStrings.recentTasksEmptyTitle,
                  message: AppStrings.recentTasksEmptyMessage,
                ),
              );
            }
            return Column(
              children: [
                for (final task in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: TaskHistoryTile(
                      task: task,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => TaskDetailPage(taskId: task.id),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const Card(
            child: EmptyState(
              icon: Icons.cloud_off,
              title: AppStrings.recentTasksUnavailable,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Text(
          AppConstants.appTagline,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  static String _greetingForHour(int hour) {
    if (hour < 12) return AppStrings.greetingMorning;
    if (hour < 17) return AppStrings.greetingAfternoon;
    return AppStrings.greetingEvening;
  }
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.greeting});

  final String greeting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.hub_outlined, color: theme.colorScheme.primary),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(greeting, style: theme.textTheme.titleLarge),
              const SizedBox(height: AppSpacing.xs),
              Text(
                AppStrings.dashboardWelcome,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AiRuntimeCard extends StatelessWidget {
  const _AiRuntimeCard({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.memory, color: theme.colorScheme.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    AppStrings.aiRuntimeTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              AppStrings.aiRuntimeDescription,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onOpen,
                icon: const Icon(Icons.science_outlined),
                label: const Text(AppStrings.openAiRuntimeTest),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
