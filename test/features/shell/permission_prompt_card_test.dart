import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/features/shell/widgets/permission_prompt_card.dart';
import 'package:material_ui/material_ui.dart';

ToolPermissionRequest _request({String risk = ToolRisk.destructive}) {
  return ToolPermissionRequest(
    taskId: 'task-1',
    toolCallId: 'call-1',
    toolName: 'create_file',
    risk: risk,
    arguments: const {'path': 'a.txt'},
    reason: 'Approval required for $risk tools',
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required String? permissionMode,
  String risk = ToolRisk.destructive,
  ValueChanged<ToolPermissionGrant>? onResolve,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PermissionPromptCard(
          request: _request(risk: risk),
          permissionMode: permissionMode,
          onResolve: onResolve ?? (_) {},
        ),
      ),
    ),
  );
}

void main() {
  group('PermissionPromptCard', () {
    testWidgets('Ask every time hides Allow for task but keeps Deny and Allow '
        'once', (tester) async {
      await _pump(
        tester,
        permissionMode: PermissionPromptMode.askEveryTime,
        risk: ToolRisk.safe,
      );

      expect(find.text('Allow for task'), findsNothing);
      expect(find.text('Allow once'), findsOneWidget);
      expect(find.text('Deny'), findsOneWidget);
    });

    testWidgets('Ask for risky actions keeps Allow for task for destructive '
        'tools', (tester) async {
      await _pump(
        tester,
        permissionMode: PermissionPromptMode.askDestructive,
        risk: ToolRisk.destructive,
      );

      expect(find.text('Allow for task'), findsOneWidget);
    });

    testWidgets('sensitive and external tools never offer Allow for task', (
      tester,
    ) async {
      for (final risk in [ToolRisk.sensitive, ToolRisk.external]) {
        await _pump(
          tester,
          permissionMode: PermissionPromptMode.askDestructive,
          risk: risk,
        );

        expect(
          find.text('Allow for task'),
          findsNothing,
          reason: '$risk must stay per-call',
        );
      }
    });

    testWidgets('Auto mode leaves the existing options intact', (tester) async {
      await _pump(
        tester,
        permissionMode: PermissionPromptMode.neverAsk,
        risk: ToolRisk.destructive,
      );

      expect(find.text('Allow for task'), findsOneWidget);
    });

    testWidgets('a loading or unknown mode hides Allow for task', (
      tester,
    ) async {
      await _pump(tester, permissionMode: null, risk: ToolRisk.destructive);

      expect(find.text('Allow for task'), findsNothing);
      expect(find.text('Allow once'), findsOneWidget);
      expect(find.text('Deny'), findsOneWidget);
    });

    testWidgets('resolves the grant the user chose', (tester) async {
      final resolved = <ToolPermissionGrant>[];
      await _pump(
        tester,
        permissionMode: PermissionPromptMode.askDestructive,
        onResolve: resolved.add,
      );

      await tester.tap(find.text('Allow for task'));
      await tester.tap(find.text('Allow once'));
      await tester.tap(find.text('Deny'));

      expect(resolved, [
        ToolPermissionGrant.allowForTask,
        ToolPermissionGrant.allowOnce,
        ToolPermissionGrant.deny,
      ]);
    });
  });
}
