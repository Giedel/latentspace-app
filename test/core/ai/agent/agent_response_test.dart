import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';

void main() {
  group('AgentResponseParser.parseUnderstanding', () {
    test('parses valid understanding JSON', () {
      const raw = '''
      {
        "understanding": "Read notes.txt and summarize it.",
        "proposed_actions": ["Read notes.txt", "Provide a summary"]
      }
      ''';

      final proposal = AgentResponseParser.parseUnderstanding(raw);
      expect(proposal.understanding, 'Read notes.txt and summarize it.');
      expect(proposal.proposedActions, ['Read notes.txt', 'Provide a summary']);
    });

    test('parses fenced JSON understanding response', () {
      const raw = '''```json
{"understanding": "List files", "proposed_actions": ["Search workspace"]}
```''';

      final proposal = AgentResponseParser.parseUnderstanding(raw);
      expect(proposal.understanding, 'List files');
      expect(proposal.proposedActions, ['Search workspace']);
    });

    test('rejects missing proposed_actions', () {
      const raw = '{"understanding": "Do something", "proposed_actions": []}';

      expect(
        () => AgentResponseParser.parseUnderstanding(raw),
        throwsA(isA<AgentResponseParseException>()),
      );
    });
  });

  group('AgentResponseParser.parseStep', () {
    test('parses tool_call response', () {
      const raw = '''
      {
        "type": "tool_call",
        "tool": "read_file",
        "arguments": {"path": "notes.txt"}
      }
      ''';

      final parsed = AgentResponseParser.parseStep(raw);
      expect(parsed, isA<ToolCallResponse>());
      final call = parsed as ToolCallResponse;
      expect(call.toolName, 'read_file');
      expect(call.arguments, {'path': 'notes.txt'});
    });

    test('parses final_answer response', () {
      const raw = '{"type": "final_answer", "answer": "All done."}';

      final parsed = AgentResponseParser.parseStep(raw);
      expect(parsed, isA<FinalAnswerResponse>());
      expect((parsed as FinalAnswerResponse).answer, 'All done.');
    });

    test('rejects unknown type and invalid JSON', () {
      expect(
        () => AgentResponseParser.parseStep('{"type": "unknown"}'),
        throwsA(isA<AgentResponseParseException>()),
      );
      expect(
        () => AgentResponseParser.parseStep('not json'),
        throwsA(isA<AgentResponseParseException>()),
      );
    });
  });
}
