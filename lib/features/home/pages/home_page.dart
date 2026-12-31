import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/friendly_time.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../planner/providers/planner_providers.dart';
import '../../shell/controllers/assistant_overlay_controller.dart';
import '../../todos/providers/todos_providers.dart';
import '../providers/home_clock_provider.dart';
import '../providers/home_providers.dart';
import '../widgets/attention_section.dart';
import '../widgets/home_day_cards.dart';
import '../widgets/home_finance_card.dart';
import '../widgets/home_notes_section.dart';

/// Home dashboard for the application shell.
///
/// Renders only data that already exists: what needs attention, the rest of the
/// day, open to-dos, the month's spending, notes, and recent chats.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// What is due, overdue or over changes with the clock, also while the app
  /// is in the background.
  void _refresh() {
    ref
      ..invalidate(homeTodayProvider)
      ..invalidate(homeFinanceProvider)
      ..invalidate(homeAttentionBillsProvider)
      ..invalidate(todosProvider)
      ..invalidate(plannerAgendaProvider);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final recentConversations = ref.watch(conversationListProvider);

    void openAssistant([String? conversationId]) {
      final chat = ref.read(chatControllerProvider.notifier);
      if (conversationId == null) {
        chat.startNewConversationForAssistant();
      } else {
        chat.openConversation(conversationId);
      }
      ref.read(assistantOverlayControllerProvider.notifier).open();
    }

    final now = ref.watch(homeClockProvider)();
    // Cards grow with the user's text size so two-line titles never clip.
    final cardScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.4);

    return ListView(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        AppReveal(
          child: _WelcomeHeader(
            greeting: _greetingForHour(now.hour),
            dateLabel: _formatDate(now),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const AppReveal(offset: 10, child: AttentionSection()),
        const SizedBox(height: AppSpacing.lg),
        const AppReveal(offset: 18, child: _DayCards()),
        const SizedBox(height: AppSpacing.xxl),
        const AppReveal(offset: 18, child: HomeNotesSection()),
        const SizedBox(height: AppSpacing.xxl),
        AppReveal(
          offset: 10,
          child: SectionHeader(
            title: AppStrings.recentChatsTitle,
            actionLabel: AppStrings.newChat,
            onAction: openAssistant,
          ),
        ),
        recentConversations.when(
          data: (conversations) {
            final shown = conversations.take(4).toList();
            if (shown.isEmpty) {
              return _QuietEmptyCard(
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
                padding: const EdgeInsetsDirectional.only(
                  start: AppSpacing.xs,
                  end: AppSpacing.xs,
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
          loading: () => const AppSkeleton(
            label: 'Loading recent chats',
            child: SkeletonTile(),
          ),
          error: (_, _) => const AppSurface(
            child: EmptyState(
              icon: Symbols.cloud_off_rounded,
              title: 'Chats are unavailable right now.',
            ),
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

/// Today beside the to-dos when there is room, and the finances below.
class _DayCards extends StatelessWidget {
  const _DayCards();

  @override
  Widget build(BuildContext context) {
    final isRoomy =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.medium &&
        !isLargeText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        if (isRoomy)
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.sm,
            children: [
              Expanded(child: HomeTodayCard()),
              Expanded(child: HomeTodosCard()),
            ],
          )
        else ...const [HomeTodayCard(), HomeTodosCard()],
        const HomeFinanceCard(),
      ],
    );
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
      ],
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
                    friendlyTimestamp(conversation.updatedAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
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
}

class _QuietEmptyCard extends StatelessWidget {
  const _QuietEmptyCard({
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
    final colors = theme.colorScheme;
    return AppSurface(
      tone: AppSurfaceTone.plain,
      radius: AppRadius.lg,
      border: true,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 132),
        child: Center(
          child: Padding(
            padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    icon,
                    size: AppSizes.iconLg,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
