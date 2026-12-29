import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';
import '../../../core/notifications/reminder_notification_service.dart'
    show ReminderAlert;
import '../../../core/services/service_providers.dart';
import '../../../core/trash/trash_models.dart';
import '../../../core/trash/trash_service.dart';

/// Everything in the trash. Reloads when any of its tables changes.
final trashContentsProvider = FutureProvider.autoDispose<TrashContents>((ref) {
  ref.reloadWhenChanged(
    (database) => [
      database.notes,
      database.scheduleEvents,
      database.reminders,
      database.todoItems,
      database.financeTransactions,
      database.financeBudgets,
      database.financeCategories,
      database.memoryItems,
    ],
  );
  return ref.watch(trashServiceProvider).load();
});

/// The kind the trash list shows, or null for all of them.
class TrashFilter extends Notifier<TrashKind?> {
  @override
  TrashKind? build() => null;

  void select(TrashKind? kind) => state = kind;
}

final trashFilterProvider =
    NotifierProvider.autoDispose<TrashFilter, TrashKind?>(TrashFilter.new);

/// Restores and erases items.
///
/// The screens of the restored items watch their tables, so they refresh by
/// themselves.
class TrashController {
  TrashController(this._ref);

  final Ref _ref;

  TrashService get _service => _ref.read(trashServiceProvider);

  Future<ReminderAlert?> restore(TrashItem item) async {
    final alert = await _service.restore(item);
    _ref.invalidate(trashContentsProvider);
    return alert;
  }

  Future<void> erase(TrashItem item) async {
    await _service.erase(item);
    _ref.invalidate(trashContentsProvider);
  }
}

final trashControllerProvider = Provider<TrashController>(TrashController.new);
