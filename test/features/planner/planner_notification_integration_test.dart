import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/planner/models/planner_item.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/notifications/fake_notification_gateway.dart';
import '../../core/notifications/notification_service_test_context.dart';
import 'agenda_view_override.dart';

/// A notification service whose platform updates always fail.
///
/// Used to prove that a broken notification stack never breaks a Planner
/// action that already succeeded.
class _ThrowingNotificationService extends ReminderNotificationService {
  _ThrowingNotificationService()
    : super(
        gateway: FakeNotificationGateway(),
        reminders: database.reminderDao,
        events: database.scheduleEventDao,
        todos: database.todoItemDao,
      );

  @override
  Future<ReminderAlert> handleReminderChanged(
    String reminderId, {
    bool userInitiated = false,
  }) async {
    throw StateError('notification platform unavailable');
  }

  @override
  Future<void> reconcile() async {
    throw StateError('notification platform unavailable');
  }
}

void main() {
  setUp(setUpNotificationService);
  tearDown(() async {
    await database.close();
  });

  ProviderContainer createContainer({ReminderNotificationService? service}) {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        schedulingServiceProvider.overrideWithValue(scheduling),
        reminderNotificationServiceProvider.overrideWithValue(
          service ?? notifications,
        ),
        plannerClockProvider.overrideWithValue(() => now),
        opensAgendaView,
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  PlannerController controllerOf(ProviderContainer container) =>
      container.read(plannerControllerProvider);

  PlannerDraft reminderDraft({
    String? id,
    String title = 'Call mom',
    DateTime? at,
  }) => PlannerDraft(
    kind: UpcomingKind.reminder,
    id: id,
    title: title,
    at: at ?? futureTrigger,
  );

  PlannerEntry entry(UpcomingKind kind, String id, String title) =>
      PlannerEntry(
        key: '${kind.name}:$id',
        kind: kind,
        sourceId: id,
        title: title,
      );

  group('reminder mutations', () {
    test('schedules a reminder created in the Planner immediately', () async {
      await notifications.initialize();
      final container = createContainer();

      await controllerOf(container).save(reminderDraft());

      final reminder =
          (await database.reminderDao.getPendingReminders()).single;
      expect(
        gateway.scheduled.keys.single,
        ReminderNotificationService.notificationIdFor(reminder.id),
      );
      final sent = gateway.scheduled.values.single;
      expect(sent.reminderId, reminder.id);
      expect(sent.title, 'Call mom');
      expect(sent.triggerAt, reminder.triggerAt);
    });

    test('reschedules a reminder edited in the Planner', () async {
      await notifications.initialize();
      final reminder = await scheduling.createReminder(
        title: 'Call mom',
        triggerAt: futureTrigger,
      );
      await notifications.handleReminderChanged(reminder.id);
      final notificationId = ReminderNotificationService.notificationIdFor(
        reminder.id,
      );
      final later = futureTrigger.add(const Duration(hours: 2));
      final container = createContainer();

      await controllerOf(container)
          .save(reminderDraft(id: reminder.id, title: 'Call dad', at: later));

      expect(gateway.scheduled.keys, [notificationId]);
      final sent = gateway.scheduled.values.single;
      expect(sent.title, 'Call dad');
      expect(sent.triggerAt, later);
    });

    test(
      'cancels the notification of a reminder deleted in the Planner',
      () async {
        await notifications.initialize();
        final reminder = await scheduling.createReminder(
          title: 'Call mom',
          triggerAt: futureTrigger,
        );
        await notifications.handleReminderChanged(reminder.id);
        final notificationId = ReminderNotificationService.notificationIdFor(
          reminder.id,
        );
        final container = createContainer();

        await controllerOf(container)
            .delete(entry(UpcomingKind.reminder, reminder.id, 'Call mom'));

        expect(gateway.scheduled, isEmpty);
        expect(gateway.cancelled, contains(notificationId));
      },
    );
  });

  group('parent mutations reconcile', () {
    Future<String> scheduleLinkedReminder({
      String? eventId,
      String? todoId,
    }) async {
      final reminder = await scheduling.createReminder(
        triggerAt: futureTrigger,
        eventId: eventId,
        todoId: todoId,
      );
      await notifications.handleReminderChanged(reminder.id);
      expect(gateway.scheduled, isNotEmpty);
      return reminder.id;
    }

    test('after an event with a linked reminder is deleted', () async {
      await notifications.initialize();
      final event = await scheduling.createEvent(
        title: 'Dentist',
        startAt: futureTrigger,
        endAt: futureTrigger.add(const Duration(hours: 1)),
      );
      await scheduleLinkedReminder(eventId: event.id);
      final container = createContainer();

      await controllerOf(container)
          .delete(entry(UpcomingKind.event, event.id, 'Dentist'));

      expect(gateway.scheduled, isEmpty);
    });

    test('after a to-do with a linked reminder is deleted', () async {
      await notifications.initialize();
      final todo = await scheduling.createTodo(title: 'Old task');
      await scheduleLinkedReminder(todoId: todo.id);
      final container = createContainer();

      await controllerOf(container)
          .delete(entry(UpcomingKind.todo, todo.id, 'Old task'));

      expect(gateway.scheduled, isEmpty);
    });

    test('after a to-do with a linked reminder is completed', () async {
      await notifications.initialize();
      final todo = await scheduling.createTodo(title: 'Water plants');
      await scheduleLinkedReminder(todoId: todo.id);
      final container = createContainer();

      await controllerOf(container).completeTodo(todo.id);

      expect(gateway.scheduled, isEmpty);
    });

    test('after an event with a linked reminder is edited', () async {
      await notifications.initialize();
      final event = await scheduling.createEvent(
        title: 'Dentist',
        startAt: futureTrigger,
        endAt: futureTrigger.add(const Duration(hours: 1)),
      );
      await scheduleLinkedReminder(eventId: event.id);
      final container = createContainer();

      await controllerOf(container).save(
        PlannerDraft(
          kind: UpcomingKind.event,
          id: event.id,
          title: 'Doctor',
          at: futureTrigger,
          endAt: futureTrigger.add(const Duration(hours: 1)),
        ),
      );

      expect(gateway.scheduled.values.single.title, 'Doctor');
    });

    test('after a to-do with a linked reminder is edited', () async {
      await notifications.initialize();
      final todo = await scheduling.createTodo(title: 'Old task');
      await scheduleLinkedReminder(todoId: todo.id);
      final container = createContainer();

      await controllerOf(container).save(
        PlannerDraft(
          kind: UpcomingKind.todo,
          id: todo.id,
          title: 'New task',
          at: futureTrigger,
        ),
      );

      expect(gateway.scheduled.values.single.title, 'New task');
    });
  });

  group('notification failures stay contained', () {
    test('a failing schedule keeps the saved reminder', () async {
      await notifications.initialize();
      gateway.scheduleError = StateError('platform down');
      final container = createContainer();

      await controllerOf(container).save(reminderDraft());

      expect(await database.reminderDao.getPendingReminders(), hasLength(1));
      expect(gateway.scheduled, isEmpty);
    });

    test('a failing reconcile keeps the deleted to-do', () async {
      final todo = await scheduling.createTodo(title: 'Old task');
      final container = createContainer(
        service: _ThrowingNotificationService(),
      );

      await controllerOf(container)
          .delete(entry(UpcomingKind.todo, todo.id, 'Old task'));

      expect(await database.todoItemDao.getActiveTodos(), isEmpty);
    });
  });

  testWidgets('a failing notification service does not break the save flow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(520, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Same instant as [now], but in the local zone the sheet's default
    // "next hour" is computed in.
    final plannerNow = now.toLocal();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          schedulingServiceProvider.overrideWithValue(scheduling),
          reminderNotificationServiceProvider.overrideWithValue(
            _ThrowingNotificationService(),
          ),
          plannerClockProvider.overrideWithValue(() => plannerNow),
          opensAgendaView,
        ],
        child: MaterialApp(home: Scaffold(body: PlannerPage())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('planner-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planner-type-reminder')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('planner-title-field')),
      'Call mom',
    );
    await tester.tap(find.byKey(const ValueKey('planner-save')));
    await tester.pumpAndSettle();

    expect(await database.reminderDao.getPendingReminders(), hasLength(1));
    expect(find.text('Call mom'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}
