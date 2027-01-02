import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../finances/providers/finance_providers.dart';
import '../../finances/widgets/finance_transaction_sheet.dart';
import '../../library/pages/note_editor_page.dart';
import '../../planner/models/planner_item.dart';
import '../../planner/providers/planner_providers.dart';
import '../../planner/widgets/planner_item_sheet.dart';
import '../../settings/controllers/manual_input_controller.dart';
import '../providers/home_providers.dart';

/// Adds something without leaving Home.
class QuickAddRow extends ConsumerWidget {
  const QuickAddRow({super.key});

  static Future<void> _showSheet(BuildContext context, Widget sheet) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => sheet,
      );

  void _addEvent(BuildContext context, WidgetRef ref) {
    final now = ref.read(plannerClockProvider)();
    final start = DateTime(now.year, now.month, now.day, now.hour + 1);
    _showSheet(
      context,
      PlannerItemSheet(
        draft: PlannerDraft(
          kind: UpcomingKind.event,
          title: '',
          at: start,
          endAt: start.add(const Duration(hours: 1)),
        ),
      ),
    );
  }

  Future<void> _addExpense(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final form = await loadExpenseForm(ref);
      if (!context.mounted) return;
      await _showSheet(
        context,
        FinanceTransactionSheet(
          categories: form.categories,
          defaultCurrency: form.currency,
          now: ref.read(financeClockProvider)(),
        ),
      );
    } catch (_) {
      if (!messenger.mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The form could not be opened. Nothing was changed.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showManual =
        ref.watch(manualInputButtonsControllerProvider).value ?? false;
    if (!showManual) return const SizedBox.shrink();

    final palette = AppCategoryColors.of(context);
    final actions = <_QuickAdd>[
      (
        name: 'event',
        label: 'Event',
        icon: Symbols.calendar_add_on_rounded,
        color: palette.lavender,
        onPressed: () => _addEvent(context, ref),
      ),
      (
        name: 'todo',
        label: 'To-do',
        icon: Symbols.add_task_rounded,
        color: palette.teal,
        onPressed: () => _showSheet(context, const PlannerItemSheet()),
      ),
      (
        name: 'note',
        label: 'Note',
        icon: Symbols.edit_note_rounded,
        color: palette.blue,
        onPressed: () => Navigator.of(context).push(
          AppPageRoute<void>(
            destination: ApplicationDestinationId.notes,
            builder: (_) => const NoteEditorPage(),
          ),
        ),
      ),
      (
        name: 'expense',
        label: 'Expense',
        icon: Symbols.receipt_long_rounded,
        color: palette.amber,
        onPressed: () => _addExpense(context, ref),
      ),
    ];
    final isNarrow = MediaQuery.sizeOf(context).width < AppBreakpoints.medium;
    if (isNarrow && !isLargeText(context)) {
      return Row(
        spacing: AppSpacing.sm,
        children: [
          for (final action in actions)
            Expanded(child: _QuickAddTile(action: action)),
        ],
      );
    }
    return Wrap(
      spacing: AppSpacing.sm,
      children: [
        for (final action in actions)
          ActionChip(
            key: ValueKey('home-add-${action.name}'),
            tooltip: 'Add: ${action.label}',
            avatar: Icon(action.icon, color: action.color),
            label: Text(action.label),
            onPressed: action.onPressed,
          ),
      ],
    );
  }
}

typedef _QuickAdd = ({
  String name,
  String label,
  IconData icon,
  Color color,
  VoidCallback onPressed,
});

/// One of four equal buttons that share a phone's width.
class _QuickAddTile extends StatelessWidget {
  const _QuickAddTile({required this.action});

  final _QuickAdd action;

  @override
  Widget build(BuildContext context) => AppSurface(
    key: ValueKey('home-add-${action.name}'),
    tone: AppSurfaceTone.plain,
    border: true,
    radius: AppRadius.md,
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    semanticLabel: 'Add: ${action.label}',
    onTap: action.onPressed,
    child: Column(
      spacing: AppSpacing.xs,
      children: [
        Icon(action.icon, size: AppSizes.iconMd, color: action.color),
        Text(
          action.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ],
    ),
  );
}
