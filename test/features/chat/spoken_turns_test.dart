import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/chat/services/spoken_turns.dart';

void main() {
  const spoken = 'Your ferry leaves at nine forty from the main harbour.';

  test('the voice of the assistant does not interrupt it', () {
    for (final echo in [
      'your ferry leaves at nine',
      'nine forty from the main harbour',
      // One misheard word.
      'your fairy leaves at nine forty',
      'the',
    ]) {
      expect(SpokenTurns.interrupts(echo, spoken: spoken), isFalse);
    }
  });

  test('the user interrupts it', () {
    for (final words in [
      'what about tomorrow',
      'Stop!',
      'hold on',
      'your ferry leaves at nine wait which day',
    ]) {
      expect(SpokenTurns.interrupts(words, spoken: spoken), isTrue);
    }
  });

  test('keeps only the words of the user', () {
    String after(String heard, {bool isSpeaking = true}) =>
        SpokenTurns.withoutEcho(heard, spoken: spoken, isSpeaking: isSpeaking);

    expect(
      after('leaves at nine forty what about Tuesday?'),
      'what about Tuesday?',
    );
    expect(after('ferry leaves at nine'), isEmpty);
    expect(after('What about Tuesday?'), 'What about Tuesday?');
    // An answer may repeat words of the question.
    expect(after('the main harbour', isSpeaking: false), 'the main harbour');
  });

  test('asking for silence is not a message', () {
    expect(SpokenTurns.isStop('Okay, stop.'), isTrue);
    expect(SpokenTurns.isStop('Stop the reminder'), isFalse);
  });

  group('sentences', () {
    test('are read as soon as they are complete, and once', () {
      final cutter = SentenceCutter();
      expect(cutter.take('It is 9.30', isComplete: false), isEmpty);
      expect(cutter.take('It is 9.30 now. The', isComplete: false), [
        'It is 9.30 now.',
      ]);
      // The saved text can lag behind.
      expect(cutter.take('It is', isComplete: false), isEmpty);
      expect(cutter.take('It is 9.30 now. The ferry left', isComplete: true), [
        'The ferry left',
      ]);
      expect(
        cutter.take('It is 9.30 now. The ferry left', isComplete: true),
        isEmpty,
      );
    });

    test('of a result that replaces the announcement are all read', () {
      final cutter = SentenceCutter()..take("I'll check. ", isComplete: false);
      expect(cutter.take('You have one event.', isComplete: true), [
        'You have one event.',
      ]);
    });
  });

  test('leaves out Markdown signs', () {
    expect(
      plainForSpeech('# Plan\n- **Milk**\n- `eggs`\nSee [this](https://a.b).'),
      'Plan\nMilk\neggs\nSee this.',
    );
    expect(plainForSpeech('5 * 3 and snake_case'), '5 * 3 and snake_case');
  });
}
