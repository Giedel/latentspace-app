import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/chat/services/assistant_request_router.dart';

void main() {
  group('AssistantRequestRouter', () {
    test('keeps ordinary questions and conceptual queries in normal chat', () {
      const chatMessages = [
        'Hello assistant',
        'What is photosynthesis?',
        'Explain how budgeting works.',
        'What is the difference between RAM and storage?',
        'Define compound interest',
        'How do reminders work?',
        'Take care of my schedule.',
        '',
        '   ',
      ];
      for (final message in chatMessages) {
        expect(
          AssistantRequestRouter.shouldStartAgentTask(message),
          isFalse,
          reason: 'Expected normal chat for: "$message"',
        );
      }
    });

    test('routes actionable domain requests to Agent Task flow', () {
      const agentMessages = [
        'Create a note about my meeting.',
        'Find all my notes about work.',
        'Remind me tomorrow to pay my bills.',
        'Add this event to my calendar.',
        'What appointments do I have tomorrow?',
        'Help me plan my week.',
        'Research the best phones available.',
        'Read https://example.com/article',
        'Check my spending this month.',
        'Explain my spending this month and tell me where I can save money.',
        'Remember that I prefer simple explanations.',
        'What do you remember about my preferences?',
      ];
      for (final message in agentMessages) {
        expect(
          AssistantRequestRouter.shouldStartAgentTask(message),
          isTrue,
          reason: 'Expected Agent Task routing for: "$message"',
        );
      }
    });

    test('routes referential follow-ups only when recent agent context exists', () {
      expect(
        AssistantRequestRouter.shouldStartAgentTask(
          'Move the first one to Friday.',
          hasRecentAgentContext: false,
        ),
        isFalse,
      );
      expect(
        AssistantRequestRouter.shouldStartAgentTask(
          'Move the first one to Friday.',
          hasRecentAgentContext: true,
        ),
        isTrue,
      );
      expect(
        AssistantRequestRouter.shouldStartAgentTask(
          'Delete it.',
          hasRecentAgentContext: true,
        ),
        isTrue,
      );
    });
  });
}
