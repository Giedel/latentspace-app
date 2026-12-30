import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/trash/trash_models.dart';
import 'package:latentspace/core/trash/trash_service.dart';

import '../notifications/notification_service_test_context.dart';

class _BrokenNotes extends NotesService {
  _BrokenNotes(super.dao);

  @override
  Future<void> restoreNote(String id) async => throw Exception('disk full');
}

void main() {
  late NotesService notes;
  late FinanceService finance;
  late MemoryService memory;
  late TrashService trash;

  setUp(() async {
    setUpNotificationService();
    await notifications.initialize();
    final settings = SettingsRepository(database.settingsDao);
    notes = NotesService(database.notesDao, clock: () => now);
    finance = FinanceService(
      categories: database.financeCategoryDao,
      transactions: database.financeTransactionDao,
      budgets: database.financeBudgetDao,
      clock: () => now,
    );
    memory = MemoryService(
      items: database.memoryItemDao,
      tags: database.memoryTagDao,
      links: database.memoryLinkDao,
      events: database.memoryEventDao,
      settings: settings,
      clock: () => now,
    );
    trash = TrashService(
      database: database,
      settings: settings,
      notes: notes,
      scheduling: scheduling,
      finance: finance,
      memory: memory,
      notifications: notifications,
      clock: () => now,
    );
  });
  tearDown(() => database.close());

  void later([Duration by = const Duration(minutes: 1)]) => now = now.add(by);

  Future<String> remember(
    String value, {
    MemorySensitivity sensitivity = MemorySensitivity.normal,
  }) async => (await memory.contribute(
    MemoryContribution(
      value: value,
      kind: MemoryKind.fact,
      sensitivity: sensitivity,
      source: const MemorySource(type: MemorySourceType.user, label: 'You'),
    ),
  )).item.id;

  Future<FinanceBudget> budgetFor(FinanceCategory category) =>
      finance.createBudget(
        categoryId: category.id,
        amountMinor: 10000,
        currency: 'EUR',
      );

  /// Deletes one item of every kind, a minute apart, in enum order.
  Future<void> fillTrash() async {
    final note = await notes.createNote(title: 'Note', content: '');
    final event = await scheduling.createEvent(
      title: 'Event',
      startAt: futureTrigger,
      endAt: futureTrigger,
    );
    final reminder = await scheduling.createReminder(
      title: 'Reminder',
      triggerAt: futureTrigger,
    );
    final todo = await scheduling.createTodo(title: 'Todo');
    final list = await scheduling.createList('Work');
    final transaction = await finance.createTransaction(
      kind: 'expense',
      amountMinor: 1250,
      currency: 'EUR',
      note: 'Lunch',
      occurredAt: now,
    );
    final kept = await finance.createCategory(name: 'Food', kind: 'expense');
    final budget = await budgetFor(kept);
    final bill = await finance.createBill(
      name: 'Rent',
      amountMinor: 100,
      currency: 'EUR',
      frequency: BillFrequency.monthly,
      dueOn: now,
    );
    final goal = await finance.createGoal(
      name: 'Trip',
      targetMinor: 100,
      currency: 'EUR',
    );
    final gone = await finance.createCategory(name: 'Travel', kind: 'expense');
    final fact = await remember('Likes tea');

    for (final delete in [
      () => notes.softDeleteNote(note.id),
      () => scheduling.deleteEvent(event.id),
      () => scheduling.deleteReminder(reminder.id),
      () => scheduling.deleteTodo(todo.id),
      () => scheduling.deleteList(list.id),
      () => finance.deleteTransaction(transaction.id),
      () => finance.deleteBudget(budget.id),
      () => finance.deleteBill(bill.id),
      () => finance.deleteGoal(goal.id),
      () => finance.deleteCategory(gone.id),
      () => memory.softDelete(fact),
    ]) {
      later();
      await delete();
    }
  }

  Future<TrashItem> only() async => (await trash.load()).items.single;

  Matcher failsWith(TrashProblem problem) => throwsA(
    isA<TrashException>().having((e) => e.problem, 'problem', problem),
  );

  group('load', () {
    test('merges every kind, newest deletion first', () async {
      await fillTrash();

      final contents = await trash.load();

      expect(contents.unavailable, isEmpty);
      expect(
        contents.items.map((item) => item.kind),
        TrashKind.values.reversed,
      );
      expect(
        contents.items.map((item) => item.title),
        containsAll(['Note', 'Food', 'Travel', 'Likes tea']),
      );
      expect(
        contents.items
            .firstWhere((item) => item.kind == TrashKind.transaction)
            .title,
        allOf(contains('12.50'), contains('Lunch')),
      );
    });

    test('leaves out active items', () async {
      await notes.createNote(title: 'Active', content: '');

      expect((await trash.load()).items, isEmpty);
    });

    test('still shows the other kinds when one cannot be read', () async {
      await fillTrash();
      await database.customStatement('DROP TABLE notes');

      final contents = await trash.load();

      expect(contents.unavailable, {TrashKind.note});
      expect(contents.items, hasLength(TrashKind.values.length - 1));
    });

    test('does not spell out a private memory', () async {
      await memory.softDelete(
        await remember('Has asthma', sensitivity: MemorySensitivity.sensitive),
      );

      expect((await only()).title, 'Private memory');
    });

    test('names a linked reminder after its parent', () async {
      final todo = await scheduling.createTodo(title: 'Pay rent');
      final reminder = await scheduling.createReminder(
        triggerAt: futureTrigger,
        todoId: todo.id,
      );
      await scheduling.deleteReminder(reminder.id);

      expect((await only()).title, 'Pay rent');
    });
  });

  group('restore', () {
    test('brings back every kind', () async {
      await fillTrash();

      // Parents are deleted after their children here, so start with them.
      for (final item in (await trash.load()).items) {
        await trash.restore(item);
      }

      expect((await trash.load()).items, isEmpty);
      expect(await notes.listActiveNotes(), hasLength(1));
      expect(await finance.listActiveBudgets(), hasLength(1));
      expect(await finance.listActiveCategories(), hasLength(greaterThan(1)));
      expect(await memory.query(const MemoryQuery()), hasLength(1));
    });

    test('reports an item that is already restored', () async {
      final note = await notes.createNote(title: 'Note', content: '');
      await notes.softDeleteNote(note.id);
      final item = await only();
      await trash.restore(item);

      await expectLater(
        trash.restore(item),
        failsWith(TrashProblem.notInTrash),
      );
    });

    test('reports a conflict with an active budget', () async {
      final category = await finance.createCategory(
        name: 'Food',
        kind: 'expense',
      );
      await finance.deleteBudget((await budgetFor(category)).id);
      await budgetFor(category);

      await expectLater(
        trash.restore(await only()),
        failsWith(TrashProblem.conflict),
      );
    });

    test('reports a conflict with a newer list of the same name', () async {
      await scheduling.deleteList((await scheduling.createList('Work')).id);
      await scheduling.createList('work');

      await expectLater(
        trash.restore(await only()),
        failsWith(TrashProblem.conflict),
      );
    });

    test('asks for the category of a budget first', () async {
      final category = await finance.createCategory(
        name: 'Food',
        kind: 'expense',
      );
      await budgetFor(category);
      await finance.deleteCategory(category.id);
      final items = (await trash.load()).items;
      final budget = items.firstWhere((item) => item.kind == TrashKind.budget);

      await expectLater(
        trash.restore(budget),
        failsWith(TrashProblem.parentDeleted),
      );
      await trash.restore(
        items.firstWhere((item) => item.kind == TrashKind.category),
      );
      await trash.restore(budget);
      expect(await finance.listActiveBudgets(), hasLength(1));
    });

    test('hides an unexpected failure behind a typed one', () async {
      final note = await notes.createNote(title: 'Note', content: '');
      await notes.softDeleteNote(note.id);
      final broken = TrashService(
        database: database,
        settings: SettingsRepository(database.settingsDao),
        notes: _BrokenNotes(database.notesDao),
        scheduling: scheduling,
        finance: finance,
        memory: memory,
        notifications: notifications,
        clock: () => now,
      );

      await expectLater(
        broken.restore(await only()),
        failsWith(TrashProblem.failed),
      );
      expect(await only(), isNotNull);
    });
  });

  group('restoring a reminder', () {
    Future<TrashItem> deletedReminder() async {
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );
      await scheduling.deleteReminder(reminder.id);
      return only();
    }

    test('schedules it again when it is still to come', () async {
      final item = await deletedReminder();

      expect(await trash.restore(item), ReminderAlert.scheduled);
      expect(gateway.scheduled.values.single.reminderId, item.id);
    });

    test('does not alert when its time has passed', () async {
      final item = await deletedReminder();
      now = futureTrigger.add(const Duration(minutes: 1));

      expect(await trash.restore(item), ReminderAlert.notNeeded);
      expect(gateway.scheduled, isEmpty);
    });

    test('is refused while its to-do is deleted', () async {
      final todo = await scheduling.createTodo(title: 'Pay rent');
      await scheduling.createReminder(
        triggerAt: futureTrigger,
        todoId: todo.id,
      );
      await scheduling.deleteTodo(todo.id);
      final items = (await trash.load()).items;
      final reminder = items.firstWhere(
        (item) => item.kind == TrashKind.reminder,
      );

      await expectLater(
        trash.restore(reminder),
        failsWith(TrashProblem.parentDeleted),
      );
      await trash.restore(
        items.firstWhere((item) => item.kind == TrashKind.todo),
      );
      expect(await trash.restore(reminder), ReminderAlert.scheduled);
    });
  });

  group('erase', () {
    test('removes every kind for good', () async {
      await fillTrash();

      for (final item in (await trash.load()).items) {
        await trash.erase(item);
      }

      expect((await trash.load()).items, isEmpty);
      expect(await database.select(database.notes).get(), isEmpty);
      expect(await database.select(database.memoryItems).get(), isEmpty);
    });

    test('never touches an active item', () async {
      final todo = await scheduling.createTodo(title: 'Active');

      await expectLater(
        trash.erase(
          TrashItem(
            kind: TrashKind.todo,
            id: todo.id,
            title: 'Active',
            deletedAt: now,
            erasedAt: now,
          ),
        ),
        failsWith(TrashProblem.notInTrash),
      );
      expect(await scheduling.getTodo(todo.id), isNotNull);
    });

    test('takes the deleted reminders of an event along', () async {
      final event = await scheduling.createEvent(
        title: 'Dentist',
        startAt: futureTrigger,
        endAt: futureTrigger,
      );
      await scheduling.createReminder(
        triggerAt: futureTrigger,
        eventId: event.id,
      );
      await scheduling.deleteEvent(event.id);

      await trash.erase(
        (await trash.load()).items.firstWhere(
          (item) => item.kind == TrashKind.event,
        ),
      );

      expect((await trash.load()).items, isEmpty);
    });

    test('keeps the transactions of an erased category', () async {
      final category = await finance.createCategory(
        name: 'Food',
        kind: 'expense',
      );
      await budgetFor(category);
      final transaction = await finance.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'EUR',
        categoryId: category.id,
        occurredAt: now,
      );
      await finance.deleteCategory(category.id);

      await trash.erase(
        (await trash.load()).items.firstWhere(
          (item) => item.kind == TrashKind.category,
        ),
      );

      final kept = await finance.getTransaction(transaction.id);
      expect(kept, isNotNull);
      expect(kept!.categoryId, isNull);
      expect((await trash.load()).items, isEmpty);
    });
  });

  group('after 30 days', () {
    test('an item is erased, and not a moment earlier', () async {
      await trash.load();
      final note = await notes.createNote(title: 'Note', content: '');
      await notes.softDeleteNote(note.id);
      final erasedAt = (await only()).erasedAt;

      now = erasedAt.subtract(const Duration(seconds: 1));
      expect(await trash.eraseExpired(), 0);

      now = erasedAt;
      expect(await trash.eraseExpired(), 1);
      expect(await database.select(database.notes).get(), isEmpty);
    });

    test('items deleted before the trash existed get 30 days too', () async {
      final note = await notes.createNote(title: 'Old', content: '');
      await notes.softDeleteNote(note.id);
      later(const Duration(days: 300));

      expect(await trash.eraseExpired(), 0);
      expect((await only()).erasedAt, now.add(TrashService.retention));

      later(TrashService.retention);
      expect(await trash.eraseExpired(), 1);
    });

    test('more items than the screen shows are all erased', () async {
      await trash.load();
      for (var index = 0; index <= TrashService.maxPerKind; index++) {
        final note = await notes.createNote(title: 'Note $index', content: '');
        await notes.softDeleteNote(note.id);
      }
      later(const Duration(days: 31));

      expect(await trash.eraseExpired(), TrashService.maxPerKind + 1);
    });
  });
}
