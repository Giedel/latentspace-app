import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/notes/note_document.dart';

void main() {
  String describe(NoteDocument document) => [
    for (final line in document.lines)
      '${line.kind.name}${line.indent}:'
          '${[for (final span in line.spans) '${span.text}'
                '${(span.styles.map((style) => style.name).toList()..sort())}'].join('|')}',
  ].join('\n');

  NoteDocument markdown(String text) => NoteDocument.fromMarkdown(text);

  group('Delta', () {
    test('reads and writes every kind of line', () {
      final delta = jsonEncode([
        {'insert': 'Trip'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {'insert': 'Pack '},
        {
          'insert': 'light',
          'attributes': {'bold': true, 'background': '#ffff00'},
        },
        {'insert': '\nSocks'},
        {
          'insert': '\n',
          'attributes': {'list': 'checked', 'indent': 1},
        },
        {
          'insert': {'divider': 'hr'},
        },
        {'insert': '\nEnd\n'},
      ]);
      final document = NoteDocument.fromDelta(delta);
      expect(document.plainText, 'Trip\nPack light\nSocks\n\nEnd');
      expect(document.lines.map((line) => line.kind), [
        NoteLineKind.title,
        NoteLineKind.text,
        NoteLineKind.done,
        NoteLineKind.divider,
        NoteLineKind.text,
      ]);
      expect(document.lines[2].indent, 1);
      expect(
        describe(NoteDocument.fromDelta(document.toDelta())),
        describe(document),
      );
    });

    test('leaves out looks and objects the app does not have', () {
      final document = NoteDocument.fromDelta(
        jsonEncode([
          {
            'insert': 'a',
            'attributes': {'link': 'https://example.com', 'color': '#f00'},
          },
          {
            'insert': {'image': 'x'},
          },
          {'insert': '\n'},
        ]),
      );
      expect(document.plainText, 'a');
      expect(document.isFormatted, isFalse);
    });

    test('refuses anything else without repeating it', () {
      for (final json in ['secret', '{}', '[1]', '[{"insert":1}]', '[{}]']) {
        expect(
          () => NoteDocument.fromDelta(json),
          throwsA(
            isA<FormatException>().having(
              (error) => '$error',
              'text',
              isNot(contains('secret')),
            ),
          ),
        );
      }
    });

    test('an empty note is one empty line', () {
      expect(NoteDocument.fromDelta('[{"insert":"\\n"}]').plainText, '');
      expect(NoteDocument(const []).toDelta(), '[{"insert":"\\n"}]');
    });
  });

  group('Markdown', () {
    test('is read the way people and models write it', () {
      final document = markdown(
        '# Trip\n'
        '## Day 1\n'
        '#### Food\n'
        'Eat **well** and *slowly*, ~~fast~~ ==now==\n'
        '- [ ] Book\n'
        '- [X] Pay\n'
        '* Milk\n'
        '  - Oat\n'
        '1. One\n'
        '2) Two\n'
        '> Quote\n'
        '***\n'
        '***both***',
      );
      expect(
        describe(document),
        'title0:Trip[]\n'
        'section0:Day 1[]\n'
        'subhead0:Food[]\n'
        'text0:Eat []|well[bold]| and []|slowly[italic]|, []'
        '|fast[strike]| []|now[highlight]\n'
        'todo0:Book[]\n'
        'done0:Pay[]\n'
        'bullet0:Milk[]\n'
        'bullet1:Oat[]\n'
        'numbered0:One[]\n'
        'numbered0:Two[]\n'
        'quote0:Quote[]\n'
        'divider0:\n'
        'text0:both[bold, italic]',
      );
    });

    test('ordinary text stays ordinary', () {
      for (final text in [
        '2*3*4 = 24',
        'snake_case_name and __init__.py',
        'a < b and c > d',
        '#hashtag',
        '-5 degrees',
        r'C:\temp\new',
        '3.5 litres',
        'a * b * c',
        'x == y',
        '',
        '  spaces  ',
      ]) {
        final document = markdown(text);
        expect(document.plainText, text, reason: text);
        expect(document.isFormatted, isFalse, reason: text);
      }
    });

    test('is easy to read', () {
      for (final text in [
        '# Trip',
        '- [ ] Book **two** rooms',
        '1. One\n  - deeper\n2. Two',
        '1. One\n\n1. New list',
        'Some <u>under</u> and _slanted_ words',
        'price = 5 * 2',
      ]) {
        expect(markdown(text).toMarkdown(), text);
      }
    });

    test('escapes text that only looks like Markdown', () {
      for (final text in [
        '# no title',
        '- no list',
        '1. no list',
        '  12) no list',
        '> no quote',
        '---',
        '***',
        '**not bold**',
        r'\*',
        '[ ] no box',
        '<u>no line</u>',
      ]) {
        final document = NoteDocument([
          NoteLine([NoteSpan(text)]),
        ]);
        final again = markdown(document.toMarkdown());
        expect(describe(again), describe(document), reason: text);
      }
    });

    test('keeps every combination of looks', () {
      final random = Random(7);
      const pieces = [
        'word', ' ', 'two words', '*', '**', '_', '~~', '==', '<', '<b>', //
        '</u>', r'\', '!', '-', '# ', '1. ', '> ', '[ ] ', 'é', '🙂', '.', '+ ',
      ];
      T pick<T>(List<T> values) => values[random.nextInt(values.length)];
      for (var round = 0; round < 3000; round++) {
        final document = NoteDocument([
          for (var line = 0; line <= random.nextInt(3); line++)
            if (pick(NoteLineKind.values) case final kind)
              NoteLine(
                [
                  if (kind != NoteLineKind.divider)
                    for (var i = 0; i < random.nextInt(5); i++)
                      NoteSpan(pick(pieces) + pick(pieces), {
                        for (final style in NoteStyle.values)
                          if (random.nextInt(4) == 0) style,
                      }),
                ],
                kind: kind,
                indent: kind.isList ? random.nextInt(4) : 0,
              ),
        ]);
        final text = document.toMarkdown();
        expect(describe(markdown(text)), describe(document), reason: text);
        expect(
          describe(NoteDocument.fromDelta(document.toDelta())),
          describe(document),
        );
      }
    });
  });
}
