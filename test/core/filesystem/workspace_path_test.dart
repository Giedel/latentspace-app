import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/filesystem/workspace_path.dart';

void main() {
  group('WorkspacePath.normalize', () {
    test('maps empty and dot to the root', () {
      expect(WorkspacePath.normalize(''), WorkspacePath.root);
      expect(WorkspacePath.normalize('.'), WorkspacePath.root);
      expect(WorkspacePath.normalize('./'), WorkspacePath.root);
    });

    test('normalizes redundant separators and interior dots', () {
      expect(WorkspacePath.normalize('./a//b/./c'), 'a/b/c');
      expect(WorkspacePath.normalize('a/b/../c'), 'a/c');
    });

    test('allows spaces and unicode file names', () {
      expect(
        WorkspacePath.normalize('notes/Über file.txt'),
        'notes/Über file.txt',
      );
    });

    test('rejects absolute paths', () {
      expect(
        () => WorkspacePath.normalize('/etc/passwd'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
      expect(
        () => WorkspacePath.normalize(r'C:\Windows'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
    });

    test('rejects parent traversal', () {
      expect(
        () => WorkspacePath.normalize('../secret.txt'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
      expect(
        () => WorkspacePath.normalize('a/../../secret.txt'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
    });

    test('rejects backslashes and null bytes', () {
      expect(
        () => WorkspacePath.normalize(r'a\b.txt'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
      expect(
        () => WorkspacePath.normalize('a\u0000b'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
    });
  });

  group('WorkspacePath.join', () {
    test('joins nested paths', () {
      expect(WorkspacePath.join('notes', 'a.txt'), 'notes/a.txt');
      expect(
        WorkspacePath.join('notes', 'archive/a.txt'),
        'notes/archive/a.txt',
      );
    });

    test('handles root operands', () {
      expect(WorkspacePath.join('.', 'a.txt'), 'a.txt');
      expect(WorkspacePath.join('notes', '.'), 'notes');
    });

    test('rejects unsafe children', () {
      expect(
        () => WorkspacePath.join('notes', '../a.txt'),
        throwsA(isA<UnsafeWorkspacePathException>()),
      );
    });
  });

  group('WorkspacePath.isWithin', () {
    test('accepts the root and descendants', () {
      expect(WorkspacePath.isWithin('/workspace', '/workspace'), isTrue);
      expect(WorkspacePath.isWithin('/workspace', '/workspace/a'), isTrue);
      expect(WorkspacePath.isWithin('/workspace', '/workspace/a/b'), isTrue);
    });

    test('rejects siblings and parents', () {
      expect(WorkspacePath.isWithin('/workspace', '/workspace2'), isFalse);
      expect(WorkspacePath.isWithin('/workspace', '/'), isFalse);
      expect(WorkspacePath.isWithin('/workspace', '/workspace/../x'), isFalse);
    });
  });
}
