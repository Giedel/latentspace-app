import 'dart:convert';

import '../runtime/interfaces/inference_turn.dart';

/// Makes the messages of one request fit, without losing what it must keep.
///
/// Results are shortened in steps, see "Keeping what was read" in
/// docs/architecture/AGENT_ENGINE.md: in full, then an excerpt, then only what
/// was read. Every kept word comes from the result itself. What a change did is
/// never removed, and neither is a failure.
class ResultShortening {
  ResultShortening({
    required this.messages,
    required this.freeTokens,
    required this.isChange,
    required this.onShortened,
  });

  /// Changed in place. Shortened messages stay short in later turns, so the
  /// engine can continue the conversation instead of reading it again.
  final List<InferenceMessage> messages;

  /// How many tokens [messages] leave free. Negative when they do not fit.
  final int Function() freeTokens;

  /// Whether the tool with this name changes data.
  final bool Function(String tool) isChange;

  /// Receives the response of a lookup that is no longer there in full.
  final void Function(Map<String, Object?> response) onShortened;

  /// Left free after shortening, so the next result does not shorten it again.
  static const roomForNext = 300;

  /// In characters. A result longer than this does not push out the others.
  static const _largeResult = 4000;
  static const _smallestExcerpt = 300;
  static const _largestExcerpt = 12000;

  /// The results shortened now, with what they were before.
  final _originals = <_Place, InferenceToolResult>{};

  /// Returns whether everything fits now.
  bool run() {
    if (freeTokens() >= 0) return true;
    final places = _places();
    if (places.isEmpty) return false;
    final newest = [
      for (final place in places)
        if (place.message == messages.length - 1) place,
    ];
    final older = places.take(places.length - newest.length);
    InferenceToolResult excerpt(InferenceToolResult result) =>
        excerptOf(result, _smallestExcerpt);

    for (final place in older) {
      if (freeTokens() >= roomForNext) break;
      _shorten(place, excerpt);
    }
    void untilItFits(
      Iterable<_Place> places,
      InferenceToolResult Function(InferenceToolResult result) shorter, {
      bool compactChanges = false,
    }) {
      for (final place in places) {
        if (freeTokens() >= 0) return;
        _shorten(place, shorter, compactChanges: compactChanges);
      }
    }

    // The newest result was just asked for, so it is the last to go.
    untilItFits(
      newest.where((place) => _length(_at(place)) > _largeResult),
      excerpt,
    );
    untilItFits(older, referenceOf, compactChanges: true);
    untilItFits(newest, excerpt);
    untilItFits(newest, referenceOf, compactChanges: true);
    if (freeTokens() < 0) return false;
    _grow();
    for (final MapEntry(key: place, value: original) in _originals.entries) {
      if (_at(place).response.containsKey(marker)) {
        onShortened(original.response);
      }
    }
    return true;
  }

  List<_Place> _places() => [
    for (final (index, message) in messages.indexed)
      if (message is InferenceToolResultsMessage)
        for (var i = 0; i < message.results.length; i++)
          (message: index, result: i),
  ];

  /// Gives the excerpts made now as much of their text back as fits.
  void _grow() {
    final excerpts = [
      for (final place in _originals.keys)
        if (_at(place).response[marker] == _excerptNote) place,
    ];
    void show(int length) {
      for (final place in excerpts) {
        _put(place, excerptOf(_originals[place]!, length));
      }
    }

    final needed = freeTokens() >= roomForNext ? roomForNext : 0;
    var low = _smallestExcerpt;
    var high = _largestExcerpt;
    if (excerpts.isEmpty) return;
    while (high - low > 50) {
      final middle = (low + high) ~/ 2;
      show(middle);
      if (freeTokens() >= needed) {
        low = middle;
      } else {
        high = middle;
      }
    }
    show(low);
  }

  void _shorten(
    _Place place,
    InferenceToolResult Function(InferenceToolResult result) shorter, {
    bool compactChanges = false,
  }) {
    final result = _at(place);
    final hasIdInCall = _hasIdInCall(place, result.response['id']);
    _shortenCall(place);
    final next = isChange(result.name)
        ? (compactChanges ? changeIdentity(result) : withoutLongText(result))
        : (compactChanges
              ? referenceOf(result, hasIdInCall: hasIdInCall)
              : shorter(result));
    if (_length(next) >= _length(result)) return;
    _originals.putIfAbsent(place, () => result);
    _put(place, next);
  }

