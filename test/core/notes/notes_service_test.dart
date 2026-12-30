import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/domain_action_journal_dao.dart';
import 'package:latentspace/core/database/daos/notes_dao.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/notes/note_document.dart';
import 'package:latentspace/core/notes/note_state.dart';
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

  group('formatting', () {
    final document = NoteDocument.fromMarkdown('# Trip\n**Pack** light');

    Future<Note> create({JournalContext? journal}) => service.createNote(
      content: document.plainText,
      richContent: document.toDelta(),
      journal: journal,
    );

    test('is stored next to the plain text', () async {
      final note = await create();
      expect(note.title, 'Trip');
      expect(note.content, 'Trip\nPack light');
      expect(note.richContent, document.toDelta());
      expect(await service.searchActiveNotes('pack light'), hasLength(1));
    });

    test('must have the same text and be readable', () async {
      for (final (content, richContent) in [
        ('Other', document.toDelta()),
        ('Trip', 'not a delta'),
      ]) {
        await expectLater(
          service.createNote(content: content, richContent: richContent),
          throwsArgumentError,
        );
      }
      final note = await create();
      await expectLater(
        service.updateNote(note.id, title: 'A', richContent: '[]'),
        throwsArgumentError,
      );
    });

    test('a new title keeps it, new plain text removes it', () async {
      final note = await create();
      final renamed = await service.updateNote(note.id, title: 'Journey');
      expect(renamed.richContent, note.richContent);
      final plain = await service.updateNote(note.id, content: 'Trip');
      expect(plain.richContent, isNull);
    });
  });

  test('pinning is not an edit', () async {
    final note = await service.createNote(content: 'Milk');
    now = now.add(const Duration(days: 1));
    final pinned = await service.updateNote(note.id, isPinned: true);
    expect(pinned.pinnedAt!.isAtSameMomentAs(now), isTrue);
    expect(pinned.updatedAt, note.updatedAt);

    now = now.add(const Duration(days: 1));
    final again = await service.updateNote(note.id, isPinned: true);
    expect(again.pinnedAt, pinned.pinnedAt);
    final unpinned = await service.updateNote(note.id, isPinned: false);
    expect(unpinned.pinnedAt, isNull);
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

  group('journaling', () {
    late NotesService journalService;
    late NotesService seeder;
    late String taskId;
    late DateTime journalNow;

    setUp(() async {
      journalNow = DateTime.utc(2026, 1, 1, 12);
      final workspace = await WorkspaceRepository(database.workspaceDao)
          .add(name: 'Workspace', rootUri: 'content://tree/workspace');
      final task = await AgentTaskRepository(database.agentTaskDao)
          .create(userRequest: 'Journal test', workspaceId: workspace.id);
      taskId = task.id;
      journalService = NotesService(
        database.notesDao,
        journal: database.domainActionJournalDao,
        clock: () => journalNow,
      );
      seeder = NotesService(database.notesDao, clock: () => journalNow);
    });

    JournalContext context() => JournalContext(taskId: taskId);

    Map<String, Object?> decode(String? json) =>
        jsonDecode(json!) as Map<String, Object?>;

    test('create_note and its journal entry succeed together', () async {
      final note = await journalService.createNote(
        content: 'Body',
        journal: context(),
      );

      final entries = await database.domainActionJournalDao.getForTask(taskId);
      expect(entries, hasLength(1));
      final entry = entries.single;
      expect(entry.taskId, taskId);
      expect(entry.domain, 'notes');
      expect(entry.action, 'create');
      expect(entry.targetId, note.id);
      expect(entry.status, JournalEntryStatus.pending);
      expect(entry.priorStateJson, isNull);

      final expected = decode(entry.expectedStateJson);
      expect(expected['id'], note.id);
      expect(expected['title'], note.title);
      expect(expected['content'], 'Body');
      expect(expected['deletedAt'], isNull);
      expect(expected['createdAt'], isNotNull);
    });

    test('a failed create leaves no journal entry', () async {
      final failing = NotesService(
        _FailingNotesDao(database),
        journal: database.domainActionJournalDao,
        clock: () => journalNow,
      );

      await expectLater(
        failing.createNote(content: 'Body', journal: context()),
        throwsStateError,
      );

      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
      expect(await database.notesDao.getActiveNotes(), isEmpty);
    });

    test('a journal failure rolls back note creation', () async {
      final failing = NotesService(
        database.notesDao,
        journal: _FailingJournalDao(database),
        clock: () => journalNow,
      );

      await expectLater(
        failing.createNote(content: 'Body', journal: context()),
        throwsStateError,
      );

      expect(await database.notesDao.getActiveNotes(), isEmpty);
    });

    test('update_note and its journal entry succeed together', () async {
      final note = await seeder.createNote(content: 'Before');

      final updated = await journalService.updateNote(
        note.id,
        content: 'After',
        journal: context(),
      );

      expect(updated.content, 'After');
      final entries = await database.domainActionJournalDao.getForTask(taskId);
      expect(entries, hasLength(1));
      final entry = entries.single;
      expect(entry.action, 'update');
      expect(entry.targetId, note.id);
      expect(entry.taskId, taskId);

      final prior = decode(entry.priorStateJson);
      expect(prior['id'], note.id);
      expect(prior['content'], 'Before');
      expect(prior['deletedAt'], isNull);
      expect(prior['createdAt'], isNotNull);

      final expected = decode(entry.expectedStateJson);
      expect(expected['id'], note.id);
      expect(expected['content'], 'After');
      expect(expected['createdAt'], isNotNull);
    });

    test('a failed update leaves no journal entry', () async {
      await expectLater(
        journalService.updateNote(
          'missing',
          content: 'After',
          journal: context(),
        ),
        throwsStateError,
      );

      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });

    test('a journal failure rolls back the update', () async {
      final note = await seeder.createNote(content: 'Before');
      final failing = NotesService(
        database.notesDao,
        journal: _FailingJournalDao(database),
        clock: () => journalNow,
      );

      await expectLater(
        failing.updateNote(note.id, content: 'After', journal: context()),
        throwsStateError,
      );

      expect((await database.notesDao.findById(note.id))?.content, 'Before');
    });

    test('soft delete and its journal entry succeed together', () async {
      final note = await seeder.createNote(content: 'Keep');

      await journalService.softDeleteNote(note.id, journal: context());

      final stored = await database.notesDao.findById(note.id);
      expect(stored?.deletedAt, isNotNull);

      final entries = await database.domainActionJournalDao.getForTask(taskId);
      expect(entries, hasLength(1));
      final entry = entries.single;
      expect(entry.action, 'delete');
      expect(entry.targetId, note.id);
      expect(entry.taskId, taskId);

      final prior = decode(entry.priorStateJson);
      expect(prior['content'], 'Keep');
      expect(prior['deletedAt'], isNull);

      final expected = decode(entry.expectedStateJson);
      expect(expected['id'], note.id);
      expect(expected['content'], 'Keep');
      expect(expected['deletedAt'], isNotNull);
    });

    test('a failed delete leaves no journal entry', () async {
      await expectLater(
        journalService.softDeleteNote('missing', journal: context()),
        throwsStateError,
      );

      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });

    test('a journal failure rolls back the soft delete', () async {
      final note = await seeder.createNote(content: 'Keep');
      final failing = NotesService(
        database.notesDao,
        journal: _FailingJournalDao(database),
        clock: () => journalNow,
      );

      await expectLater(
        failing.softDeleteNote(note.id, journal: context()),
        throwsStateError,
      );

      expect((await database.notesDao.findById(note.id))?.deletedAt, isNull);
    });

    test('timestamp verification respects stored second precision', () async {
      final precise = DateTime.utc(2026, 1, 1, 12, 0, 0, 123, 456);
      final preciseService = NotesService(
        database.notesDao,
        clock: () => precise,
      );

      final note = await preciseService.createNote(content: 'Body');
      expect(note.createdAt.millisecond, 0);
      expect(note.createdAt.microsecond, 0);
      expect(
        note.createdAt.millisecondsSinceEpoch ~/ 1000,
        precise.millisecondsSinceEpoch ~/ 1000,
      );

      final updated = await preciseService.updateNote(
        note.id,
        content: 'Changed',
      );
      expect(updated.content, 'Changed');

      await preciseService.softDeleteNote(note.id);
      expect((await database.notesDao.findById(note.id))?.deletedAt, isNotNull);
    });

    test(
      'an unexpected created value rolls back without a journal entry',
      () async {
        final service = NotesService(
          _TamperingNotesDao(
            database,
            tamper: (note) => Note(
              id: note.id,
              title: note.title,
              content: 'tampered',
              createdAt: note.createdAt,
              updatedAt: note.updatedAt,
            ),
          ),
          journal: database.domainActionJournalDao,
          clock: () => journalNow,
        );

        await expectLater(
          service.createNote(content: 'Body', journal: context()),
          throwsStateError,
        );

        expect(await database.notesDao.getActiveNotes(), isEmpty);
        expect(
          await database.domainActionJournalDao.getForTask(taskId),
          isEmpty,
        );
      },
    );

    test(
      'an unexpected updated value rolls back without a journal entry',
      () async {
        final note = await seeder.createNote(content: 'Before');
        final service = NotesService(
          _TamperingNotesDao(
            database,
            tamper: (current) => Note(
              id: current.id,
              title: 'tampered',
              content: current.content,
              createdAt: current.createdAt,
              updatedAt: current.updatedAt,
            ),
          ),
          journal: database.domainActionJournalDao,
          clock: () => journalNow,
        );

        await expectLater(
          service.updateNote(note.id, content: 'After', journal: context()),
          throwsStateError,
        );

        expect((await database.notesDao.findById(note.id))?.content, 'Before');
        expect(
          await database.domainActionJournalDao.getForTask(taskId),
          isEmpty,
        );
      },
    );

    test(
      'an unexpected deleted value rolls back without a journal entry',
      () async {
        final note = await seeder.createNote(content: 'Keep');
        final service = NotesService(
          _TamperingNotesDao(
            database,
            tamper: (current) => Note(
              id: current.id,
              title: current.title,
              content: current.content,
              createdAt: current.createdAt,
              updatedAt: current.updatedAt,
            ),
          ),
          journal: database.domainActionJournalDao,
          clock: () => journalNow,
        );

        await expectLater(
          service.softDeleteNote(note.id, journal: context()),
          throwsStateError,
        );

        expect((await database.notesDao.findById(note.id))?.deletedAt, isNull);
        expect(
          await database.domainActionJournalDao.getForTask(taskId),
          isEmpty,
        );
      },
    );
  });

  group('journaled reversal', () {
    late NotesService journalService;
    late NotesService seeder;
    late String taskId;
    late DateTime currentTime;

    setUp(() async {
      currentTime = DateTime.utc(2026, 1, 1, 12);
      final workspace = await WorkspaceRepository(database.workspaceDao)
          .add(name: 'Workspace', rootUri: 'content://tree/workspace');
      final task = await AgentTaskRepository(database.agentTaskDao)
          .create(userRequest: 'Reversal test', workspaceId: workspace.id);
      taskId = task.id;
      journalService = NotesService(
        database.notesDao,
        journal: database.domainActionJournalDao,
        clock: () => currentTime,
      );
      seeder = NotesService(database.notesDao, clock: () => currentTime);
    });

    JournalContext context() => JournalContext(taskId: taskId);

    void advance() => currentTime = currentTime.add(const Duration(minutes: 1));

    Future<DomainActionJournalEntry> latestEntry() async {
      final entries = await database.domainActionJournalDao.getForTask(taskId);
      return entries.last;
    }

    NoteState stateOf(String? json) =>
        NoteState.fromJson(jsonDecode(json!) as Map<String, Object?>);

    group('reverseCreatedNote', () {
      test('permanently deletes the task-created note', () async {
        final note = await journalService.createNote(
          content: 'Body',
          journal: context(),
        );
        final entry = await latestEntry();

        final outcome = await journalService.reverseCreatedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
        );

        expect(outcome, NoteReversalOutcome.restored);
        expect(await database.notesDao.findById(note.id), isNull);
      });

      test('reports a missing note as target missing', () async {
        final note = await journalService.createNote(
          content: 'Body',
          journal: context(),
        );
        final entry = await latestEntry();
        await database.notesDao.permanentlyDeleteNote(note.id);

        final outcome = await journalService.reverseCreatedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
        );

        expect(outcome, NoteReversalOutcome.targetMissing);
      });

      test('keeps a note the user changed', () async {
        final note = await journalService.createNote(
          content: 'Body',
          journal: context(),
        );
        final entry = await latestEntry();
        advance();
        await seeder.updateNote(note.id, content: 'User changed');

        final outcome = await journalService.reverseCreatedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
        );

        expect(outcome, NoteReversalOutcome.stateChanged);
        expect(
          (await database.notesDao.findById(note.id))?.content,
          'User changed',
        );
      });
    });

    group('reverseUpdatedNote', () {
      test('restores the complete prior state', () async {
        final note = await journalService.createNote(
          title: 'Before',
          content: 'Old',
          journal: context(),
        );
        advance();
        final updated = await journalService.updateNote(
          note.id,
          title: 'After',
          content: 'New',
          journal: context(),
        );
        final entry = await latestEntry();
        final prior = stateOf(entry.priorStateJson);
        final expected = stateOf(entry.expectedStateJson);
        expect(expected.matches(updated), isTrue);

        final outcome = await journalService.reverseUpdatedNote(
          note.id,
          expected: expected,
          prior: prior,
        );

        expect(outcome, NoteReversalOutcome.restored);
        final restored = (await database.notesDao.findById(note.id))!;
        expect(prior.matches(restored), isTrue);
        expect(restored.title, 'Before');
        expect(restored.content, 'Old');
        expect(
          restored.createdAt.millisecondsSinceEpoch,
          note.createdAt.millisecondsSinceEpoch,
        );
      });

      test('keeps a newer user change', () async {
        final note = await journalService.createNote(
          content: 'Before',
          journal: context(),
        );
        advance();
        await journalService.updateNote(
          note.id,
          content: 'After',
          journal: context(),
        );
        final entry = await latestEntry();
        advance();
        await seeder.updateNote(note.id, content: 'User edit');

        final outcome = await journalService.reverseUpdatedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
          prior: stateOf(entry.priorStateJson),
        );

        expect(outcome, NoteReversalOutcome.stateChanged);
        expect(
          (await database.notesDao.findById(note.id))?.content,
          'User edit',
        );
      });

      test('reports an already restored note as already reversed', () async {
        final note = await journalService.createNote(
          content: 'Before',
          journal: context(),
        );
        advance();
        await journalService.updateNote(
          note.id,
          content: 'After',
          journal: context(),
        );
        final entry = await latestEntry();
        final prior = stateOf(entry.priorStateJson);
        await database.notesDao.updateNote(
          note.id,
          title: Value(prior.title),
          content: Value(prior.content),
          updatedAt: prior.updatedAt,
        );

        final outcome = await journalService.reverseUpdatedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
          prior: prior,
        );

        expect(outcome, NoteReversalOutcome.alreadyReversed);
      });

      test('reports a missing note as target missing', () async {
        final note = await journalService.createNote(
          content: 'Before',
          journal: context(),
        );
        advance();
        await journalService.updateNote(
          note.id,
          content: 'After',
          journal: context(),
        );
        final entry = await latestEntry();
        await database.notesDao.softDeleteNote(note.id, deletedAt: currentTime);
        await database.notesDao.permanentlyDeleteNote(note.id);

        final outcome = await journalService.reverseUpdatedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
          prior: stateOf(entry.priorStateJson),
        );

        expect(outcome, NoteReversalOutcome.targetMissing);
      });

      test('rolls back when post-restore verification fails', () async {
        final note = await journalService.createNote(
          content: 'Before',
          journal: context(),
        );
        advance();
        await journalService.updateNote(
          note.id,
          content: 'After',
          journal: context(),
        );
        final entry = await latestEntry();
        final prior = stateOf(entry.priorStateJson);
        final expected = stateOf(entry.expectedStateJson);
        final tampering = NotesService(
          _TamperingNotesDao(
            database,
            tamper: (current) => Note(
              id: current.id,
              title: current.title,
              content: 'tampered',
              createdAt: current.createdAt,
              updatedAt: current.updatedAt,
            ),
          ),
        );

        await expectLater(
          tampering.reverseUpdatedNote(
            note.id,
            expected: expected,
            prior: prior,
          ),
          throwsStateError,
        );

        final stored = (await database.notesDao.findById(note.id))!;
        expect(expected.matches(stored), isTrue);
      });
    });

    group('reverseDeletedNote', () {
      test('restores the complete prior state', () async {
        final note = await journalService.createNote(
          title: 'Keep',
          content: 'Body',
          journal: context(),
        );
        advance();
        await journalService.softDeleteNote(note.id, journal: context());
        final entry = await latestEntry();
        final prior = stateOf(entry.priorStateJson);
        final expected = stateOf(entry.expectedStateJson);
        expect(expected.deletedAt, isNotNull);

        final outcome = await journalService.reverseDeletedNote(
          note.id,
          expected: expected,
          prior: prior,
        );

        expect(outcome, NoteReversalOutcome.restored);
        final restored = (await database.notesDao.findById(note.id))!;
        expect(prior.matches(restored), isTrue);
        expect(restored.deletedAt, isNull);
        expect(restored.title, 'Keep');
      });

      test('keeps a newer user change', () async {
        final note = await journalService.createNote(
          content: 'Body',
          journal: context(),
        );
        advance();
        await journalService.softDeleteNote(note.id, journal: context());
        final entry = await latestEntry();
        advance();
        await seeder.restoreNote(note.id);
        await seeder.updateNote(note.id, content: 'User edit');

        final outcome = await journalService.reverseDeletedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
          prior: stateOf(entry.priorStateJson),
        );

        expect(outcome, NoteReversalOutcome.stateChanged);
        expect(
          (await database.notesDao.findById(note.id))?.content,
          'User edit',
        );
      });

      test('reports an already restored note as already reversed', () async {
        final note = await journalService.createNote(
          content: 'Body',
          journal: context(),
        );
        advance();
        await journalService.softDeleteNote(note.id, journal: context());
        final entry = await latestEntry();
        final prior = stateOf(entry.priorStateJson);
        await database.notesDao.restoreNote(
          note.id,
          updatedAt: prior.updatedAt,
        );

        final outcome = await journalService.reverseDeletedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
          prior: prior,
        );

        expect(outcome, NoteReversalOutcome.alreadyReversed);
      });

      test('reports a missing note as target missing', () async {
        final note = await journalService.createNote(
          content: 'Body',
          journal: context(),
        );
        advance();
        await journalService.softDeleteNote(note.id, journal: context());
        final entry = await latestEntry();
        await database.notesDao.permanentlyDeleteNote(note.id);

        final outcome = await journalService.reverseDeletedNote(
          note.id,
          expected: stateOf(entry.expectedStateJson),
          prior: stateOf(entry.priorStateJson),
        );

        expect(outcome, NoteReversalOutcome.targetMissing);
      });
    });
  });

  group('a title taken from the text', () {
    const limit = NotesService.maxTitleLength;

    test('keeps a first line of exactly the limit', () {
      expect(
        NotesService.titleFromContent('${'a' * limit}\nmore'),
        'a' * limit,
      );
    });

    test('shortens a longer first line when creating a note', () async {
      final note = await service.createNote(content: 'a' * (limit + 1));

      expect(note.title, 'a' * limit);
      expect(note.content, 'a' * (limit + 1));
    });

    test('never splits an emoji at the cut', () {
      const family = '👨‍👩‍👧';
      final title = NotesService.titleFromContent(
        '${'a' * (limit - 1)}$family',
      );

      expect(title, 'a' * (limit - 1));
    });

    test('does not shorten a typed title', () async {
      await expectLater(
        service.createNote(title: 'a' * (limit + 1), content: ''),
        throwsArgumentError,
      );
    });
  });
}

