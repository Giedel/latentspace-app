import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/notes_dao.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late NotesDao dao;

  final base = DateTime(2026, 1, 1, 9);

  setUp(() {
    database = createTestDatabase();
    dao = database.notesDao;
  });

  tearDown(() async {
    await database.close();
  });

  Future<Note> insertNote({
    String id = 'note-1',
    String title = 'Title',
    String content = 'Body',
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) async {
    final created = createdAt ?? base;
    final updated = updatedAt ?? created;
    await dao.insertNote(
      NotesCompanion.insert(
        id: id,
        title: title,
        content: content,
        createdAt: created,
        updatedAt: updated,
        deletedAt: deletedAt == null ? const Value.absent() : Value(deletedAt),
      ),
    );
    return (await dao.findById(id))!;
  }

  group('create and read', () {
    test('creates and reads a note', () async {
      final note = await insertNote(title: 'Groceries', content: 'Milk');

      expect(note.id, 'note-1');
      expect(note.title, 'Groceries');
      expect(note.content, 'Milk');
      expect(note.createdAt.isAtSameMomentAs(base), isTrue);
      expect(note.updatedAt.isAtSameMomentAs(base), isTrue);
      expect(note.deletedAt, isNull);
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });
  });

  group('listing', () {
    test('lists active notes only, newest first', () async {
      await insertNote(id: 'older', updatedAt: base);
      await insertNote(
        id: 'newer',
        updatedAt: base.add(const Duration(days: 1)),
      );
      await insertNote(
        id: 'deleted',
        updatedAt: base.add(const Duration(days: 2)),
        deletedAt: base.add(const Duration(days: 2)),
      );

      final notes = await dao.getActiveNotes();

      expect(notes.map((note) => note.id), ['newer', 'older']);
    });

    test('orders notes with equal timestamps by id', () async {
      await insertNote(id: 'b', updatedAt: base);
      await insertNote(id: 'a', updatedAt: base);

      final notes = await dao.getActiveNotes();

      expect(notes.map((note) => note.id), ['a', 'b']);
    });

    test('lists deleted notes only', () async {
      await insertNote(id: 'active');
      final deletedAt = base.add(const Duration(days: 1));
      await insertNote(id: 'deleted', deletedAt: deletedAt);

      final notes = await dao.getDeletedNotes();

      expect(notes.map((note) => note.id), ['deleted']);
      expect(notes.single.deletedAt!.isAtSameMomentAs(deletedAt), isTrue);
    });

    test('respects a list limit', () async {
      await insertNote(id: 'a', updatedAt: base);
      await insertNote(id: 'b', updatedAt: base.add(const Duration(days: 1)));

      final notes = await dao.getActiveNotes(limit: 1);

      expect(notes.map((note) => note.id), ['b']);
    });
  });

  group('search', () {
    test('matches both title and content', () async {
      await insertNote(
        id: 'title-match',
        title: 'Shopping list',
        content: 'Milk',
        updatedAt: base,
      );
      await insertNote(
        id: 'content-match',
        title: 'Ideas',
        content: 'A shopping trip',
        updatedAt: base.add(const Duration(days: 1)),
      );

      final notes = await dao.searchActiveNotes('shopping');

      expect(notes.map((note) => note.id), ['content-match', 'title-match']);
    });

    test('excludes deleted notes', () async {
      await insertNote(id: 'deleted', content: 'secret', deletedAt: base);

      expect(await dao.searchActiveNotes('secret'), isEmpty);
    });

    test('returns empty for empty or whitespace-only input', () async {
      await insertNote(id: 'note', content: 'anything');

      expect(await dao.searchActiveNotes(''), isEmpty);
      expect(await dao.searchActiveNotes('   '), isEmpty);
    });

    test('escapes SQL wildcard characters in the query', () async {
      await insertNote(id: 'percent', content: '100% done');
      await insertNote(id: 'plain', content: 'nothing here');
      await insertNote(id: 'underscore', content: 'a_b');
      await insertNote(id: 'no-underscore', content: 'axb');

      expect((await dao.searchActiveNotes('100%')).map((note) => note.id), [
        'percent',
      ]);
      expect((await dao.searchActiveNotes('a_b')).map((note) => note.id), [
        'underscore',
      ]);
      // A bare wildcard must match only the literal character.
      expect((await dao.searchActiveNotes('%')).map((note) => note.id), [
        'percent',
      ]);
    });

    test('searches for a literal backslash', () async {
      await insertNote(id: 'backslash', content: r'path\to\file');
      await insertNote(id: 'plain', content: 'path to file');

      final notes = await dao.searchActiveNotes(r'\');

      expect(notes.map((note) => note.id), ['backslash']);
    });

    test('respects a search limit', () async {
      await insertNote(id: 'a', content: 'match', updatedAt: base);
      await insertNote(
        id: 'b',
        content: 'match',
        updatedAt: base.add(const Duration(days: 1)),
      );

      final notes = await dao.searchActiveNotes('match', limit: 1);

      expect(notes.map((note) => note.id), ['b']);
    });
  });

  group('update', () {
    test('updates an existing note and its updated_at', () async {
      await insertNote(title: 'Old', content: 'Old body');
      final updatedAt = base.add(const Duration(days: 1));

      final rows = await dao.updateNote(
        'note-1',
        title: const Value('New'),
        content: const Value('New body'),
        updatedAt: updatedAt,
      );

      expect(rows, 1);
      final note = await dao.findById('note-1');
      expect(note!.title, 'New');
      expect(note.content, 'New body');
      expect(note.updatedAt.isAtSameMomentAs(updatedAt), isTrue);
    });

    test('updating an unknown id writes nothing', () async {
      final rows = await dao.updateNote(
        'missing',
        title: const Value('New'),
        updatedAt: base,
      );

      expect(rows, 0);
      expect(await dao.findById('missing'), isNull);
      expect(await dao.getActiveNotes(), isEmpty);
    });
  });

  group('soft delete and restore', () {
    test('soft delete keeps the row and records both timestamps', () async {
      await insertNote();
      final deletedAt = base.add(const Duration(days: 2));

      final rows = await dao.softDeleteNote('note-1', deletedAt: deletedAt);

      expect(rows, 1);
      final note = await dao.findById('note-1');
      expect(note, isNotNull);
      expect(note!.deletedAt!.isAtSameMomentAs(deletedAt), isTrue);
      expect(note.updatedAt.isAtSameMomentAs(deletedAt), isTrue);
    });

    test('deleted notes disappear from lists and search', () async {
      await insertNote(id: 'active', content: 'shared');
      await insertNote(
        id: 'deleted',
        content: 'shared',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect((await dao.getActiveNotes()).map((n) => n.id), ['active']);
      expect((await dao.searchActiveNotes('shared')).map((n) => n.id), [
        'active',
      ]);
    });

    test('restores a deleted note and updates updated_at', () async {
      final deletedAt = base.add(const Duration(days: 1));
      await insertNote(deletedAt: deletedAt);
      final restoredAt = base.add(const Duration(days: 2));

      final rows = await dao.restoreNote('note-1', updatedAt: restoredAt);

      expect(rows, 1);
      final note = await dao.findById('note-1');
      expect(note!.deletedAt, isNull);
      expect(note.updatedAt.isAtSameMomentAs(restoredAt), isTrue);
      expect((await dao.getActiveNotes()).map((n) => n.id), ['note-1']);
    });

    test('soft deleting an already-deleted note changes nothing', () async {
      final originalDeletedAt = base;
      final originalUpdatedAt = base.add(const Duration(hours: 1));
      await insertNote(
        id: 'note-1',
        deletedAt: originalDeletedAt,
        updatedAt: originalUpdatedAt,
      );

      final rows = await dao.softDeleteNote(
        'note-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect(rows, 0);
      final note = await dao.findById('note-1');
      expect(note!.deletedAt!.isAtSameMomentAs(originalDeletedAt), isTrue);
      expect(note.updatedAt.isAtSameMomentAs(originalUpdatedAt), isTrue);
    });

    test('restoring an active note changes nothing', () async {
      await insertNote();

      final rows = await dao.restoreNote(
        'note-1',
        updatedAt: base.add(const Duration(days: 3)),
      );

      expect(rows, 0);
      final note = await dao.findById('note-1');
      expect(note!.deletedAt, isNull);
      expect(note.updatedAt.isAtSameMomentAs(base), isTrue);
    });
  });

  group('permanent delete', () {
    test('removes only the requested note', () async {
      await insertNote(id: 'keep');
      await insertNote(id: 'remove');

      final rows = await dao.permanentlyDeleteNote('remove');

      expect(rows, 1);
      expect(await dao.findById('remove'), isNull);
      expect(await dao.findById('keep'), isNotNull);
    });
  });
}
