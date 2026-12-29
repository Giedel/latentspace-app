import 'dart:math';

/// Decides who is talking in a voice conversation.
///
/// The microphone stays open while the assistant talks, so it can also pick up
/// the assistant's own voice.
abstract final class SpokenTurns {
  static final _word = RegExp(r"[\p{L}\p{N}]+(?:['’][\p{L}]+)*", unicode: true);

  static const _stopping = {
    'stop',
    'wait',
    'pause',
    'hold on',
    'okay stop',
    'ok stop',
    'be quiet',
    'one moment',
    'stop talking',
  };

  static List<String> _words(String text) => [
    for (final match in _word.allMatches(text.toLowerCase())) match.group(0)!,
  ];

  /// Whether the user only asks for silence.
  static bool isStop(String heard) =>
      _stopping.contains(_words(heard).join(' '));

  /// Whether [heard] is the user, and not [spoken] coming back.
  ///
  /// One new word is not enough, because the recognizer mishears.
  static bool interrupts(String heard, {required String spoken}) {
    if (isStop(heard)) return true;
    final known = _words(spoken).toSet();
    return _words(heard).where((word) => !known.contains(word)).length >= 2;
  }

  /// [heard] without the beginning that is only [spoken] coming back.
  ///
  /// While the assistant talks, three words in the same order are enough. Later
  /// it takes five, because the user may answer with words of the question.
  static String withoutEcho(
    String heard, {
    required String spoken,
    required bool isSpeaking,
  }) {
    final said = _words(spoken);
    final matches = _word.allMatches(heard.toLowerCase()).toList();
    final words = [for (final match in matches) match.group(0)!];
    var longest = 0;
    for (var start = 0; start < said.length; start++) {
      var length = 0;
      while (length < min(words.length, said.length - start) &&
          words[length] == said[start + length]) {
        length++;
      }
      longest = max(longest, length);
    }
    if (longest < (isSpeaking ? 3 : 5)) return heard.trim();
    if (longest == words.length) return '';
    return heard.substring(matches[longest].start).trim();
  }
}

/// Cuts an answer that is still being written into sentences to read.
class SentenceCutter {
  static final _end = RegExp(r'[.!?…:]["”’)*_]*\s+|\n+');

  String _seen = '';
  int _taken = 0;

  /// The complete sentences in [answer] that were not returned before. With
  /// [isComplete], also the rest.
  List<String> take(String answer, {required bool isComplete}) {
    // The saved text can lag behind what was already shown.
    if (_seen.startsWith(answer) && answer.length <= _taken) return const [];
    // An agent's final answer replaces what it announced.
    if (!answer.startsWith(_seen.substring(0, _taken))) _taken = 0;
    _seen = answer;
    final sentences = <String>[];
    for (final end in _end.allMatches(answer, _taken)) {
      sentences.add(answer.substring(_taken, end.end));
      _taken = end.end;
    }
    if (isComplete && _taken < answer.length) {
      sentences.add(answer.substring(_taken));
      _taken = answer.length;
    }
    return [
      for (final sentence in sentences)
        if (sentence.trim().isNotEmpty) sentence.trim(),
    ];
  }
}

/// Removes the Markdown signs that a voice would read out.
String plainForSpeech(String text) => text
    .replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]*\)'),
      (match) => match.group(1)!,
    )
    .replaceAll(
      RegExp(r'^[ \t]*(?:(?:#{1,6}|[-*•>])[ \t]+|```\w*)', multiLine: true),
      '',
    )
    .replaceAll(RegExp(r'\*\*|__|`'), '')
    .trim();
