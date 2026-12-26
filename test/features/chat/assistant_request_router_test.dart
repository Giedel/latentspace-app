import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/chat/services/assistant_intent.dart';
import 'package:latentspace/features/chat/services/assistant_intent_router.dart';

void main() {
  test('semantic intent categories are distinct routing inputs', () {
    expect(AssistantIntentCategory.conversation.name, 'conversation');
    expect(AssistantIntentCategory.information.name, 'information');
    expect(AssistantIntentCategory.action.name, 'action');
    expect(AssistantIntentCategory.ambiguous.name, 'ambiguous');
    expect(AssistantIntentCategory.mixed.name, 'mixed');
  });

  test('unsafe parser fallback stays on normal chat', () {
    final intent = AssistantIntentRouter.safeFallback();
    expect(intent.category, AssistantIntentCategory.conversation);
    expect(intent.clarificationNeeded, isTrue);
    expect(intent.executionAuthorized, isFalse);
  });
}
