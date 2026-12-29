import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/research/research_tool_support.dart';
import 'package:latentspace/core/ai/agent/tools/tool_output_shortener.dart';

void main() {
  test('a result that fits is left alone', () {
    final output = <String, Object?>{'title': 'A'};
    expect(shortenToolOutput(output, 100), same(output));
  });

  test('cuts the longest text and keeps the other fields', () {
    final output = <String, Object?>{
      'title': 'Garden',
      'content': 'START ${'word ' * 1000} END',
      'content_truncated': false,
    };

    final short = shortenToolOutput(output, 500) as Map<String, Object?>;

    expect(jsonEncode(short).length, lessThanOrEqualTo(500));
    expect(jsonEncode(short).length, greaterThan(400));
    expect(short['title'], 'Garden');
    expect(short['content_truncated'], false);
    expect(short['content'], startsWith('START word'));
    expect(short['content'], contains('this part was not read'));
    expect(short['content'], endsWith(' END'));
  });

  test('keeps the markers around untrusted web content', () {
    final short = shortenToolOutput({
      'content': ResearchToolSupport.wrapUntrustedContent('line\n"x" ' * 900),
    }, 900) as Map<String, Object?>;

    expect(jsonEncode(short).length, lessThanOrEqualTo(900));
    expect(
      short['content'],
      startsWith(ResearchToolSupport.untrustedContentBegin),
    );
    expect(short['content'], endsWith(ResearchToolSupport.untrustedContentEnd));
  });

  test('cuts a list as text and never splits a character', () {
    final short = shortenToolOutput({
      'items': [for (var i = 0; i < 200; i++) '😀😀'],
    }, 101);

    expect(short, isA<String>());
    expect((short as String).length, lessThanOrEqualTo(101));
    expect(utf8.decode(utf8.encode(short)), short);
  });
}
