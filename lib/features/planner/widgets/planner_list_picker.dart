import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/theme/app_tokens.dart';

final todoListsProvider = FutureProvider.autoDispose<List<TodoList>>((ref) {
  ref.reloadWhenChanged((database) => [database.todoLists]);
  return ref.watch(schedulingServiceProvider).listTodoLists();
});

/// Chooses the list of a to-do. Takes no room while there are no lists.
class PlannerListPicker extends ConsumerWidget {
  const PlannerListPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String? value;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(todoListsProvider).value ?? const <TodoList>[];
    if (lists.isEmpty) return const SizedBox.shrink();
    final isKnown = lists.any((list) => list.id == value);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: DropdownButtonFormField<String?>(
        key: const ValueKey('planner-list-field'),
        isExpanded: true,
        initialValue: isKnown ? value : null,
        decoration: const InputDecoration(labelText: 'List'),
        items: [
          const DropdownMenuItem(child: Text('No list')),
          for (final list in lists)
            DropdownMenuItem(value: list.id, child: Text(list.name)),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
