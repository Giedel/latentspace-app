import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/request_words.dart';

void main() {
  test('a request that starts with changing or deleting is recognised', () {
    for (final (text, action) in [
      ('Move my dentist appointment to 4 pm', DomainAction.change),
      ('Mark pay rent as done', DomainAction.change),
      ('Can you please rename my Trip ideas note?', DomainAction.change),
      ('I want to change my lunch expense to 150', DomainAction.change),
      ('Cancel my team meeting', DomainAction.delete),
      ('Remove water the plants from my to-dos', DomainAction.delete),
      ('Delete it', DomainAction.delete),
    ]) {
      expect(RequestWords.actionIn(text), action, reason: text);
    }
  });

  test('anything less clear is left to the model', () {
    for (final text in [
      'Add a note',
      'Remind me to cancel my subscription at 8',
      'Cancel that and add a note instead',
      'Change of plans, what is on tomorrow?',
      'Update me on my schedule',
      'Mark my calendar for Friday at 3 pm',
      'What did I delete?',
      'Did I move the meeting?',
    ]) {
      expect(RequestWords.actionIn(text), isNull, reason: text);
    }
  });

  test('opening a page is recognised only when a page is all it names', () {
    for (final text in [
      'Open my finances page',
      'Please open settings.',
      'Go to the planner',
      'Take me to task history',
      'Show me the library page',
    ]) {
      expect(RequestWords.opensPage(text), isTrue, reason: text);
    }
    for (final text in [
      'Open my Groceries note',
      'Show me my finances',
      'Open the planner and add a to-do',
    ]) {
      expect(RequestWords.opensPage(text), isFalse, reason: text);
    }
  });

  test('only words without a name point back', () {
    for (final text in ['it', 'That one', 'the note', 'this event']) {
      expect(RequestWords.pointsBack(text), isTrue, reason: text);
    }
    for (final text in ['Groceries', 'that coffee', 'the dentist event', '']) {
      expect(RequestWords.pointsBack(text), isFalse, reason: text);
    }
  });
}
