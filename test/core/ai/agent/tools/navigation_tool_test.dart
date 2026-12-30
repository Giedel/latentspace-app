import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/navigation/open_app_destination_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/navigation/app_navigation_gateway.dart';

import '../../../../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late ProviderContainer container;
  late AppNavigationGateway gateway;
  late OpenAppDestinationTool tool;

  setUp(() {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    gateway = AppNavigationGateway();
    tool = OpenAppDestinationTool(
      gateway,
      container.read(agentTaskRepositoryProvider),
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('opens primary destinations through the shell callback', () async {
    ApplicationDestinationId? selected;
    gateway.configure(
      onPrimarySelected: (destination) => selected = destination,
      routeBuilder: (_, _) => throw StateError('No pushed route needed'),
    );

    final result = await tool.execute(const ToolContext(), {
      'destination': 'calendar',
    });

    expect(selected, ApplicationDestinationId.calendar);
    expect(result.data['opened'], isTrue);
    expect(result.data['destination'], 'calendar');
    expect(gateway.currentView.destination, ApplicationDestinationId.calendar);
  });

  test('opens the renamed pages by their former names too', () async {
    final opened = <ApplicationDestinationId>[];
    gateway.configure(
      onPrimarySelected: opened.add,
      routeBuilder: (_, _) => throw StateError('No pushed route needed'),
    );
    final properties = tool.parameterSchema['properties']! as Map;
    final names = (properties['destination'] as Map)['enum'];
    for (final (former, current) in [
      ('planner', 'calendar'),
      ('library', 'notes'),
    ]) {
      expect(names, contains(former));
      final result = await tool.execute(const ToolContext(), {
        'destination': former,
      });
      expect(result.data['destination'], current);
    }
    expect(opened, [
      ApplicationDestinationId.calendar,
      ApplicationDestinationId.notes,
    ]);
  });

  test('rejects unknown destinations and misplaced task ids', () async {
    gateway.configure(
      onPrimarySelected: (_) {},
      routeBuilder: (_, _) => throw StateError('unused'),
    );
    await expectLater(
      tool.execute(const ToolContext(), {'destination': 'projects'}),
      throwsA(isA<ToolValidationException>()),
    );
    await expectLater(
      tool.execute(const ToolContext(), {
        'destination': 'notes',
        'task_id': 'task-1',
      }),
      throwsA(isA<ToolValidationException>()),
    );
  });

  test('Task Detail requires an existing task id', () async {
    gateway.configure(
      onPrimarySelected: (_) {},
      routeBuilder: (_, _) => throw StateError('unused'),
    );
    await expectLater(
      tool.execute(const ToolContext(), {'destination': 'task_detail'}),
      throwsA(isA<ToolValidationException>()),
    );
    await expectLater(
      tool.execute(const ToolContext(), {
        'destination': 'task_detail',
        'task_id': 'missing-task',
      }),
      throwsA(isA<ToolValidationException>()),
    );

    await container
        .read(agentTaskRepositoryProvider)
        .create(userRequest: 'Test task', id: 'task-1');
    // With an existing task but no mounted navigator the gateway fails
    // safely instead of pretending navigation happened.
    await expectLater(
      tool.execute(const ToolContext(), {
        'destination': 'task_detail',
        'task_id': 'task-1',
      }),
      throwsA(isA<ToolExecutionException>()),
    );
  });

  test('reports unavailable instead of pretending when UI is absent', () async {
    gateway.configure(
      onPrimarySelected: (_) {},
      routeBuilder: (_, _) => throw StateError('no navigator'),
    );
    await expectLater(
      tool.execute(const ToolContext(), {'destination': 'settings'}),
      throwsA(isA<ToolExecutionException>()),
    );
  });

  test('contract stays narrow and safe', () {
    expect(tool.name, 'open_app_destination');
    expect(tool.risk, 'safe');
    expect(tool.parameterSchema['additionalProperties'], isFalse);
    final destinationSchema =
        (tool.parameterSchema['properties'] as Map)['destination'] as Map;
    expect(destinationSchema['enum'], contains('task_detail'));
    expect(destinationSchema['enum'], isNot(contains('projects')));
    expect(destinationSchema['enum'], isNot(contains('runtime_test')));
  });
}
