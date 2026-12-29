import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/list_upcoming_tool.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late SchedulingService planner;
  late NotesService notes;
  // A Tuesday.
  final now = DateTime(2026, 12, 29, 9);

  setUp(() async {
    database = createTestDatabase();
    planner = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
    notes = NotesService(database.notesDao);
    for (final (title, day) in [
      ('Dentist', 30),
      ('Team meeting', 31),
      ('Eye appointment', 30),
    ]) {
      await planner.createEvent(
        title: title,
        startAt: DateTime(2026, 12, day, 10),
        endAt: DateTime(2026, 12, day, 11),
      );
    }
    await planner.createTodo(title: 'Pay rent');
    await planner.createTodo(title: 'Water the plants');
    await planner.createReminder(
      title: 'Call mom',
      triggerAt: DateTime(2026, 12, 30, 17),
    );
    await notes.createNote(title: 'Groceries', content: 'milk and eggs');
    await notes.createNote(title: 'Trip ideas', content: 'buy groceries');
  });
  tearDown(() => database.close());

  for (final (words, titles, isCertain) in [
    ('my dentist appointment', ['Dentist'], true),
    ('the meeting', ['Team meeting'], true),
    ('team meeting on Thursday', ['Team meeting'], true),
    ('event tomorrow', ['Dentist', 'Eye appointment'], true),
    ('gym', <String>[], false),
    ('dentist in March', ['Dentist'], false),
  ]) {
    test('event "$words"', () async {
      final found = await planner.findEvents(words);
      expect({for (final event in found.items) event.title}, titles.toSet());
      expect(found.isCertain, isCertain);
    });
  }

  test('an only vaguely named event could be any of them', () async {
    final found = await planner.findEvents('my event');
    expect(found.items, hasLength(3));
    expect(found.isCertain, isFalse);
  });

  test('todos and reminders are found by their titles', () async {
    final rent = await planner.findTodos('pay rent todo');
    expect(rent.items.single.title, 'Pay rent');
    expect(rent.isCertain, isTrue);
    final mom = await planner.findReminders('reminder to call mom');
    expect(mom.items.single.title, 'Call mom');
    expect(mom.isCertain, isTrue);
    await planner.completeTodo(rent.items.single.id);
    expect((await planner.findTodos('pay rent')).items, isEmpty);
  });

  test('a note is found by its title before its content', () async {
    expect(
      (await notes.findNotes('Groceries')).items.single.title,
      'Groceries',
    );
    expect(
      (await notes.findNotes('note with eggs')).items.single.title,
      'Groceries',
    );
    expect((await notes.findNotes('gym note')).items, isEmpty);
  });

  test('the agenda also names todos that have no date', () async {
    final result = await ListUpcomingTool(planner)
        .execute(const ToolContext(), const {});
    final undated = result.toJson()['todos_without_a_date']! as List;
    expect([
      for (final todo in undated) (todo as Map)['title'],
    ], unorderedEquals(['Pay rent', 'Water the plants']));
  });
}
