import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/features/shell/widgets/permission_prompt_card.dart';
import 'package:latentspace/shared/permission_prompt_text.dart';
import 'package:material_ui/material_ui.dart';

ToolPermissionRequest _request(
  String tool, {
  String risk = ToolRisk.destructive,
  Map<String, Object?> arguments = const {},
  String? target,
}) => ToolPermissionRequest(
  taskId: 'task-1',
  toolCallId: 'call-1',
  toolName: tool,
  risk: risk,
  arguments: arguments,
  reason: 'Approval required for $risk tools',
  target: target,
);

void main() {
  Future<List<ToolPermissionGrant>> pump(
    WidgetTester tester,
    ToolPermissionRequest request,
  ) async {
    final resolved = <ToolPermissionGrant>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PermissionPromptCard(request: request, onResolve: resolved.add),
        ),
      ),
    );
    return resolved;
  }

  testWidgets('internet access shows the search and can cover the request', (
    tester,
  ) async {
    final resolved = await pump(
      tester,
      _request(
        'web_search',
        risk: ToolRisk.external,
        arguments: {'query': 'weather in Manila'},
      ),
    );
    expect(find.text('Allow LatentSpace to search the internet?'), findsOne);
    expect(find.text('Searching for: weather in Manila'), findsOne);
    await tester.tap(find.text('Allow for this request'));
    await tester.tap(find.text('Allow once'));
    await tester.tap(find.text("Don't allow"));
    expect(resolved, [
      ToolPermissionGrant.allowForTask,
      ToolPermissionGrant.allowOnce,
      ToolPermissionGrant.deny,
    ]);
  });

  testWidgets('deleting names the item and is asked each time', (tester) async {
    await pump(tester, _request('delete_event', target: 'Dentist, 3 PM'));
    expect(find.text('Delete "Dentist, 3 PM"?'), findsOne);
    expect(find.text('Allow for this request'), findsNothing);
  });

  test('a replaced file is called that, and long text is cut', () {
    final prompt = describePermissionRequest(
      _request('create_file', arguments: {'path': 'a.txt', 'overwrite': true}),
    );
    expect(
      prompt.question,
      'Allow LatentSpace to replace a file on your phone?',
    );
    expect(prompt.detail, 'a.txt');
    final long = describePermissionRequest(
      _request('delete_note', target: 'x' * 5000),
    );
    expect(long.question.length, lessThan(220));
  });

  test('no prompt shows a tool name or a technical reason', () {
    for (final tool in [
      'web_search', 'read_webpage', 'create_file', 'edit_file', //
      'organize_files', 'delete_event', 'delete_todo', 'delete_reminder',
      'delete_note', 'delete_memory', 'delete_transaction', 'delete_category',
      'delete_budget', 'some_future_tool',
    ]) {
      final prompt = describePermissionRequest(_request(tool));
      final text = '${prompt.question} ${prompt.detail}';
      expect(text, isNot(contains('_')), reason: tool);
      expect(text, isNot(contains('Approval required')), reason: tool);
    }
  });
}
