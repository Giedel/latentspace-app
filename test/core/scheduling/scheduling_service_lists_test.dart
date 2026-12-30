import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/scheduling_errors.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';

import 'scheduling_service_test_context.dart';

void main() {
  setUp(setUpSchedulingService);
  tearDown(() => database.close());

  Matcher fails<T>() => throwsA(isA<T>());

  test('lists have trimmed names and are sorted by them', () async {
    await service.createList('  work ');
    await service.createList('Groceries');
    final lists = await service.listTodoLists();
    expect([for (final list in lists) list.name], ['Groceries', 'work']);
  });

  test('a name is used once, whatever its case', () async {
    final work = await service.createList('Work');
    final home = await service.createList('Home');
    await expectLater(
      service.createList('WORK'),
      fails<ListNameTakenException>(),
    );
    await expectLater(
      service.renameList(home.id, 'work'),
      fails<ListNameTakenException>(),
    );
    expect((await service.renameList(work.id, 'WORK')).name, 'WORK');
    expect((await service.findListByName(' work '))?.id, work.id);
  });

  test('refuses blank and too long names', () async {
    for (final name in [
      '  ',
      'x' * (SchedulingService.maxListNameLength + 1),
    ]) {
      await expectLater(
        service.createList(name),
        fails<SchedulingValidationException>(),
      );
    }
    expect(await service.listTodoLists(), isEmpty);
  });

  test('a to-do can be in a list, move and leave', () async {
    final work = await service.createList('Work');
    final home = await service.createList('Home');
    final todo = await service.createTodo(title: 'Call', listId: work.id);
    expect(todo.listId, work.id);

    expect(
      (await service.updateTodo(todo.id, listId: home.id)).listId,
      home.id,
    );
    expect(
      (await service.updateTodo(todo.id, title: 'Ring')).listId,
      home.id,
      reason: 'other changes keep the list',
    );
    expect((await service.updateTodo(todo.id, clearList: true)).listId, isNull);
    await expectLater(
      service.updateTodo(todo.id, listId: work.id, clearList: true),
      fails<SchedulingValidationException>(),
    );
  });

  test('a to-do cannot go into a missing or deleted list', () async {
    final work = await service.createList('Work');
    await service.deleteList(work.id);
    for (final id in [work.id, 'missing']) {
      await expectLater(
        service.createTodo(title: 'Call', listId: id),
        fails<SchedulingValidationException>(),
      );
    }
    expect(await service.listOpenTodos(), isEmpty);
  });

  test('deleting a list keeps its to-dos, and restoring regroups', () async {
    final work = await service.createList('Work');
    final todo = await service.createTodo(title: 'Call', listId: work.id);

    await service.deleteList(work.id);
    expect(await service.listTodoLists(), isEmpty);
    expect((await service.listOpenTodos()).single.id, todo.id);

    await service.restoreList(work.id);
    expect((await service.listTodoLists()).single.id, work.id);
    expect((await service.getTodo(todo.id))!.listId, work.id);
  });

  test('a list cannot come back while another has its name', () async {
    final old = await service.createList('Work');
    await service.deleteList(old.id);
    await service.createList('work');
    await expectLater(
      service.restoreList(old.id),
      fails<ListNameTakenException>(),
    );
  });

  test('only a deleted list can be erased, and its to-dos stay', () async {
    final work = await service.createList('Work');
    final todo = await service.createTodo(title: 'Call', listId: work.id);
    await expectLater(
      service.eraseList(work.id),
      fails<SchedulingValidationException>(),
    );
    await service.deleteList(work.id);
    await service.eraseList(work.id);
    expect((await service.getTodo(todo.id))!.listId, isNull);
  });

  test('is found by the words someone uses', () async {
    final list = await service.createList('Groceries');
    await service.createList('Work');
    final found = await service.findLists('my groceries list');
    expect(found.isCertain, isTrue);
    expect(found.items.single.id, list.id);
  });
}
