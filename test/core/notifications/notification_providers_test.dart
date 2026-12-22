import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../helpers/test_database.dart';
import 'fake_notification_gateway.dart';

void main() {
  late AppDatabase database;
  late ProviderContainer container;
  late FakeNotificationGateway gateway;
  late ReminderNotificationService notifications;

  setUpAll(tzdata.initializeTimeZones);

  setUp(() async {
    database = createTestDatabase();
    gateway = FakeNotificationGateway();
    notifications = ReminderNotificationService(
      gateway: gateway,
      reminders: database.reminderDao,
      events: database.scheduleEventDao,
      todos: database.todoItemDao,
    );
    await notifications.initialize();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        reminderNotificationServiceProvider.overrideWithValue(notifications),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  test('the notification service provider is exposed', () {
    expect(
      container.read(reminderNotificationServiceProvider),
      same(notifications),
    );
  });

  test('the scheduling tools notify through the provider', () async {
    await ToolExecutor(registry: container.read(toolRegistryProvider)).execute(
      toolName: 'create_reminder',
      arguments: {
        'title': 'Call mom',
        'trigger_at': DateTime.now()
            .add(const Duration(hours: 1))
            .toIso8601String(),
      },
      context: const ToolContext(),
      approvalState: ApprovalState.approved,
    );

    expect(gateway.scheduled, hasLength(1));
  });
}
