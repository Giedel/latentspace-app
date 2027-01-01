import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:path/path.dart' as p;

import '../../helpers/schema_v10_downgrade.dart';
import '../../helpers/test_database.dart';

void main() {
  final at = DateTime.utc(2026, 1, 1, 8);

  Future<void> insertNote(AppDatabase database) => database.notesDao.insertNote(
    NotesCompanion.insert(
      id: 'note-1',
      title: 'Existing note',
      content: 'Existing body',
      createdAt: at,
      updatedAt: at,
    ),
  );

  Future<void> insertEvent(
    AppDatabase database, {
    String id = 'event-1',
    Value<String?> color = const Value.absent(),
  }) => database.scheduleEventDao.insertEvent(
    ScheduleEventsCompanion.insert(
      id: id,
      title: 'Existing event',
      startAt: at,
      endAt: at.add(const Duration(hours: 1)),
      color: color,
      createdAt: at,
      updatedAt: at,
    ),
  );

  Future<void> insertTodo(AppDatabase database, {String? listId}) =>
      database.todoItemDao.insertTodo(
        TodoItemsCompanion.insert(
          id: 'todo-1',
          title: 'Existing to-do',
          dueAt: Value(at),
          listId: Value(listId),
          createdAt: at,
          updatedAt: at,
        ),
      );

  Future<void> insertCategory(AppDatabase database) =>
      database.financeCategoryDao.insertCategory(
        FinanceCategoriesCompanion.insert(
          id: 'category-1',
          name: 'Rent',
          kind: 'expense',
          createdAt: at,
          updatedAt: at,
        ),
      );

  FinanceBillsCompanion bill({
    String frequency = 'monthly',
    int amountMinor = 90000,
  }) => FinanceBillsCompanion.insert(
    id: 'bill-1',
    name: 'Rent',
    amountMinor: amountMinor,
    currency: 'EUR',
    categoryId: const Value('category-1'),
    frequency: frequency,
    firstDueOn: at,
    nextDueOn: at,
    createdAt: at,
    updatedAt: at,
  );

  FinanceGoalsCompanion goal({int savedMinor = 0}) =>
      FinanceGoalsCompanion.insert(
        id: 'goal-1',
        name: 'Holiday',
        targetMinor: 100000,
        savedMinor: Value(savedMinor),
        currency: 'EUR',
        createdAt: at,
        updatedAt: at,
      );

  group('version 9 to version 10 migration', () {
    late Directory directory;
    late File file;
    AppDatabase? open;

    Future<AppDatabase> reopen() async {
      await open?.close();
      return open = AppDatabase(NativeDatabase(file));
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('latentspace_v10_');
      file = File(p.join(directory.path, 'latentspace.sqlite'));
    });

    tearDown(() async {
      await open?.close();
      open = null;
      await directory.delete(recursive: true);
    });

    Future<AppDatabase> upgradedFromVersion9() async {
      final database = await reopen();
      await insertNote(database);
      await insertEvent(database);
      await insertTodo(database);
      await insertCategory(database);
      await database.customStatement('PRAGMA foreign_keys = OFF');
      await downgradeSchemaV10(database);
      await database.customStatement('PRAGMA user_version = 9');
      return reopen();
    }

    test('keeps every row and gives the new columns their defaults', () async {
      final database = await upgradedFromVersion9();

      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 11);
      final note = (await database.notesDao.findById('note-1'))!;
      expect(note.title, 'Existing note');
      expect(note.content, 'Existing body');
      expect(note.richContent, isNull);
      expect(note.pinnedAt, isNull);
      expect(note.updatedAt.isAtSameMomentAs(at), isTrue);
      final event = (await database.scheduleEventDao.findById('event-1'))!;
      expect(event.title, 'Existing event');
      expect(event.startAt, at);
      expect(event.allDay, isFalse);
      expect(event.color, isNull);
      final todo = (await database.todoItemDao.findById('todo-1'))!;
      expect(todo.title, 'Existing to-do');
      expect(todo.dueAt, at);
      expect(todo.listId, isNull);
      expect(await database.todoListDao.getActiveLists(), isEmpty);
      expect(await database.financeBillDao.getActiveBills(), isEmpty);
      expect(await database.financeGoalDao.getActiveGoals(), isEmpty);
      final problems = await database
          .customSelect('PRAGMA foreign_key_check')
          .get();
      expect(problems, isEmpty);
    });

    test('ends with the same schema as a new database', () async {
      Future<Set<String>> columnsAndIndexes(AppDatabase database) async => {
        for (final row
            in await database
                .customSelect(
                  "SELECT m.name || '.' || c.name || ' ' || c.type || ' ' || "
                  "c.\"notnull\" || ' ' || COALESCE(c.dflt_value, '') AS line "
                  'FROM sqlite_master AS m JOIN pragma_table_info(m.name) AS c '
                  "WHERE m.type = 'table' "
                  "UNION SELECT 'index ' || name FROM sqlite_master "
                  "WHERE type = 'index'",
                )
                .get())
          row.read<String>('line'),
      };
      final fresh = createTestDatabase();
      addTearDown(fresh.close);

      expect(
        await columnsAndIndexes(await upgradedFromVersion9()),
        await columnsAndIndexes(fresh),
      );
    });

    test('checks new values in an upgraded database too', () async {
      final database = await upgradedFromVersion9();
      await expectLater(
        insertEvent(database, id: 'bad', color: const Value('neon')),
        throwsA(isA<SqliteException>()),
      );
      await insertEvent(database, id: 'good', color: const Value('teal'));
    });
  });

  group('version 10 tables', () {
    late AppDatabase database;

    setUp(() => database = createTestDatabase());
    tearDown(() => database.close());

    test('erasing a list keeps its to-dos', () async {
      await database.todoListDao.insertList(
        TodoListsCompanion.insert(
          id: 'list-1',
          name: 'Work',
          createdAt: at,
          updatedAt: at,
        ),
      );
      await insertTodo(database, listId: 'list-1');
      expect(
        await database.todoListDao.permanentlyDeleteList('list-1'),
        0,
        reason: 'an active list is never erased',
      );

      await database.todoListDao.softDeleteList('list-1', deletedAt: at);
      expect(await database.todoListDao.permanentlyDeleteList('list-1'), 1);

      expect((await database.todoItemDao.findById('todo-1'))!.listId, isNull);
    });

    test('a bill needs a known frequency and a positive amount', () async {
      await insertCategory(database);
      for (final bad in [bill(frequency: 'daily'), bill(amountMinor: 0)]) {
        await expectLater(
          database.financeBillDao.insertBill(bad),
          throwsA(isA<SqliteException>()),
        );
      }
      await database.financeBillDao.insertBill(bill());
      final saved = (await database.financeBillDao.findById('bill-1'))!;
      expect(saved.nextDueOn, at);
      expect(saved.showOnCalendar, isTrue);
    });

    test('a goal cannot hold a negative amount', () async {
      await expectLater(
        database.financeGoalDao.insertGoal(goal(savedMinor: -1)),
        throwsA(isA<SqliteException>()),
      );
      await database.financeGoalDao.insertGoal(goal());
      expect((await database.financeGoalDao.findById('goal-1'))!.savedMinor, 0);
    });

    test('deleted rows can be restored, and only then changed', () async {
      final dao = database.financeGoalDao;
      await dao.insertGoal(goal());
      await dao.softDeleteGoal('goal-1', deletedAt: at);
      expect(await dao.getActiveGoals(), isEmpty);
      expect(await dao.getDeletedGoals(), hasLength(1));
      const change = FinanceGoalsCompanion(savedMinor: Value(5));
      expect(await dao.updateGoal('goal-1', change), 0);

      expect(await dao.restoreGoal('goal-1', updatedAt: at), 1);
      expect(await dao.updateGoal('goal-1', change), 1);
      expect((await dao.getActiveGoals()).single.savedMinor, 5);
    });
  });
}
