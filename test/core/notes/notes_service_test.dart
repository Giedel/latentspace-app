import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notes/notes_service.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late NotesService service;
  late DateTime now;

  setUp(() {
    database = createTestDatabase();
    now = DateTime.utc(2026, 1, 1, 12);
    service = NotesService(database.notesDao, clock: () => now);
  });

  tearDown(() async {
    await database.close();
  });

  test('creates a note with a trimmed title and preserved content', () async {
    final note = await service.createNote(
      title: '  Groceries  ',
      content: 'Milk\neggs',
    );

    expect(note.title, 'Groceries');
    expect(note.content, 'Milk\neggs');
    expect(note.deletedAt, isNull);
    expect(note.createdAt.isAtSameMomentAs(now), isTrue);
    expect(note.updatedAt.isAtSameMomentAs(now), isTrue);
    expect(await database.notesDao.findById(note.id), isNotNull);
  });

  test('derives the title from the first LF content line', () async {
    final note = await service.createNote(content: '  Shopping list\nMilk');

    expect(note.title, 'Shopping list');
    expect(note.content, '  Shopping list\nMilk');
  });

  test('derives the title from the first CRLF content line', () async {
    final note = await service.createNote(content: 'Ideas\r\nSecond line');

    expect(note.title, 'Ideas');
    expect(note.content, 'Ideas\r\nSecond line');
  });

  test('derives the title from the first CR content line', () async {
    final note = await service.createNote(content: 'First line\rSecond line');

    expect(note.title, 'First line');
    expect(note.content, 'First line\rSecond line');
  });

  test('accepts a 200-character title', () async {
    final note = await service.createNote(title: 'a' * 200, content: 'Body');

    expect(note.title.length, 200);
  });

  test('rejects a 201-character title without inserting', () async {
    await expectLater(
      service.createNote(title: 'a' * 201, content: 'Body'),
      throwsArgumentError,
    );

    expect(await database.notesDao.getActiveNotes(), isEmpty);
  });

  test('rejects an empty explicit title without inserting', () async {
    await expectLater(
      service.createNote(title: '   ', content: 'Body'),
      throwsArgumentError,
    );

    expect(await database.notesDao.getActiveNotes(), isEmpty);
  });

  test('rejects an empty derived title without inserting', () async {
    await expectLater(
      service.createNote(content: '\nBody'),
      throwsArgumentError,
    );

    expect(await database.notesDao.getActiveNotes(), isEmpty);
  });

  test('creates separate notes for identical content', () async {
    final first = await service.createNote(title: 'Same', content: 'Body');
    final second = await service.createNote(title: 'Same', content: 'Body');

    expect(first.id, isNot(second.id));
    expect(await database.notesDao.getActiveNotes(), hasLength(2));
  });

  test('allows empty content when an explicit title is supplied', () async {
    final note = await service.createNote(title: 'Title only', content: '');

    expect(note.title, 'Title only');
    expect(note.content, isEmpty);
  });

  group('reading and searching', () {
    test('getActiveNote returns active notes and null otherwise', () async {
      final active = await service.createNote(title: 'Active', content: 'Body');
      final deleted = await service.createNote(
        title: 'Deleted',
        content: 'Body',
      );
      await database.notesDao.softDeleteNote(deleted.id, deletedAt: now);

      expect((await service.getActiveNote(active.id))?.id, active.id);
      expect(await service.getActiveNote('missing'), isNull);
      expect(await service.getActiveNote(deleted.id), isNull);
    });

    test('lists active and deleted notes separately with limits', () async {
      now = DateTime.utc(2026, 1, 1, 12);
      final first = await service.createNote(title: 'First', content: 'Body');
      now = DateTime.utc(2026, 1, 1, 12, 0, 1);
      final second = await service.createNote(title: 'Second', content: 'Body');
      now = DateTime.utc(2026, 1, 1, 12, 0, 2);
      final deleted = await service.createNote(
        title: 'Deleted',
        content: 'Body',
      );
      await database.notesDao.softDeleteNote(deleted.id, deletedAt: now);

      expect((await service.listActiveNotes()).map((n) => n.id), [
        second.id,
        first.id,
      ]);
      expect((await service.listActiveNotes(limit: 1)).map((n) => n.id), [
        second.id,
      ]);
      expect((await service.listDeletedNotes()).map((n) => n.id), [deleted.id]);
    });

    test('searches active notes by title and content only', () async {
      final titleMatch = await service.createNote(
        title: 'Shopping',
        content: 'Milk',
      );
      final contentMatch = await service.createNote(
        title: 'Ideas',
        content: 'Shopping trip',
      );
      final deleted = await service.createNote(
        title: 'Shopping',
        content: 'Old',
      );
      await database.notesDao.softDeleteNote(deleted.id, deletedAt: now);

      final results = await service.searchActiveNotes('shopping');

      expect(
        results.map((n) => n.id),
        containsAll([titleMatch.id, contentMatch.id]),
      );
      expect(results.map((n) => n.id), isNot(contains(deleted.id)));
      expect(await service.searchActiveNotes('   '), isEmpty);
    });
  });

  group('updating', () {
    test('updates title and content and returns the persisted note', () async {
      final created = await service.createNote(
        title: 'Old',
        content: 'Old body',
      );
      now = DateTime.utc(2026, 1, 1, 12, 0, 5);

      final updated = await service.updateNote(
        created.id,
        title: '  New  ',
        content: 'New body',
      );

      expect(updated.title, 'New');
      expect(updated.content, 'New body');
      expect(updated.updatedAt.isAtSameMomentAs(now), isTrue);
      final stored = await database.notesDao.findById(created.id);
      expect(stored!.title, 'New');
      expect(stored.content, 'New body');
    });

    test('updates only the supplied fields', () async {
      final created = await service.createNote(
        title: 'Keep',
        content: 'Keep body',
      );

      final contentOnly = await service.updateNote(
        created.id,
        content: 'Changed',
      );
      expect(contentOnly.title, 'Keep');
      expect(contentOnly.content, 'Changed');

      final titleOnly = await service.updateNote(
        created.id,
        title: 'New title',
      );
      expect(titleOnly.title, 'New title');
      expect(titleOnly.content, 'Changed');
    });

    test('rejects an update with no fields', () async {
      final created = await service.createNote(title: 'Title', content: 'Body');

      await expectLater(service.updateNote(created.id), throwsArgumentError);
    });

    test('rejects an invalid title and leaves the note unchanged', () async {
      final created = await service.createNote(title: 'Old', content: 'Body');

      await expectLater(
        service.updateNote(created.id, title: 'a' * 201),
        throwsArgumentError,
      );

      final stored = await database.notesDao.findById(created.id);
      expect(stored!.title, 'Old');
    });

    test('rejects missing and deleted notes', () async {
      await expectLater(
        service.updateNote('missing', title: 'Title'),
        throwsStateError,
      );

      final deleted = await service.createNote(
        title: 'Deleted',
        content: 'Body',
      );
      await database.notesDao.softDeleteNote(deleted.id, deletedAt: now);

      await expectLater(
        service.updateNote(deleted.id, title: 'Title'),
        throwsStateError,
      );
    });
  });

  group('deletion lifecycle', () {
    test('soft deletes a note while keeping the row', () async {
      final created = await service.createNote(
        title: 'Temporary',
        content: 'Body',
      );
      final deletedAt = DateTime.utc(2026, 1, 1, 13);
      now = deletedAt;

      await service.softDeleteNote(created.id);

      final stored = await database.notesDao.findById(created.id);
      expect(stored, isNotNull);
      expect(stored!.deletedAt!.isAtSameMomentAs(deletedAt), isTrue);
      expect(stored.updatedAt.isAtSameMomentAs(deletedAt), isTrue);
      expect(await service.getActiveNote(created.id), isNull);
      expect((await service.listDeletedNotes()).map((n) => n.id), [created.id]);
    });

    test('soft delete rejects missing and already-deleted notes', () async {
      await expectLater(service.softDeleteNote('missing'), throwsStateError);

      final created = await service.createNote(
        title: 'Deleted',
        content: 'Body',
      );
      await service.softDeleteNote(created.id);

      await expectLater(service.softDeleteNote(created.id), throwsStateError);
    });

    test('restores a deleted note', () async {
      final created = await service.createNote(
        title: 'Restore me',
        content: 'Body',
      );
      final deletedAt = DateTime.utc(2026, 1, 1, 13);
      now = deletedAt;
      await service.softDeleteNote(created.id);
      final restoredAt = DateTime.utc(2026, 1, 1, 14);
      now = restoredAt;

      await service.restoreNote(created.id);

      final stored = await database.notesDao.findById(created.id);
      expect(stored!.deletedAt, isNull);
      expect(stored.updatedAt.isAtSameMomentAs(restoredAt), isTrue);
      expect((await service.getActiveNote(created.id))?.id, created.id);
    });

    test('restore rejects missing and active notes', () async {
      await expectLater(service.restoreNote('missing'), throwsStateError);

      final active = await service.createNote(title: 'Active', content: 'Body');
      await expectLater(service.restoreNote(active.id), throwsStateError);
    });

    test('permanently deletes a deleted note', () async {
      final keep = await service.createNote(title: 'Keep', content: 'Body');
      final remove = await service.createNote(title: 'Remove', content: 'Body');
      await service.softDeleteNote(remove.id);

      await service.permanentlyDeleteNote(remove.id);

      expect(await database.notesDao.findById(remove.id), isNull);
      expect(await database.notesDao.findById(keep.id), isNotNull);
    });

    test('permanent delete rejects active and missing notes', () async {
      final active = await service.createNote(title: 'Active', content: 'Body');

      await expectLater(
        service.permanentlyDeleteNote(active.id),
        throwsStateError,
      );
      expect(await database.notesDao.findById(active.id), isNotNull);

      await expectLater(
        service.permanentlyDeleteNote('missing'),
        throwsStateError,
      );
    });
  });

  test('uses the clock once per write and never for reads', () async {
    var clockReads = 0;
    final fixed = DateTime.utc(2026, 1, 2, 8);
    final counting = NotesService(
      database.notesDao,
      clock: () {
        clockReads++;
        return fixed;
      },
    );

    await expectLater(
      counting.createNote(title: ' ', content: 'Body'),
      throwsArgumentError,
    );
    expect(clockReads, 0);

    final note = await counting.createNote(title: 'Title', content: 'Body');
    expect(clockReads, 1);

    await counting.getActiveNote(note.id);
    await counting.listActiveNotes();
    await counting.listDeletedNotes();
    await counting.searchActiveNotes('Title');
    expect(clockReads, 1);

    await counting.updateNote(note.id, content: 'Changed');
    expect(clockReads, 2);

    await counting.softDeleteNote(note.id);
    expect(clockReads, 3);

    await counting.restoreNote(note.id);
    expect(clockReads, 4);

    await counting.softDeleteNote(note.id);
    expect(clockReads, 5);

    await counting.permanentlyDeleteNote(note.id);
    expect(clockReads, 5);
  });
}
