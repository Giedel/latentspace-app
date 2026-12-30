import 'package:flutter/foundation.dart';

import '../database/app_database.dart';
import '../database/repositories/settings_repository.dart';
import '../finance/finance_errors.dart';
import '../finance/finance_service.dart';
import '../finance/money.dart';
import '../memory/memory_errors.dart';
import '../memory/memory_models.dart';
import '../memory/memory_service.dart';
import '../notes/notes_service.dart';
import '../notifications/reminder_notification_service.dart';
import '../scheduling/scheduling_errors.dart';
import '../scheduling/scheduling_service.dart';
import 'trash_models.dart';

/// Deleted items of every domain in one list.
///
/// Restoring and erasing go through each domain's own service, which keeps
/// owning its rules. This service adds the order, the retention period, one
/// kind of error and the reminder notifications.
class TrashService {
  TrashService({
    required this._database,
    required this._settings,
    required this._notes,
    required this._scheduling,
    required this._finance,
    required this._memory,
    required this._notifications,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// How long a deleted item can be restored.
  static const retention = Duration(days: 30);

  /// When the retention period first applied on this device.
  ///
  /// Items deleted before that get the full period too, because the user could
  /// not see or restore them earlier.
  static const retentionStartKey = 'trash_retention_started_at';

  /// The most items read per kind.
  static const maxPerKind = 200;

  final AppDatabase _database;
  final SettingsRepository _settings;
  final NotesService _notes;
  final SchedulingService _scheduling;
  final FinanceService _finance;
  final MemoryService _memory;
  final ReminderNotificationService _notifications;
  final DateTime Function() _clock;

  /// Reads the trash, newest deletion first.
  ///
  /// A kind that cannot be read is reported in [TrashContents.unavailable] and
  /// does not hide the others.
  Future<TrashContents> load() => _load(limit: maxPerKind);

  Future<TrashContents> _load({required int? limit}) async {
    final startedAt = await retentionStart();
    final items = <TrashItem>[];
    final unavailable = <TrashKind>{};
    for (final kind in TrashKind.values) {
      try {
        for (final (:id, :title, :deletedAt) in await _read(kind, limit)) {
          items.add(
            TrashItem(
              kind: kind,
              id: id,
              title: title,
              deletedAt: deletedAt,
              erasedAt: _erasedAt(deletedAt, startedAt),
            ),
          );
        }
      } catch (error, stackTrace) {
        debugPrint('Trash: ${kind.name} unavailable: $error\n$stackTrace');
        unavailable.add(kind);
      }
    }
    items.sort((a, b) {
      final byTime = b.deletedAt.compareTo(a.deletedAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    return TrashContents(items: items, unavailable: unavailable);
  }

  /// Puts [item] back where it was.
  ///
  /// Returns whether a restored reminder will alert, or null for other kinds
  /// and when that could not be found out. Throws [TrashException].
  Future<ReminderAlert?> restore(TrashItem item) async {
    final id = item.id;
    await _guard(() async {
      switch (item.kind) {
        case TrashKind.note:
          await _notes.restoreNote(id);
        case TrashKind.event:
          await _scheduling.restoreEvent(id);
        case TrashKind.reminder:
          await _requireActiveParent(id);
          await _scheduling.restoreReminder(id);
        case TrashKind.todo:
          await _scheduling.restoreTodo(id);
        case TrashKind.todoList:
          await _scheduling.restoreList(id);
        case TrashKind.transaction:
          await _finance.restoreTransaction(id);
        case TrashKind.budget:
          await _requireActiveCategory(id);
          await _finance.restoreBudget(id);
        case TrashKind.bill:
          await _finance.restoreBill(id);
        case TrashKind.goal:
          await _finance.restoreGoal(id);
        case TrashKind.category:
          await _finance.restoreCategory(id);
        case TrashKind.memory:
          await _memory.restore(id);
      }
    }, item);
    return _updateNotifications(item);
  }

  /// Erases [item] for good. Throws [TrashException].
  Future<void> erase(TrashItem item) =>
      _guard(() => _erase(item.kind, item.id), item);

  /// Erases items whose time in the trash is over.
  ///
  /// Reads without a limit, because the oldest items are the expired ones.
  /// Memories are left to their own maintenance, which has the same period.
  /// An item that cannot be erased stays, and the next run tries it again.
  /// Returns how many items were erased.
  Future<int> eraseExpired() async {
    final now = _clock();
    var erased = 0;
    for (final item in (await _load(limit: null)).items) {
      if (item.kind == TrashKind.memory || item.erasedAt.isAfter(now)) continue;
      try {
        await _erase(item.kind, item.id);
        erased++;
      } catch (error) {
        debugPrint('Trash: expired ${item.kind.name} kept: $error');
      }
    }
    return erased;
  }

  Future<void> _erase(TrashKind kind, String id) => switch (kind) {
    TrashKind.note => _notes.permanentlyDeleteNote(id),
    TrashKind.event => _scheduling.eraseEvent(id),
    TrashKind.reminder => _scheduling.eraseReminder(id),
    TrashKind.todo => _scheduling.eraseTodo(id),
    TrashKind.todoList => _scheduling.eraseList(id),
    TrashKind.transaction => _finance.eraseTransaction(id),
    TrashKind.budget => _finance.eraseBudget(id),
    TrashKind.bill => _finance.eraseBill(id),
    TrashKind.goal => _finance.eraseGoal(id),
    TrashKind.category => _finance.eraseCategory(id),
    TrashKind.memory => _memory.purge(id),
  };

  Future<List<({String id, String title, DateTime deletedAt})>> _read(
    TrashKind kind,
    int? limit,
  ) async {
    switch (kind) {
      case TrashKind.note:
        final rows = await _database.notesDao.getDeletedNotes(limit: limit);
        return [
          for (final row in rows)
            (id: row.id, title: row.title, deletedAt: row.deletedAt!),
        ];
      case TrashKind.event:
        final rows = await _database.scheduleEventDao.getDeletedEvents(
          limit: limit,
        );
        return [
          for (final row in rows)
            (id: row.id, title: row.title, deletedAt: row.deletedAt!),
        ];
      case TrashKind.reminder:
        final rows = await _database.reminderDao.getDeletedReminders(
          limit: limit,
        );
        return [
          for (final row in rows)
            (
              id: row.id,
              title: row.title ?? await _parentTitle(row) ?? 'Reminder',
              deletedAt: row.deletedAt!,
            ),
        ];
      case TrashKind.todo:
        final rows = await _database.todoItemDao.getDeletedTodos(limit: limit);
        return [
          for (final row in rows)
            (id: row.id, title: row.title, deletedAt: row.deletedAt!),
        ];
      case TrashKind.todoList:
        final rows = await _database.todoListDao.getDeletedLists(limit: limit);
        return [
          for (final row in rows)
            (id: row.id, title: row.name, deletedAt: row.deletedAt!),
        ];
      case TrashKind.transaction:
        final rows = await _database.financeTransactionDao
            .getDeletedTransactions(limit: limit);
        return [
          for (final row in rows)
            (
              id: row.id,
              title: [
                Money(
                  minorUnits: row.amountMinor,
                  currency: row.currency,
                ).format(),
                if (row.note.trim().isNotEmpty) row.note.trim(),
              ].join(' · '),
              deletedAt: row.deletedAt!,
            ),
        ];
      case TrashKind.budget:
        final rows = await _database.financeBudgetDao.getDeletedBudgets(
          limit: limit,
        );
        return [
          for (final row in rows)
            (
              id: row.id,
              title:
                  (await _database.financeCategoryDao.findById(row.categoryId))
                      ?.name ??
                  'Budget',
              deletedAt: row.deletedAt!,
            ),
        ];
      case TrashKind.bill:
        final rows = await _database.financeBillDao.getDeletedBills(
          limit: limit,
        );
        return [
          for (final row in rows)
            (id: row.id, title: row.name, deletedAt: row.deletedAt!),
        ];
      case TrashKind.goal:
        final rows = await _database.financeGoalDao.getDeletedGoals(
          limit: limit,
        );
        return [
          for (final row in rows)
            (id: row.id, title: row.name, deletedAt: row.deletedAt!),
        ];
      case TrashKind.category:
        final rows = await _database.financeCategoryDao.getDeletedCategories(
          limit: limit,
        );
        return [
          for (final row in rows)
            (id: row.id, title: row.name, deletedAt: row.deletedAt!),
        ];
      case TrashKind.memory:
        final rows = await _database.memoryItemDao.getDeletedItems(
          limit: MemoryQuery.maxLimit,
        );
        return [
          for (final row in rows)
            (
              id: row.id,
              // Private memories are not spelled out in a mixed list.
              title: row.sensitivity == MemorySensitivity.normal.wire
                  ? row.value
                  : 'Private memory',
              deletedAt: row.deletedAt!,
            ),
        ];
    }
  }

  Future<String?> _parentTitle(Reminder reminder) async {
    if (reminder.eventId case final eventId?) {
      return (await _database.scheduleEventDao.findById(eventId))?.title;
    }
    if (reminder.todoId case final todoId?) {
      return (await _database.todoItemDao.findById(todoId))?.title;
    }
    return null;
  }

  /// A reminder of a deleted event or to-do would be active but shown nowhere.
  Future<void> _requireActiveParent(String reminderId) async {
    final reminder = await _database.reminderDao.findById(reminderId);
    if (reminder == null) return;
    final isParentDeleted =
        (reminder.eventId != null &&
            (await _database.scheduleEventDao.findById(reminder.eventId!))
                    ?.deletedAt !=
                null) ||
        (reminder.todoId != null &&
            (await _database.todoItemDao.findById(reminder.todoId!))
                    ?.deletedAt !=
                null);
    if (isParentDeleted) throw const TrashException(TrashProblem.parentDeleted);
  }

  Future<void> _requireActiveCategory(String budgetId) async {
    final budget = await _database.financeBudgetDao.findById(budgetId);
    if (budget == null) return;
    final category = await _database.financeCategoryDao.findById(
      budget.categoryId,
    );
    if (category?.deletedAt != null) {
      throw const TrashException(TrashProblem.parentDeleted);
    }
  }

  /// The item is already restored here, so a failure must not undo that.
  Future<ReminderAlert?> _updateNotifications(TrashItem item) async {
    try {
      switch (item.kind) {
        case TrashKind.reminder:
          return await _notifications.handleReminderChanged(
            item.id,
            userInitiated: true,
          );
        case TrashKind.event || TrashKind.todo:
          await _notifications.reconcile();
        case _:
          break;
      }
    } catch (error, stackTrace) {
      debugPrint('Trash: notifications not updated: $error\n$stackTrace');
    }
    return null;
  }

  Future<void> _guard(Future<void> Function() change, TrashItem item) async {
    try {
      await change();
    } on TrashException {
      rethrow;
    } on FinanceException catch (error) {
      throw TrashException(switch (error.code) {
        FinanceErrorCode.budgetAlreadyExists => TrashProblem.conflict,
        FinanceErrorCode.budgetNotFound ||
        FinanceErrorCode.billNotFound ||
        FinanceErrorCode.goalNotFound ||
        FinanceErrorCode.categoryNotFound ||
        FinanceErrorCode.transactionNotFound => TrashProblem.notInTrash,
        _ => TrashProblem.failed,
      });
    } on MemoryException catch (error) {
      throw TrashException(switch (error.code) {
        MemoryErrorCode.memoryConflict => TrashProblem.conflict,
        MemoryErrorCode.invalidExpiry => TrashProblem.expired,
        MemoryErrorCode.memoryNotFound ||
        MemoryErrorCode.invalidStateTransition => TrashProblem.notInTrash,
        _ => TrashProblem.failed,
      });
    } on ListNameTakenException {
      throw const TrashException(TrashProblem.conflict);
    } on SchedulingValidationException {
      throw const TrashException(TrashProblem.notInTrash);
    } on StateError {
      // How the notes service reports a note that is missing or not deleted.
      throw const TrashException(TrashProblem.notInTrash);
    } catch (error, stackTrace) {
      debugPrint('Trash: ${item.kind.name} failed: $error\n$stackTrace');
      throw const TrashException(TrashProblem.failed);
    }
  }

  DateTime _erasedAt(DateTime deletedAt, DateTime startedAt) {
    final from = deletedAt.isBefore(startedAt) ? startedAt : deletedAt;
    return from.add(retention);
  }

  /// When the retention period first applied; stored on the first call.
  Future<DateTime> retentionStart() async {
    final stored = await _settings.getString(retentionStartKey);
    final parsed = stored == null ? null : DateTime.tryParse(stored);
    if (parsed != null) return parsed;
    final now = _clock().toUtc();
    await _settings.setString(retentionStartKey, now.toIso8601String());
    return now;
  }
}
