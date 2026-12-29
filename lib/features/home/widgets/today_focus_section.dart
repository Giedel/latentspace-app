import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/friendly_time.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../history/pages/task_detail_page.dart';
import '../providers/today_focus_provider.dart';

/// Compact reminder list shown near the top of Home.
///
/// Every row comes from [todayFocusProvider], so the section only ever shows
/// real stored items. Rows are deliberately flat and close together: this is a
/// reminder strip, not another dashboard card.
class TodayFocusSection extends ConsumerWidget {
  const TodayFocusSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = ref.watch(todayFocusProvider);

    return focus.when(
      loading: () => const AppSkeleton(
        label: "Loading today's focus",
        child: SkeletonTile(leading: true),
      ),
      error: (error, _) => const _FocusMessage(
        icon: Symbols.cloud_off_rounded,
        title: AppStrings.todaysFocusUnavailable,
      ),
      data: (items) {
        if (items.isEmpty) {
          return const _FocusMessage(
            key: ValueKey('today-focus-empty'),
            icon: Symbols.task_alt_rounded,
            title: AppStrings.todaysFocusEmptyTitle,
            message: AppStrings.todaysFocusEmptyMessage,
          );
        }
        final shown = items
            .take(AppSizes.recentTaskLimit)
            .toList(growable: false);
        return Column(
          children: [
            for (var index = 0; index < shown.length; index++) ...[
              if (index > 0) const Divider(height: AppSpacing.xl),
              _FocusRow(item: shown[index]),
            ],
          ],
        );
      },
    );
  }
}

class _FocusRow extends StatelessWidget {
  const _FocusRow({required this.item});

  final FocusItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('today-focus-${item.taskId}'),
        onTap: () {
          Navigator.of(context).push(
            AppPageRoute<void>(
              destination: ApplicationDestinationId.taskDetail,
              taskId: item.taskId,
              builder: (_) => TaskDetailPage(taskId: item.taskId),
            ),
          );
        },
        borderRadius: BorderRadius.circular(AppRadius.md),
        hoverColor: colors.primary.withValues(alpha: 0.04),
        focusColor: colors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              AppIconBadge(
                icon: Symbols.error_outline_rounded,
                size: 36,
                iconSize: AppSizes.iconSm,
                color: colors.error,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      '${item.kind.label} · ${friendlyTimestamp(item.timestamp)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Symbols.chevron_right_rounded,
                size: AppSizes.iconSm,
                color: colors.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FocusMessage extends StatelessWidget {
  const _FocusMessage({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          AppIconBadge(
            icon: icon,
            size: 36,
            iconSize: AppSizes.iconSm,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                if (message != null) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    message!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
