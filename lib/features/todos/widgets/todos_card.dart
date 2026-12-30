import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../pages/todos_page.dart';
import '../providers/todos_providers.dart';

/// Opens the to-dos from Notes, and says how many are open.
class TodosCard extends ConsumerWidget {
  const TodosCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final data = ref.watch(todosProvider).value;
    final overdue = data?.overdueCount ?? 0;
    // While loading or after an error the card still opens the page, which
    // explains what is wrong.
    final summary = switch (data) {
      null => 'Open your lists',
      TodosData(open: []) => 'Nothing open',
      _ =>
        '${data.open.length} open${overdue > 0 ? ' · $overdue overdue' : ''}',
    };
    return AppSurface(
      key: const ValueKey('library-open-todos'),
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: () => openTodosPage(context),
      semanticLabel: 'To-dos, $summary',
      child: Row(
        children: [
          AppIconBadge(
            icon: Symbols.checklist_rounded,
            size: 40,
            color: colors.primary,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('To-dos', style: theme.textTheme.titleSmall),
                Text(
                  summary,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: overdue > 0 ? colors.error : colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(Symbols.chevron_right_rounded, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }
}
