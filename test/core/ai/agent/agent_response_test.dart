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

    test('extracts balanced JSON surrounded by short prose', () {
      const raw = '''Here is my understanding:
{"understanding": "Check {notes}", "proposed_actions": ["Read notes.txt"]}
Please confirm.''';

      final proposal = AgentResponseParser.parseUnderstanding(raw);
      expect(proposal.understanding, 'Check {notes}');
      expect(proposal.proposedActions, ['Read notes.txt']);
    });

    test('rejects missing proposed_actions and malformed JSON', () {
      expect(
        () => AgentResponseParser.parseUnderstanding(
          '{"understanding": "Do something", "proposed_actions": []}',
        ),
        throwsA(isA<AgentResponseParseException>()),
      );
      expect(
        () => AgentResponseParser.parseUnderstanding('{malformed json'),
        throwsA(isA<AgentResponseParseException>()),
      );
      expect(
        () => AgentResponseParser.parseUnderstanding(
          '{"proposed_actions": ["Step 1"]}',
        ),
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

    test(
      'parses fenced and prose-wrapped step responses with braces in strings',
      () {
        const raw = '''Sure, here is the final answer:
```json
{"type": "final_answer", "answer": "Use {braces} safely."}
```
Done.''';

        final parsed = AgentResponseParser.parseStep(raw);
        expect(parsed, isA<FinalAnswerResponse>());
        expect((parsed as FinalAnswerResponse).answer, 'Use {braces} safely.');
      },
    );

    test('rejects unknown type, missing required fields, and invalid JSON', () {
      expect(
        () => AgentResponseParser.parseStep('{"type": "unknown"}'),
        throwsA(isA<AgentResponseParseException>()),
      );
      expect(
        () => AgentResponseParser.parseStep(
          '{"type": "tool_call", "tool": "read_file"}',
        ),
        throwsA(isA<AgentResponseParseException>()),
      );
      expect(
        () => AgentResponseParser.parseStep(
          '{"type": "tool_call", "arguments": {"path": "a.txt"}}',
        ),
        throwsA(isA<AgentResponseParseException>()),
      );
      expect(
        () => AgentResponseParser.parseStep(
          '{"type": "final_answer", "answer": "   "}',
        ),
        throwsA(isA<AgentResponseParseException>()),
      );
      expect(
        () => AgentResponseParser.parseStep('not json'),
        throwsA(isA<AgentResponseParseException>()),
      );
    });

    test(
      'parses optional allowed_tools and rejects malformed allowed_tools',
      () {
        final withoutTools = AgentResponseParser.parseUnderstanding(
          '{"understanding":"Read","proposed_actions":["Read file"]}',
        );
        expect(withoutTools.allowedTools, isEmpty);

        final withTools = AgentResponseParser.parseUnderstanding(
          '{"understanding":"Edit","proposed_actions":["Edit file"],'
          '"allowed_tools":[" read_file ","edit_file","read_file"]}',
        );
        expect(withTools.allowedTools, ['read_file', 'edit_file']);

        expect(
          () => AgentResponseParser.parseUnderstanding(
            '{"understanding":"Edit","proposed_actions":["Edit file"],'
            '"allowed_tools":"edit_file"}',
          ),
          throwsA(isA<AgentResponseParseException>()),
        );
        expect(
          () => AgentResponseParser.parseUnderstanding(
            '{"understanding":"Edit","proposed_actions":["Edit file"],'
            '"allowed_tools":[""]}',
          ),
          throwsA(isA<AgentResponseParseException>()),
        );
      },
    );
  });
}