  bool _hasIdInCall(_Place place, Object? id) {
    if (id == null) return false;
    final before = messages[place.message - 1];
    if (before is! InferenceModelMessage ||
        place.result >= before.toolCalls.length) {
      return false;
    }
    return before.toolCalls[place.result].arguments['id'] == id;
  }

  InferenceToolResult _at(_Place place) =>
      (messages[place.message] as InferenceToolResultsMessage)
          .results[place.result];

  void _put(_Place place, InferenceToolResult result) {
    final results = [
      ...(messages[place.message] as InferenceToolResultsMessage).results,
    ];
    results[place.result] = result;
    messages[place.message] = InferenceToolResultsMessage(results);
  }

  /// A long text the model wrote is stored, and its result says how it ended.
  void _shortenCall(_Place place) {
    final before = messages[place.message - 1];
    if (before is! InferenceModelMessage ||
        place.result >= before.toolCalls.length) {
      return;
    }
    final calls = [...before.toolCalls];
    final call = calls[place.result];
    calls[place.result] = InferenceToolCall(
      name: call.name,
      arguments: {
        for (final MapEntry(:key, :value) in call.arguments.entries)
          key: value is String ? _start(value) : value,
      },
    );
    messages[place.message - 1] = InferenceModelMessage(
      text: before.text,
      toolCalls: calls,
    );
  }

  static int _length(InferenceToolResult result) =>
      jsonEncode(result.response).length;

  /// Says that a result is not complete, and how to read the rest.
  static const marker = 'shortened';
  static const _excerptNote = 'Partly shown. Call again for all.';
  static const _referenceNote = 'Removed. Call again to read.';

  /// A text up to this length is always kept whole.
  static const _shortText = 100;

  /// Explains how to read a result or how to go on, and is no data itself.
  static const _explanations = {'untrusted_content_notice', 'parameters'};

  /// [result] with at most about [length] characters of long texts and lists.
  static InferenceToolResult excerptOf(InferenceToolResult result, int length) {
    if (_isFailure(result)) return _failureOnly(result);
    final room = _Room(length);
    final short = _excerptOfMap(result.response, room);
    return InferenceToolResult(
      name: result.name,
      response: {
        ...short..remove(marker),
        if (room.isCut || result.response.containsKey(marker))
          marker: _excerptNote,
      },
    );
  }

  /// What [result] was about, without its content.
  static InferenceToolResult referenceOf(
    InferenceToolResult result, {
    bool hasIdInCall = false,
  }) {
    if (_isFailure(result)) return _failureOnly(result);
    return InferenceToolResult(
      name: result.name,
      response: {
        for (final key in const [
          'status',
          'id',
          'title',
          'name',
          'url',
          'query',
          'part',
          'parts',
          'count',
          'remark',
        ])
          if (key != 'id' || !hasIdInCall)
            if (result.response[key] case final value? when value is! List)
              key: value,
        marker: _referenceNote,
      },
    );
  }

  /// [result] of a change: everything but long texts.
  static InferenceToolResult withoutLongText(InferenceToolResult result) {
    if (_isFailure(result)) return _failureOnly(result);
    return InferenceToolResult(
      name: result.name,
      response: _excerptOfMap(result.response, _Room(0)),
    );
  }

  /// Minimal [result] of a change when space is still tight: keeps status, id,
  /// name/title, and remark, without extra timestamps or flags.
  static InferenceToolResult changeIdentity(InferenceToolResult result) {
    if (_isFailure(result)) return _failureOnly(result);
    return InferenceToolResult(
      name: result.name,
      response: {
        for (final key in const ['status', 'id', 'title', 'name', 'remark'])
          if (result.response[key] case final value? when value is! List)
            key: value,
      },
    );
  }

  static bool _isFailure(InferenceToolResult result) =>
      result.response.containsKey('error');

