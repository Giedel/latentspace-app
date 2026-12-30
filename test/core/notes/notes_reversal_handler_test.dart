import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/notes_dao.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/notes/note_document.dart';
import 'package:latentspace/core/notes/note_state.dart';
import 'package:latentspace/core/notes/notes_reversal_handler.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/reversal/journal_reversal_service.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';

import '../../helpers/reversal_test_doubles.dart';
import '../../helpers/test_database.dart';

/// Notes DAO whose update always fails, to prove errors are contained.
class _ThrowingNotesDao extends NotesDao {
  _ThrowingNotesDao(super.db);

  @override
  Future<int> updateNote(
    String id, {
    Value<String> title = const Value.absent(),
    Value<String> content = const Value.absent(),
    Value<String?> richContent = const Value.absent(),
    Value<DateTime?> pinnedAt = const Value.absent(),
    required DateTime updatedAt,
  }) {
    throw StateError('RAW_SECRET_DAO');
  }
}

/// A journal entry that is not backed by the database, for validation tests.
DomainActionJournalEntry _entry({
  String id = 'journal-1',
  String taskId = 'task-1',
  String domain = 'notes',
  String action = 'update',
  String targetId = 'note-1',
  String? priorStateJson,
  String expectedStateJson = '{}',
  String status = JournalEntryStatus.pending,
}) {
  return DomainActionJournalEntry(
    id: id,
    taskId: taskId,
    domain: domain,
    action: action,
    targetId: targetId,
    priorStateJson: priorStateJson,
    expectedStateJson: expectedStateJson,
    status: status,
    attempts: 0,
    creationOrder: 1,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  late AppDatabase database;
  late NotesService journalService;
  late NotesService seeder;
  late NotesReversalHandler handler;
  late String taskId;
  late DateTime currentTime;

  setUp(() async {
    database = createTestDatabase();
    currentTime = DateTime.utc(2026, 1, 1, 12);
    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Workspace', rootUri: 'content://tree/workspace');
    final task = await AgentTaskRepository(database.agentTaskDao)
        .create(userRequest: 'Notes reversal', workspaceId: workspace.id);
    taskId = task.id;
    journalService = NotesService(
      database.notesDao,
      journal: database.domainActionJournalDao,
      clock: () => currentTime,
    );
    seeder = NotesService(database.notesDao, clock: () => currentTime);
    handler = NotesReversalHandler(journalService);
  });

  tearDown(() async {
    await database.close();
  });

  test('undoing an update brings formatting and the pin back', () async {
    final document = NoteDocument.fromMarkdown('**Pack** light');
    final note = await seeder.createNote(
      content: document.plainText,
      richContent: document.toDelta(),
    );
    final pinned = await seeder.updateNote(note.id, isPinned: true);
    currentTime = currentTime.add(const Duration(minutes: 1));
    await journalService.updateNote(
      note.id,
      content: 'Plain',
      isPinned: false,
      journal: JournalContext(taskId: taskId),
    );

    final entry =
        (await database.select(database.domainActionJournal).get()).single;
    final result = await handler.reverse(entry);

    expect(result.outcome, ReversalOutcome.reversed);
    final restored = (await seeder.getActiveNote(note.id))!;
    expect(restored.content, 'Pack light');
    expect(restored.richContent, note.richContent);
    expect(restored.pinnedAt, pinned.pinnedAt);
  });

  void advance() => currentTime = currentTime.add(const Duration(minutes: 1));

  JournalContext context() => JournalContext(taskId: taskId);

  Future<DomainActionJournalEntry> latestEntry() async {
    final entries = await database.domainActionJournalDao.getForTask(taskId);
    return entries.last;
  }

  NoteState stateOf(String? json) =>
      NoteState.fromJson(jsonDecode(json!) as Map<String, Object?>);

  group('declarations', () {
    test('owns the notes domain and supports only journaled writes', () {
      expect(handler.domain, 'notes');
      expect(handler.supports(_entry(action: 'create')), isTrue);
      expect(handler.supports(_entry(action: 'update')), isTrue);
      expect(handler.supports(_entry(action: 'delete')), isTrue);
      expect(handler.supports(_entry(action: 'read')), isFalse);
    });
  });

  group('outcome mapping', () {
    test('a reversed create is reported as reversed', () async {
      final note = await journalService.createNote(
        content: 'Body',
        journal: context(),
      );

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      expect(await database.notesDao.findById(note.id), isNull);
    });

    test('a missing created note is reported as already reversed', () async {
      final note = await journalService.createNote(
        content: 'Body',
        journal: context(),
      );
      final entry = await latestEntry();
      await database.notesDao.permanentlyDeleteNote(note.id);

      final result = await handler.reverse(entry);

      expect(result.outcome, ReversalOutcome.skipped);
      expect(result.reasonCode, 'already_reversed');
    });

    test('a changed created note is reported as state changed', () async {
      final note = await journalService.createNote(
        content: 'Body',
        journal: context(),
      );
      final entry = await latestEntry();
      advance();
      await seeder.updateNote(note.id, content: 'User changed');

      final result = await handler.reverse(entry);

      expect(result.outcome, ReversalOutcome.skipped);
      expect(result.reasonCode, 'state_changed');
      expect(
        (await database.notesDao.findById(note.id))?.content,
        'User changed',
      );
    });

    test('a reversed update restores the prior state', () async {
      final note = await journalService.createNote(
        title: 'Before',
        content: 'Old',
        journal: context(),
      );
      advance();
      await journalService.updateNote(
        note.id,
        title: 'After',
        content: 'New',
        journal: context(),
      );
      final entry = await latestEntry();

      final result = await handler.reverse(entry);

      expect(result.outcome, ReversalOutcome.reversed);
      final restored = (await database.notesDao.findById(note.id))!;
      expect(restored.title, 'Before');
      expect(restored.content, 'Old');
    });

    test(
      'an update already at prior state is reported as already reversed',
      () async {
        final note = await seeder.createNote(content: 'Before');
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

        final result = await handler.reverse(entry);

        expect(result.outcome, ReversalOutcome.skipped);
        expect(result.reasonCode, 'already_reversed');
      },
    );

    test('a missing updated note is reported as failed', () async {
      final note = await seeder.createNote(content: 'Before');
      advance();
      await journalService.updateNote(
        note.id,
        content: 'After',
        journal: context(),
      );
      final entry = await latestEntry();
      await database.notesDao.softDeleteNote(note.id, deletedAt: currentTime);
      await database.notesDao.permanentlyDeleteNote(note.id);

      final result = await handler.reverse(entry);

      expect(result.outcome, ReversalOutcome.failed);
      expect(result.reasonCode, 'target_missing');
    });

    test('a reversed delete restores the prior state', () async {
      final note = await journalService.createNote(
        title: 'Keep',
        content: 'Body',
        journal: context(),
      );
      advance();
      await journalService.softDeleteNote(note.id, journal: context());

      final result = await handler.reverse(await latestEntry());

      expect(result.outcome, ReversalOutcome.reversed);
      final restored = (await database.notesDao.findById(note.id))!;
      expect(restored.deletedAt, isNull);
      expect(restored.title, 'Keep');
    });

    test('a delete already restored is reported as already reversed', () async {
      final note = await seeder.createNote(content: 'Body');
      advance();
      await journalService.softDeleteNote(note.id, journal: context());
      final entry = await latestEntry();
      final prior = stateOf(entry.priorStateJson);
      await database.notesDao.restoreNote(note.id, updatedAt: prior.updatedAt);

      final result = await handler.reverse(entry);

      expect(result.outcome, ReversalOutcome.skipped);
      expect(result.reasonCode, 'already_reversed');
    });

    test('a missing deleted note is reported as failed', () async {
      final note = await seeder.createNote(content: 'Body');
      advance();
      await journalService.softDeleteNote(note.id, journal: context());
      final entry = await latestEntry();
      await database.notesDao.permanentlyDeleteNote(note.id);

      final result = await handler.reverse(entry);

      expect(result.outcome, ReversalOutcome.failed);
      expect(result.reasonCode, 'target_missing');
    });
  });

  group('invalid journal state', () {
    late Note note;
    late Map<String, Object?> active;

    setUp(() async {
      note = await seeder.createNote(title: 'Safe', content: 'Untouched');
      active = NoteState.fromNote(note).toJson();
    });

    Future<ReversalResult> reverseEntry({
      String domain = 'notes',
      String action = 'update',
      String? targetId,
      String? priorStateJson,
      String expectedStateJson = '',
    }) async {
      await database.domainActionJournalDao.insertEntry(
        journalEntry(
          id: 'invalid',
          taskId: taskId,
          domain: domain,
          action: action,
          targetId: targetId ?? note.id,
          priorStateJson: priorStateJson,
          expectedStateJson: expectedStateJson.isEmpty
              ? jsonEncode(active)
              : expectedStateJson,
        ),
      );
      final entry = (await database.domainActionJournalDao.findById(
        'invalid',
      ))!;
      return handler.reverse(entry);
    }

    Future<void> expectNoteUntouched() async {
      final stored = (await database.notesDao.findById(note.id))!;
      expect(stored.title, 'Safe');
      expect(stored.content, 'Untouched');
    }

    test('rejects a foreign domain', () async {
      final result = await reverseEntry(domain: 'calendar');

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects an unsupported action', () async {
      final result = await reverseEntry(
        action: 'read',
        priorStateJson: jsonEncode(active),
      );

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects an empty target id', () async {
      final result = await reverseEntry(targetId: '');

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects malformed state JSON', () async {
      final result = await reverseEntry(expectedStateJson: 'not json');

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects a state id that differs from the target', () async {
      final other = {...active, 'id': 'another-note'};

      final result = await reverseEntry(expectedStateJson: jsonEncode(other));

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects a create entry that has a prior state', () async {
      final result = await reverseEntry(
        action: 'create',
        priorStateJson: jsonEncode(active),
      );

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects an update entry without a prior state', () async {
      final result = await reverseEntry();

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects an update entry whose expected state is deleted', () async {
      final deleted = {...active, 'deletedAt': '2026-01-02T00:00:00.000Z'};

      final result = await reverseEntry(
        priorStateJson: jsonEncode(active),
        expectedStateJson: jsonEncode(deleted),
      );

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test('rejects a delete entry whose expected state is active', () async {
      final result = await reverseEntry(
        action: 'delete',
        priorStateJson: jsonEncode(active),
      );

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });

    test(
      'rejects an update entry whose prior state has a different note id',
      () async {
        final prior = {...active, 'id': 'another-note'};

        final result = await reverseEntry(priorStateJson: jsonEncode(prior));

        expect(result.reasonCode, 'invalid_state');
        final stored = (await database.notesDao.findById(note.id))!;
        expect(stored.title, 'Safe');
        expect(stored.content, 'Untouched');
      },
    );

    test(
      'rejects a delete entry whose prior state has a different note id',
      () async {
        await seeder.softDeleteNote(note.id);
        final deleted = (await database.notesDao.findById(note.id))!;
        final expected = jsonEncode(NoteState.fromNote(deleted).toJson());
        final prior = {...active, 'id': 'another-note'};

        final result = await reverseEntry(
          action: 'delete',
          priorStateJson: jsonEncode(prior),
          expectedStateJson: expected,
        );

        expect(result.reasonCode, 'invalid_state');
        final stored = (await database.notesDao.findById(note.id))!;
        expect(stored.title, 'Safe');
        expect(stored.content, 'Untouched');
        expect(stored.deletedAt, isNotNull);
      },
    );

    test('rejects states with different note identities', () async {
      final prior = {...active, 'createdAt': '2025-12-31T00:00:00.000Z'};

      final result = await reverseEntry(
        priorStateJson: jsonEncode(prior),
        expectedStateJson: jsonEncode(active),
      );

      expect(result.reasonCode, 'invalid_state');
      await expectNoteUntouched();
    });
  });

  group('unexpected errors', () {
    test('are reported safely without raw exception text', () async {
      final note = await seeder.createNote(content: 'Before');
      advance();
      await journalService.updateNote(
        note.id,
        content: 'After',
        journal: context(),
      );
      final entry = await latestEntry();
      final throwingHandler = NotesReversalHandler(
        NotesService(_ThrowingNotesDao(database)),
      );

      final result = await throwingHandler.reverse(entry);

      expect(result.outcome, ReversalOutcome.failed);
      expect(result.reasonCode, 'reversal_error');
      expect(result.safeMessage, isNot(contains('RAW_SECRET_DAO')));
      expect(result.safeMessage, isNot(contains('After')));
      expect(await database.notesDao.findById(note.id), isNotNull);
    });
  });

  group('integration with JournalReversalService', () {
    JournalReversalService service() => JournalReversalService(
      journal: database.domainActionJournalDao,
      reports: database.reversalFailureReportDao,
      handlers: ReversalHandlerRegistry([handler]),
    );

    test('reverses create, update, and delete newest-first', () async {
      final note = await journalService.createNote(
        title: 'A',
        content: 'one',
        journal: context(),
      );
      advance();
      await journalService.updateNote(
        note.id,
        content: 'two',
        journal: context(),
      );
      advance();
      await journalService.softDeleteNote(note.id, journal: context());
      expect(
        await database.domainActionJournalDao.getForTask(taskId),
        hasLength(3),
      );

      final summary = await service().reverseTaskActions(taskId: taskId);

      expect(summary.reversed, 3);
      expect(summary.skipped, 0);
      expect(summary.failed, 0);
      expect(summary.unresolved, 0);
      // Only newest-first reversal leaves no note behind: the create reversal
      // must run after the delete and update reversals restored its state.
      expect(await database.notesDao.findById(note.id), isNull);
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
      expect(
        await database.reversalFailureReportDao.getForTask(taskId),
        isEmpty,
      );
    });

    test('keeps a user-changed note and reports the skipped action', () async {
      final note = await seeder.createNote(content: 'one');
      advance();
      await journalService.updateNote(
        note.id,
        content: 'two',
        journal: context(),
      );
      advance();
      await seeder.updateNote(note.id, content: 'user edit');

      final summary = await service().reverseTaskActions(taskId: taskId);

      expect(summary.skipped, 1);
      expect(summary.reversed, 0);
      expect((await database.notesDao.findById(note.id))?.content, 'user edit');
      final report = (await database.reversalFailureReportDao.getForTask(
        taskId,
      )).single;
      expect(report.outcome, 'skipped');
      expect(report.reasonCode, 'state_changed');
    });

    test('reports an already reversed action without writing again', () async {
      final note = await seeder.createNote(content: 'one');
      advance();
      await journalService.updateNote(
        note.id,
        content: 'two',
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

      final summary = await service().reverseTaskActions(taskId: taskId);

      expect(summary.skipped, 1);
      expect((await database.notesDao.findById(note.id))?.content, 'one');
    });
  });

  group('explicit recovery', () {
    JournalReversalService service() => JournalReversalService(
      journal: database.domainActionJournalDao,
      reports: database.reversalFailureReportDao,
      handlers: ReversalHandlerRegistry([handler]),
    );

    test('recovers a failed update and restores the prior note', () async {
      final note = await journalService.createNote(
        title: 'Before',
        content: 'Old',
        journal: context(),
      );
      advance();
      await journalService.updateNote(
        note.id,
        title: 'After',
        content: 'New',
        journal: context(),
      );
      final entry = await latestEntry();
      await database.domainActionJournalDao.updateStatus(
        entry.id,
        status: JournalEntryStatus.failed,
      );

      final summary = await service().recoverTaskActions(taskId: taskId);

      expect(summary.reversed, 1);
      final restored = (await database.notesDao.findById(note.id))!;
      expect(restored.title, 'Before');
      expect(restored.content, 'Old');
      expect(await database.domainActionJournalDao.findById(entry.id), isNull);
    });

    test('recovers an interrupted reversing update', () async {
      final note = await seeder.createNote(content: 'Before');
      advance();
      await journalService.updateNote(
        note.id,
        content: 'After',
        journal: context(),
      );
      final entry = await latestEntry();
      await database.domainActionJournalDao.updateStatus(
        entry.id,
        status: JournalEntryStatus.reversing,
      );

      final summary = await service().recoverTaskActions(taskId: taskId);

      expect(summary.reversed, 1);
      expect((await database.notesDao.findById(note.id))?.content, 'Before');
      expect(await database.domainActionJournalDao.findById(entry.id), isNull);
    });
  });
}
