import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/export/export_service.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/note_document.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/scheduling/event_details.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';

import '../../helpers/test_database.dart';

void main() {
  final now = DateTime.utc(2026, 3, 1, 12);
  late AppDatabase database;
  late NotesService notes;
  late SchedulingService scheduling;
  late FinanceService finance;
  late MemoryService memory;
  late ExportService service;

  setUp(() {
    database = createTestDatabase();
    notes = NotesService(database.notesDao, clock: () => now);
    scheduling = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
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
      settings: SettingsRepository(database.settingsDao),
      clock: () => now,
    );
    service = ExportService(
      database: database,
      notes: notes,
      scheduling: scheduling,
      finance: finance,
      memory: memory,
      clock: () => now,
    );
  });
  tearDown(() => database.close());

  Future<Map<String, dynamic>> export({bool private = false}) async =>
      jsonDecode((await service.export(includePrivateMemories: private)).json)
          as Map<String, dynamic>;

  Future<void> remember(String value, MemorySensitivity sensitivity) =>
      memory.contribute(
        MemoryContribution(
          value: value,
          kind: MemoryKind.fact,
          sensitivity: sensitivity,
          source: const MemorySource(type: MemorySourceType.user, label: 'You'),
        ),
      );

  test('empty data is a complete, valid file', () async {
    final result = await service.export();

    expect(result.fileName, 'latentspace-2026-03-01.json');
    final json = jsonDecode(result.json) as Map<String, dynamic>;
    expect(json['format'], 'latentspace-export');
    expect(json['version'], 2);
    expect(json['exported_at'], '2026-03-01T12:00:00.000Z');
    expect(json['notes'], isEmpty);
    expect(json['planner'], {
      'events': [],
      'todo_lists': [],
      'todos': [],
      'reminders': [],
    });
    expect((json['finances'] as Map)['transactions'], isEmpty);
    expect(json['memories'], isEmpty);
  });

  test('notes keep line breaks, quotes and every script', () async {
    const content = 'Línea "uno"\n日本語 · العربية · 👨‍👩‍👧\t\\end';
    await notes.createNote(title: 'Идеи', content: content);
    final deleted = await notes.createNote(title: 'Gone', content: '');
    await notes.softDeleteNote(deleted.id);

    final note = ((await export())['notes'] as List).single as Map;

    expect(note['title'], 'Идеи');
    expect(note['content'], content);
    expect(note['created_at'], '2026-03-01T12:00:00.000Z');
  });

  test('planner times are UTC, whatever zone they were given in', () async {
    final local = DateTime(2026, 7, 1, 9, 30);
    final event = await scheduling.createEvent(
      title: 'Standup',
      startAt: local,
      endAt: local.add(const Duration(minutes: 15)),
      recurrenceRule: 'FREQ=WEEKLY',
    );
    await scheduling.createReminder(triggerAt: local, eventId: event.id);
    final done = await scheduling.createTodo(title: 'Pay rent', dueAt: local);
    await scheduling.completeTodo(done.id);

    final planner = (await export())['planner'] as Map;

    final exported = (planner['events'] as List).single as Map;
    expect(exported['start_at'], local.toUtc().toIso8601String());
    expect(exported['recurrence_rule'], 'FREQ=WEEKLY');
    expect((planner['reminders'] as List).single['event_id'], event.id);
    final todo = (planner['todos'] as List).single as Map;
    expect(todo['completed_at'], isNotNull);
    expect(todo.containsKey('details'), isTrue);
  });

  test('a formatted note has its plain text and Markdown', () async {
    final document = NoteDocument.fromMarkdown('# Trip\n- [ ] Pack');
    final note = await notes.createNote(
      content: document.plainText,
      richContent: document.toDelta(),
    );
    await notes.updateNote(note.id, isPinned: true);
    await notes.createNote(content: 'Plain');

    final exported = [
      for (final note in (await export())['notes'] as List)
        if (note case final Map<String, Object?> map) map,
    ];
    final rich = exported.singleWhere((note) => note['title'] == 'Trip');
    expect(rich['content'], 'Trip\nPack');
    expect(rich['markdown'], '# Trip\n- [ ] Pack');
    expect(rich['pinned_at'], isNotNull);
    final plain = exported.singleWhere((note) => note['title'] == 'Plain');
    expect(plain['markdown'], isNull);
    expect(plain['pinned_at'], isNull);
  });

  test('bills and goals are exported with calendar dates', () async {
    await finance.createBill(
      name: 'Rent',
      amountMinor: 120000,
      currency: 'USD',
      frequency: BillFrequency.monthly,
      dueOn: DateTime.utc(2026, 1, 31),
    );
    await finance.createGoal(
      name: 'Trip',
      targetMinor: 50000,
      currency: 'USD',
      savedMinor: 100,
    );

    final finances = (await export())['finances'] as Map;

    final bill = (finances['bills'] as List).single as Map;
    expect(bill['next_due_on'], '2026-01-31');
    expect(bill['frequency'], 'monthly');
    final goal = (finances['goals'] as List).single as Map;
    expect(goal['saved_minor'], 100);
    expect(goal['target_date'], isNull);
  });

  test('a to-do refers to its list, unless the list is deleted', () async {
    final work = await scheduling.createList('Work');
    final gone = await scheduling.createList('Old');
    await scheduling.createTodo(title: 'A', listId: work.id);
    await scheduling.createTodo(title: 'B', listId: gone.id);
    await scheduling.deleteList(gone.id);

    final planner = (await export())['planner'] as Map;

    expect((planner['todo_lists'] as List).single['name'], 'Work');
    expect(
      {
        for (final todo in planner['todos'] as List)
          todo['title']: todo['list_id'],
      },
      {'A': work.id, 'B': null},
    );
  });

  test('an all-day event has dates and no times', () async {
    await scheduling.createEvent(
      title: 'Trip',
      startAt: DateTime(2026, 7, 1),
      endAt: DateTime(2026, 7, 3),
      allDay: true,
      color: EventColor.blue,
    );

    final events = ((await export())['planner'] as Map)['events'] as List;

    final event = events.single as Map;
    expect(event['all_day'], isTrue);
    expect(event['first_day'], '2026-07-01');
    expect(event['last_day'], '2026-07-03');
    expect(event['start_at'], isNull);
    expect(event['end_at'], isNull);
    expect(event['color'], 'blue');
  });

  test('amounts are exact minor units with their currency', () async {
    final category = await finance.createCategory(
      name: 'Food',
      kind: 'expense',
    );
    await finance.createBudget(
      categoryId: category.id,
      amountMinor: 40001,
      currency: 'EUR',
    );
    for (final (amount, currency) in [(1, 'EUR'), (123456789, 'JPY')]) {
      await finance.createTransaction(
        kind: 'expense',
        amountMinor: amount,
        currency: currency,
        categoryId: category.id,
        occurredAt: DateTime(2026, 2, 28, 23, 59),
      );
    }

    final finances = (await export())['finances'] as Map;

    final transactions = (finances['transactions'] as List).cast<Map>();
    expect(
      transactions.map((row) => (row['amount_minor'], row['currency'])),
      unorderedEquals([(1, 'EUR'), (123456789, 'JPY')]),
    );
    expect(transactions.first['date'], '2026-02-28');
    expect((finances['budgets'] as List).single['amount_minor'], 40001);
  });

  test('private memories are counted, and included only on request', () async {
    await remember('Likes tea', MemorySensitivity.normal);
    await remember('Has asthma', MemorySensitivity.sensitive);
    await remember('Passport is in the safe', MemorySensitivity.restricted);

    final result = await service.export();
    expect(result.privateMemoriesLeftOut, 2);
    expect(result.json, isNot(contains('asthma')));
    expect(result.json, isNot(contains('Passport')));
    expect(result.json, contains('Likes tea'));

    final everything = await export(private: true);
    expect(everything['memories'], hasLength(3));
    expect(everything['private_memories_left_out'], 0);
  });

  test('more memories than one page are all exported', () async {
    for (var index = 0; index <= MemoryQuery.maxLimit; index++) {
      await remember('Fact number $index', MemorySensitivity.normal);
    }

    expect((await export())['memories'], hasLength(MemoryQuery.maxLimit + 1));
  });
}
