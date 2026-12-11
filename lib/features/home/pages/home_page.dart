import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../history/pages/task_detail_page.dart';
import '../../history/pages/task_history_page.dart';
import '../../history/providers/history_providers.dart';
import '../../history/widgets/task_history_tile.dart';
import '../../shell/controllers/assistant_overlay_controller.dart';
import '../../testing/pages/ai_runtime_test_page.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Home dashboard for the application shell.
///
/// Renders only data that already exists: recent conversations and the recent
/// finished tasks from the agent task repository.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final recentTasks = ref.watch(terminalTasksProvider);
    final recentConversations = ref.watch(conversationListProvider);

    void openAssistant([String? conversationId]) {
      final chat = ref.read(chatControllerProvider.notifier);
      if (conversationId == null) {
        chat.startNewConversation();
      } else {
        chat.openConversation(conversationId);
      }
      ref.read(assistantOverlayControllerProvider.notifier).open();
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
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xxl,
      ),
      children: [
        _WelcomeHeader(greeting: _greetingForHour(DateTime.now().hour)),
        const SizedBox(height: AppSpacing.xl),
        _AssistantEntry(onTap: () => openAssistant()),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(title: AppStrings.recentChatsTitle),
        const SizedBox(height: AppSpacing.sm),
        recentConversations.when(
          data: (conversations) {
            final shown = conversations.take(3).toList();
            if (shown.isEmpty) {
              return Card(
                child: EmptyState(
                  icon: Symbols.forum_rounded,
                  title: AppStrings.recentChatsEmptyTitle,
                  message: AppStrings.recentChatsEmptyMessage,
                ),
              );
            }
            return Card(
              child: Column(
                children: [
                  for (var i = 0; i < shown.length; i++) ...[
                    if (i > 0) const Divider(indent: AppSpacing.md),
                    _ConversationRow(
                      title: shown[i].title?.trim().isNotEmpty == true
                          ? shown[i].title!.trim()
                          : AppStrings.newChat,
                      subtitle: formatDateTime(shown[i].updatedAt),
                      onTap: () => openAssistant(shown[i].id),
                    ),
                  ],
                ],
              ),
            );
          },
          loading: () => const _LoadingBlock(),
          error: (_, _) => const Card(
            child: EmptyState(
              icon: Symbols.cloud_off_rounded,
              title: AppStrings.recentTasksUnavailable,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Card(
          child: ListTile(
            leading: Icon(
              Symbols.memory_rounded,
              color: theme.colorScheme.primary,
            ),
            title: const Text(AppStrings.aiRuntimeTitle),
            subtitle: const Text(AppStrings.aiRuntimeDescription),
            trailing: const Icon(Symbols.chevron_right_rounded),
            onTap: openAiRuntimeTest,
          ),
        ),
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
                  icon: Symbols.check_circle_outline_rounded,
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
          loading: () => const _LoadingBlock(),
          error: (_, _) => const Card(
            child: EmptyState(
              icon: Symbols.cloud_off_rounded,
              title: AppStrings.recentTasksUnavailable,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Text(
          AppConstants.appTagline,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(greeting, style: theme.textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          AppStrings.dashboardWelcome,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Single assistant entry point: looks like a command bar rather than a button.
class _AssistantEntry extends StatelessWidget {
  const _AssistantEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Symbols.auto_awesome_rounded,
                size: AppSizes.iconMd,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  AppStrings.assistantEntryHint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Icon(
                Symbols.arrow_outward_rounded,
                size: AppSizes.iconSm,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(
        Symbols.chat_bubble_outline_rounded,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(AppSpacing.xl),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}
