import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_surface.dart';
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

    final now = DateTime.now();
    // Cards grow with the user's text size so two-line titles never clip.
    final cardScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.4);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxl,
      ),
      children: [
        AppReveal(
          child: _WelcomeHeader(
            greeting: _greetingForHour(now.hour),
            dateLabel: _formatDate(now),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppReveal(
          offset: 18,
          child: _AssistantEntry(onTap: () => openAssistant()),
        ),
        const SizedBox(height: AppSpacing.xxl),
        AppReveal(
          offset: 10,
          child: const SectionHeader(title: AppStrings.recentChatsTitle),
        ),
        recentConversations.when(
          data: (conversations) {
            final shown = conversations.take(4).toList();
            if (shown.isEmpty) {
              return _QuietEmptyRow(
                icon: Symbols.forum_rounded,
                title: AppStrings.recentChatsEmptyTitle,
                message: AppStrings.recentChatsEmptyMessage,
                onTap: () => openAssistant(),
              );
            }
            return SizedBox(
              height: 116 * cardScale,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.only(
                  left: AppSpacing.xs,
                  right: AppSpacing.xs,
                  bottom: AppSpacing.xs,
                ),
                itemCount: shown.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.sm),
                itemBuilder: (context, index) {
                  final conversation = shown[index];
                  return _ConversationCard(
                    conversation: conversation,
                    onTap: () => openAssistant(conversation.id),
                  );
                },
              ),
            );
          },
          loading: () => const _LoadingBlock(),
          error: (_, _) => AppSurface(
            child: EmptyState(
              icon: Symbols.cloud_off_rounded,
              title: AppStrings.recentTasksUnavailable,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        AppReveal(
          offset: 10,
          child: AppSurface(
            tone: AppSurfaceTone.plain,
            padding: const EdgeInsets.all(AppSpacing.lg),
            border: true,
            onTap: openAiRuntimeTest,
            semanticLabel: AppStrings.aiRuntimeTitle,
            child: Row(
              children: [
                const AppIconBadge(icon: Symbols.memory_rounded),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.aiRuntimeTitle,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        AppStrings.aiRuntimeDescription,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Symbols.arrow_forward_rounded,
                  size: AppSizes.iconSm,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        AppReveal(
          offset: 10,
          child: SectionHeader(
            title: AppStrings.recentTasksTitle,
            actionLabel: AppStrings.viewAllHistory,
            onAction: openHistory,
          ),
        ),
        recentTasks.when(
          data: (tasks) {
            final shown = tasks.take(AppSizes.recentTaskLimit).toList();
            if (shown.isEmpty) {
              return AppSurface(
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
          error: (_, _) => AppSurface(
            child: EmptyState(
              icon: Symbols.cloud_off_rounded,
              title: AppStrings.recentTasksUnavailable,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.4),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              AppConstants.appTagline,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.65,
                ),
                letterSpacing: 0.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _greetingForHour(int hour) {
    if (hour < 12) return AppStrings.greetingMorning;
    if (hour < 17) return AppStrings.greetingAfternoon;
    return AppStrings.greetingEvening;
  }

  static String _formatDate(DateTime date) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final weekday = weekdays[date.weekday - 1];
    final month = months[date.month - 1];
    return '$weekday · $month ${date.day}';
  }
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.greeting, required this.dateLabel});

  final String greeting;
  final String dateLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dateLabel.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.primary,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('$greeting.', style: theme.textTheme.displaySmall),
        const SizedBox(height: AppSpacing.sm),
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

/// Single assistant entry point: an editorial command surface rather than a
/// conventional button.
class _AssistantEntry extends StatelessWidget {
  const _AssistantEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AppSurface(
      tone: AppSurfaceTone.accent,
      radius: AppRadius.xxl,
      padding: const EdgeInsets.all(AppSpacing.xl),
      onTap: onTap,
      semanticLabel: 'Open the assistant',
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [colors.primary, colors.tertiary],
      ),
      elevated: true,
      child: Stack(
        children: [
          Positioned(
            right: -30,
            top: -46,
            child: Container(
              width: 128,
              height: 128,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
          ),
          Positioned(
            right: 38,
            bottom: -58,
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Symbols.auto_awesome_rounded,
                    size: AppSizes.iconSm,
                    color: colors.onPrimary.withValues(alpha: 0.85),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'ASSISTANT',
                    style: textTheme.labelSmall?.copyWith(
                      color: colors.onPrimary.withValues(alpha: 0.8),
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                AppStrings.assistantEntryHint,
                style: textTheme.titleLarge?.copyWith(
                  color: colors.onPrimary,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.onPrimary.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Symbols.arrow_outward_rounded,
                      size: AppSizes.iconSm,
                      color: colors.onPrimary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Tap to start',
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.onPrimary.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConversationCard extends StatelessWidget {
  const _ConversationCard({required this.conversation, required this.onTap});

  final Conversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = conversation.title?.trim().isNotEmpty == true
        ? conversation.title!.trim()
        : AppStrings.newChat;

    return SizedBox(
      width: 238,
      child: AppSurface(
        tone: AppSurfaceTone.plain,
        radius: AppRadius.lg,
        padding: const EdgeInsets.all(AppSpacing.lg),
        border: true,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Symbols.chat_bubble_outline_rounded,
                  size: AppSizes.iconSm,
                  color: colors.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    _relativeDate(conversation.updatedAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      letterSpacing: 0.3,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Icon(
                  Symbols.north_east_rounded,
                  size: 13,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ],
        ),
      ),
    );
  }

  static String _relativeDate(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    if (sameDay) return 'Today · ${formatDateTime(local).substring(11, 16)}';
    return formatDateTime(local).substring(0, 10);
  }
}

class _QuietEmptyRow extends StatelessWidget {
  const _QuietEmptyRow({
    required this.icon,
    required this.title,
    required this.message,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurface(
      tone: AppSurfaceTone.plain,
      padding: const EdgeInsets.all(AppSpacing.lg),
      border: true,
      onTap: onTap,
      child: Row(
        children: [
          AppIconBadge(
            icon: icon,
            background: theme.colorScheme.primary.withValues(alpha: 0.08),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Symbols.arrow_forward_rounded,
            size: AppSizes.iconSm,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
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
