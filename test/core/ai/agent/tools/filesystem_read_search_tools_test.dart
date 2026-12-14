import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';

import '../../../../helpers/filesystem_tool_test_context.dart';

void main() {
  late FilesystemToolTestContext context;

  setUp(() async {
    context = await FilesystemToolTestContext.create();
  });

  tearDown(() async {
    await context.dispose();
  });

  group('read_file', () {
    test('reads a UTF-8 file inside the workspace', () async {
      await context.fileSystem.writeText(
        'notes/a.txt',
        'hello world',
        createParents: true,
      );

      final result = await context.run('read_file', {'path': 'notes/a.txt'});
      expect(result.toJson(), {
        'path': 'notes/a.txt',
        'content': 'hello world',
        'size_bytes': utf8.encode('hello world').length,
        'encoding': 'utf-8',
      });
    });

    test('rejects traversal, missing files, and directories', () async {
      await context.fileSystem.createDirectory('folder');

      for (final path in [
        '../secret.txt',
        '/etc/passwd',
        'missing.txt',
        'folder',
      ]) {
        await expectLater(
          context.run('read_file', {'path': path}),
          throwsA(isA<ToolExecutionException>()),
          reason: 'Expected failure for $path',
        );
      }
    });

    test('enforces max_bytes and rejects non UTF-8 content', () async {
      await context.fileSystem.writeText('a.txt', 'hello');
      await expectLater(
        context.run('read_file', {'path': 'a.txt', 'max_bytes': 2}),
        throwsA(isA<ToolExecutionException>()),
      );

      await context.fileSystem.writeBytes('binary.bin', [0xff, 0xfe]);
      await expectLater(
        context.run('read_file', {'path': 'binary.bin'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('validates argument types', () async {
      await expectLater(
        context.run('read_file', {'path': 1}),
        throwsA(isA<ToolValidationException>()),
      );
      await expectLater(
        context.run('read_file', const {}),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('search_files', () {
    setUp(() async {
      await context.fileSystem.writeText(
        'notes/alpha.txt',
        'Hello world\nsecond hello line',
        createParents: true,
      );
      await context.fileSystem.writeText(
        'docs/beta.md',
        'hello there',
        createParents: true,
      );
      await context.fileSystem.writeBytes('binary.bin', [0xff, 0xfe]);
      await context.fileSystem.writeText('large.txt', 'x' * 50);
    });

    test('finds files by name', () async {
      final result = await context.run('search_files', {
        'query': 'alpha',
        'mode': 'name',
      });
      final matches = result.toJson()['matches'] as List;
      expect(matches, hasLength(1));
      expect(matches.single, {
        'path': 'notes/alpha.txt',
        'name_match': true,
        'content_matches': const [],
      });
    });

    test('matches file names instead of relative paths', () async {
      final byPathSegment = await context.run('search_files', {
        'query': 'notes',
        'mode': 'name',
      });
      expect(byPathSegment.toJson()['matches'], isEmpty);

      final byName = await context.run('search_files', {
        'query': 'alpha',
        'mode': 'name',
      });
      final matches = byName.toJson()['matches'] as List;
      expect(matches, hasLength(1));
      expect((matches.single as Map)['path'], 'notes/alpha.txt');
    });

    test('finds content case-insensitively with line numbers', () async {
      final result = await context.run('search_files', {
        'query': 'HELLO',
        'mode': 'content',
      });
      final matches = result.toJson()['matches'] as List;
      expect(matches.map((match) => (match as Map)['path']), [
        'docs/beta.md',
        'notes/alpha.txt',
      ]);

      final alpha = matches.firstWhere(
        (match) => (match as Map)['path'] == 'notes/alpha.txt',
      ) as Map;
      final contentMatches = alpha['content_matches'] as List;
      expect(contentMatches, hasLength(2));
      expect((contentMatches.first as Map)['line'], 1);
      expect((contentMatches.first as Map)['preview'], 'Hello world');
      expect((contentMatches.last as Map)['line'], 2);
    });

    test('honors case sensitivity', () async {
      final result = await context.run('search_files', {
        'query': 'Hello',
        'mode': 'content',
        'case_sensitive': true,
      });
      final matches = result.toJson()['matches'] as List;
      expect(matches, hasLength(1));
      expect((matches.single as Map)['path'], 'notes/alpha.txt');
    });

    test('scopes the search path and supports file targets', () async {
      final docs = await context.run('search_files', {
        'query': 'hello',
        'mode': 'content',
        'path': 'docs',
      });
      expect(
        (docs.toJson()['matches'] as List).map(
          (match) => (match as Map)['path'],
        ),
        ['docs/beta.md'],
      );

      final file = await context.run('search_files', {
        'query': 'quick',
        'mode': 'name',
        'path': 'notes/alpha.txt',
      });
      expect(file.toJson()['matches'], isEmpty);
    });

    test('limits results and reports truncation', () async {
      final result = await context.run('search_files', {
        'query': 'hello',
        'mode': 'content',
        'max_results': 1,
      });
      expect(result.toJson()['truncated'], isTrue);
      expect(result.toJson()['matches'], hasLength(1));
    });

    test('skips content of large and non UTF-8 files', () async {
      final large = await context.run('search_files', {
        'query': 'x',
        'mode': 'content',
        'max_file_bytes': 10,
      });
      expect(large.toJson()['matches'], isEmpty);

      final binary = await context.run('search_files', {
        'query': 'binary',
        'mode': 'both',
      });
      final matches = binary.toJson()['matches'] as List;
      expect(matches, hasLength(1));
      expect((matches.single as Map)['name_match'], isTrue);
      expect((matches.single as Map)['content_matches'], isEmpty);
    });

    test('returns no matches for an unknown query', () async {
      final result = await context.run('search_files', {
        'query': 'not-present',
        'mode': 'both',
      });
      expect(result.toJson()['matches'], isEmpty);
    });

    test('rejects traversal and invalid arguments', () async {
      await expectLater(
        context.run('search_files', {'query': 'x', 'path': '../'}),
        throwsA(isA<ToolExecutionException>()),
      );
      await expectLater(
        context.run('search_files', {'query': 'x', 'mode': 'invalid'}),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });
}
