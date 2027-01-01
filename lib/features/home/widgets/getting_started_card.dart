import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../library/providers/library_providers.dart';
import '../../planner/providers/planner_providers.dart';
import '../../shell/controllers/assistant_overlay_controller.dart';
import '../../todos/providers/todos_providers.dart';
import '../providers/home_providers.dart';

/// Persists whether the user dismissed the Home Getting Started checklist.
class GettingStartedDismissedController extends Notifier<bool> {
  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final raw = await ref
          .read(settingsRepositoryProvider)
          .getString(PreferenceKeys.gettingStartedDismissed);
      if (raw == 'true') state = true;
    } catch (_) {
      // Keep default false on read error.
    }
  }

  Future<void> dismiss() async {
    state = true;
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.gettingStartedDismissed, 'true');
    } catch (_) {
      // Non-blocking UI preference.
    }
  }
}

final gettingStartedDismissedProvider =
    NotifierProvider<GettingStartedDismissedController, bool>(
      GettingStartedDismissedController.new,
    );

/// New-user Getting Started checklist matching the redesign prototype.
class GettingStartedCard extends ConsumerWidget {
  const GettingStartedCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dismissed = ref.watch(gettingStartedDismissedProvider);
    if (dismissed) return const SizedBox.shrink();

    final agenda = ref.watch(plannerAgendaProvider).value;
    final notes = ref.watch(activeNotesProvider).value;
    final todos = ref.watch(todosProvider).value;
    final finance = ref.watch(homeFinanceProvider).value;
    final chats = ref.watch(conversationListProvider).value;

    final hasEvent = agenda?.upcoming.isNotEmpty == true;
    final hasNoteOrTodo =
        (notes?.isNotEmpty == true) ||
        (todos?.open.isNotEmpty == true) ||
        (todos?.completed.isNotEmpty == true);
    final hasFinance = finance?.isNotEmpty == true;
    final hasChat = chats?.isNotEmpty == true;

    final steps = [
      const _Step(
        title: 'Workspace ready',
        meta: 'Offline & private',
        done: true,
        onTap: null,
      ),
      _Step(
        title: 'Block your first event',
        meta: 'Calendar',
        done: hasEvent,
        onTap: () => ref
            .read(appNavigationGatewayProvider)
            .openDestination(ApplicationDestinationId.calendar),
      ),
      _Step(
        title: 'Create a note or checklist',
        meta: 'Notes',
        done: hasNoteOrTodo,
        onTap: () => ref
            .read(appNavigationGatewayProvider)
            .openDestination(ApplicationDestinationId.notes),
      ),
      _Step(
        title: 'Log an expense or budget',
        meta: 'Finances',
        done: hasFinance,
        onTap: () => ref
            .read(appNavigationGatewayProvider)
            .openDestination(ApplicationDestinationId.finances),
      ),
      _Step(
        title: 'Ask the Assistant',
        meta: 'Private chat',
        done: hasChat,
        onTap: () {
          ref
              .read(chatControllerProvider.notifier)
              .startNewConversationForAssistant();
          ref.read(assistantOverlayControllerProvider.notifier).open();
        },
      ),
    ];

    final doneCount = steps.where((step) => step.done).length;
    if (doneCount == steps.length) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final progress = doneCount / steps.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: AppSurface(
        key: const ValueKey('home-getting-started'),
        tone: AppSurfaceTone.plain,
        elevated: true,
        radius: AppRadius.lg,
        padding: const EdgeInsetsDirectional.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Wraps, because large text does not fit beside the button.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Getting started',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xxs,
                        ),
                        child: Text(
                          '$doneCount/${steps.length}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                TextButton(
                  key: const ValueKey('home-getting-started-dismiss'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(AppSizes.minTapTarget),
                  ),
                  onPressed: () => ref
                      .read(gettingStartedDismissedProvider.notifier)
                      .dismiss(),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: colors.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0)
                Divider(
                  height: AppSizes.hairline,
                  thickness: AppSizes.hairline,
                  color: colors.outlineVariant.withValues(alpha: 0.35),
                ),
              _ChecklistRow(step: steps[i]),
            ],
          ],
        ),
      ),
    );
  }
}

class _Step {
  const _Step({
    required this.title,
    required this.meta,
    required this.done,
    required this.onTap,
  });

  final String title;
  final String meta;
  final bool done;
  final VoidCallback? onTap;
}

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({required this.step});

  final _Step step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: step.done ? null : step.onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: step.done
                    ? colors.primary
                    : colors.surfaceContainerHighest,
              ),
              child: step.done
                  ? Icon(
                      Symbols.check_rounded,
                      size: 15,
                      color: colors.onPrimary,
                    )
                  : null,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: step.done
                          ? colors.onSurfaceVariant
                          : colors.onSurface,
                      decoration: step.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    step.meta,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!step.done)
              Icon(
                Symbols.chevron_right_rounded,
                size: AppSizes.iconMd,
                color: colors.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}
