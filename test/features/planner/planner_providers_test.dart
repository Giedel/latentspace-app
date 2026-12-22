import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';

TodoItem todo(String id, {DateTime? dueAt, DateTime? createdAt}) {
  final created = createdAt ?? DateTime(2026, 12, 1);
  return TodoItem(
    id: id,
    title: id,
    dueAt: dueAt,
    createdAt: created,
    updatedAt: created,
  );
}

UpcomingItem agendaTodo(String id, DateTime at) => UpcomingItem(
  key: 'todo:$id',
  kind: UpcomingKind.todo,
  sourceId: id,
  title: id,
  at: at,
);

void main() {
  final now = DateTime(2026, 12, 22, 10);

  group('PlannerAgendaData.from', () {
    test('keeps a dated todo the agenda dropped under Later', () {
      final data = PlannerAgendaData.from(
        upcoming: const [],
        openTodos: [todo('far', dueAt: DateTime(2027, 6, 1))],
        now: now,
      );

      expect(data.laterTodos.map((entry) => entry.id), ['far']);
      expect(data.overdueTodos, isEmpty);
      expect(data.undatedTodos, isEmpty);
    });

    test('keeps a todo past the agenda limit under Later', () {
      final dueAt = DateTime(2026, 12, 23, 9);
      final data = PlannerAgendaData.from(
        upcoming: [agendaTodo('first', DateTime(2026, 12, 22, 11))],
        openTodos: [
          todo('first', dueAt: DateTime(2026, 12, 22, 11)),
          todo('dropped', dueAt: dueAt),
        ],
        now: now,
      );

      expect(data.laterTodos.map((entry) => entry.id), ['dropped']);
    });

    test('does not repeat a dated todo the agenda already shows', () {
      final dueAt = DateTime(2026, 12, 23, 9);
      final data = PlannerAgendaData.from(
        upcoming: [agendaTodo('soon', dueAt)],
        openTodos: [todo('soon', dueAt: dueAt)],
        now: now,
      );

      expect(data.laterTodos, isEmpty);
    });

    test('splits overdue, later and undated todos, each ordered', () {
      final data = PlannerAgendaData.from(
        upcoming: const [],
        openTodos: [
          todo('undated-new', createdAt: DateTime(2026, 12, 2)),
          todo('late-b', dueAt: DateTime(2026, 12, 21)),
          todo('later', dueAt: DateTime(2027, 3, 1)),
          todo('undated-old', createdAt: DateTime(2026, 12, 1)),
          todo('late-a', dueAt: DateTime(2026, 12, 20)),
        ],
        now: now,
      );

      expect(data.overdueTodos.map((entry) => entry.id), ['late-a', 'late-b']);
      expect(data.laterTodos.map((entry) => entry.id), ['later']);
      expect(data.undatedTodos.map((entry) => entry.id), [
        'undated-old',
        'undated-new',
      ]);
    });
  });
}