class _FailingNotesDao extends NotesDao {
  _FailingNotesDao(super.db);

  @override
  Future<void> insertNote(NotesCompanion note) {
    throw StateError('note insert failed');
  }

  @override
  Future<int> updateNote(
    String id, {
    Value<String> title = const Value.absent(),
    Value<String> content = const Value.absent(),
    Value<String?> richContent = const Value.absent(),
    Value<DateTime?> pinnedAt = const Value.absent(),
    required DateTime updatedAt,
  }) {
    throw StateError('note update failed');
  }

  @override
  Future<int> softDeleteNote(String id, {required DateTime deletedAt}) {
    throw StateError('note delete failed');
  }
}

class _FailingJournalDao extends DomainActionJournalDao {
  _FailingJournalDao(super.db);

  @override
  Future<void> insertEntry(DomainActionJournalCompanion entry) {
    throw StateError('journal insert failed');
  }
}

/// Corrupts reads that happen after a write, to prove post-write verification
/// rejects unexpected persisted values.
class _TamperingNotesDao extends NotesDao {
  _TamperingNotesDao(super.db, {required this.tamper});

  final Note Function(Note note) tamper;
  bool _afterWrite = false;

  @override
  Future<void> insertNote(NotesCompanion note) async {
    await super.insertNote(note);
    _afterWrite = true;
  }

  @override
  Future<int> updateNote(
    String id, {
    Value<String> title = const Value.absent(),
    Value<String> content = const Value.absent(),
    Value<String?> richContent = const Value.absent(),
    Value<DateTime?> pinnedAt = const Value.absent(),
    required DateTime updatedAt,
  }) async {
    final rows = await super.updateNote(
      id,
      title: title,
      content: content,
      richContent: richContent,
      pinnedAt: pinnedAt,
      updatedAt: updatedAt,
    );
    _afterWrite = true;
    return rows;
  }

  @override
  Future<int> softDeleteNote(String id, {required DateTime deletedAt}) async {
    final rows = await super.softDeleteNote(id, deletedAt: deletedAt);
    _afterWrite = true;
    return rows;
  }

  @override
  Future<Note?> findById(String id) async {
    final note = await super.findById(id);
    if (note != null && _afterWrite) {
      return tamper(note);
    }
    return note;
  }
}