  /// Without the explanation of the parameters, which served the next turn.
  static InferenceToolResult _failureOnly(InferenceToolResult result) =>
      InferenceToolResult(
        name: result.name,
        response: {...result.response}
          ..removeWhere((key, _) => _explanations.contains(key)),
      );

  static Map<String, Object?> _excerptOfMap(
    Map<Object?, Object?> source,
    _Room room,
  ) => {
    for (final MapEntry(:key, :value) in source.entries)
      if (value != null &&
          !_explanations.contains(key) &&
          !'$key'.endsWith('_left_out'))
        ...switch (value) {
          String() when value.length > _shortText => {
            '$key': _excerptOfText(value, room),
          },
          Map() => {'$key': _excerptOfMap(value, room)},
          List() => _excerptOfList(source, '$key', value, room),
          _ => {'$key': value},
        },
  };

  static Map<String, Object?> _excerptOfList(
    Map<Object?, Object?> source,
    String key,
    List<Object?> items,
    _Room room,
  ) {
    final kept = <Object?>[];
    for (final item in items) {
      if (!room.take(jsonEncode(item).length)) break;
      kept.add(item);
    }
    final leftOut = '${key}_left_out';
    final before = source[leftOut];
    return {
      key: kept,
      if (kept.length < items.length || before != null)
        leftOut: items.length - kept.length + (before is int ? before : 0),
    };
  }

  static String _excerptOfText(String text, _Room room) {
    if (room.take(text.length)) return text;
    final excerpt = room.left == 0 ? _start(text) : wordsOf(text, room.left);
    room.left = 0;
    return excerpt;
  }

  static String _start(String text) => text.length <= _shortText
      ? text
      : '${_cut(text, _shortText - 1).trimRight()}…';

  /// At most [length] characters of [text], copied word for word.
  ///
  /// Pieces with digits come first, because dates, times and amounts are needed
  /// most often, then the text from its beginning. Gaps are marked with "…".
  static String wordsOf(String text, int length) {
    final pieces = _pieces(text);
    final hasDigit = RegExp(r'\d');
    final byNeed = [
      for (final (index, piece) in pieces.indexed)
        if (hasDigit.hasMatch(piece)) index,
      for (final (index, piece) in pieces.indexed)
        if (!hasDigit.hasMatch(piece)) index,
    ];
    final kept = <int>{};
    var left = length;
    for (final index in byNeed) {
      left -= pieces[index].length + 1;
      if (left < 0) break;
      kept.add(index);
    }
    final excerpt = StringBuffer();
    for (final (index, piece) in pieces.indexed) {
      if (kept.contains(index)) {
        excerpt.write(piece);
      } else if (index == 0 || kept.contains(index - 1)) {
        excerpt.write('… ');
      }
    }
    return '$excerpt'.trim();
  }

  static const _longestPiece = 200;

  /// Lines, and the sentences of a long line. Together they are [text] again.
  static List<String> _pieces(String text) => [
    for (final line in text.split(RegExp(r'(?<=\n)')))
      if (line.length <= _longestPiece)
        line
      else
        for (final sentence in line.split(RegExp(r'(?<=[.!?;]\s)')))
          ..._chunks(sentence),
  ];

  static Iterable<String> _chunks(String text) sync* {
    var rest = text;
    while (rest.length > _longestPiece) {
      final space = rest.lastIndexOf(' ', _longestPiece - 1);
      final piece = space > 0
          ? rest.substring(0, space + 1)
          : _cut(rest, _longestPiece);
      yield piece;
      rest = rest.substring(piece.length);
    }
    if (rest.isNotEmpty) yield rest;
  }

  /// The first [length] characters, never half of a pair such as an emoji.
  static String _cut(String text, int length) {
    final isPair = text.codeUnitAt(length - 1) & 0xFC00 == 0xD800;
    return text.substring(0, isPair ? length - 1 : length);
  }
}

typedef _Place = ({int message, int result});

/// The characters that one excerpt may still use.
class _Room {
  _Room(this.left);

  int left;
  bool isCut = false;

  bool take(int length) {
    if (length <= left) {
      left -= length;
      return true;
    }
    isCut = true;
    return false;
  }
}
