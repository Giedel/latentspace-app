import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/notes/create_note_tool.dart';
import 'package:latentspace/core/ai/agent/tools/notes/delete_note_tool.dart';
import 'package:latentspace/core/ai/agent/tools/notes/notes_tool_support.dart';
import 'package:latentspace/core/ai/agent/tools/notes/notes_tools.dart';
import 'package:latentspace/core/ai/agent/tools/notes/read_note_tool.dart';
import 'package:latentspace/core/ai/agent/tools/notes/update_note_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/notes/notes_service.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late NotesService service;
  late DateTime now;
  late String taskId;

  setUp(() async {
    database = createTestDatabase();
    now = DateTime.utc(2026, 1, 1, 12);
    service = NotesService(
      database.notesDao,
      journal: database.domainActionJournalDao,
      clock: () => now,
    );
    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Workspace', rootUri: 'content://tree/workspace');
    final task = await AgentTaskRepository(database.agentTaskDao)
        .create(userRequest: 'Notes tool test', workspaceId: workspace.id);
    taskId = task.id;
  });

  tearDown(() async {
    await database.close();
  });

  ToolExecutor executorWith(AgentTool tool) =>
      ToolExecutor(registry: ToolRegistry()..register(tool));

  Future<void> expectInvalid(AgentTool tool, Map<String, Object?> arguments) {
    return expectLater(
      executorWith(tool).execute(
        toolName: tool.name,
        arguments: arguments,
        context: ToolContext(taskId: taskId),
      ),
      throwsA(isA<ToolValidationException>()),
    );
  }

  group('create_note', () {
    test('creates a note and returns a bounded summary', () async {
      final result = await CreateNoteTool(service).execute(
        ToolContext(taskId: taskId),
        const {'title': '  Groceries  ', 'content': 'Milk and eggs'},
      );
      final output = result.toJson();

      expect(output['id'], isA<String>());
      expect(output['title'], 'Groceries');
      expect(output['updated_at'], isA<String>());
      expect(output['created'], isTrue);
      expect(output['untrusted_content_notice'], isNotEmpty);
      expect(output.containsKey('content'), isFalse);

      final stored = await database.notesDao.findById(output['id']! as String);
      expect(stored, isNotNull);
      expect(stored!.title, 'Groceries');
      expect(stored.content, 'Milk and eggs');
    });

    test('derives the title from the first content line', () async {
      final result = await CreateNoteTool(service).execute(
        ToolContext(taskId: taskId),
        const {'content': 'Shopping list\nMilk'},
      );

      expect(result.toJson()['title'], 'Shopping list');
    });

    test('creates separate notes for identical content', () async {
      final first = await CreateNoteTool(service).execute(
        ToolContext(taskId: taskId),
        const {'title': 'Same', 'content': 'Duplicate body'},
      );
      final second = await CreateNoteTool(service).execute(
        ToolContext(taskId: taskId),
        const {'title': 'Same', 'content': 'Duplicate body'},
      );

      expect(first.toJson()['id'], isNot(second.toJson()['id']));
      expect(await database.notesDao.getActiveNotes(), hasLength(2));
    });

    test('accepts empty content when an explicit title is supplied', () async {
      final result = await CreateNoteTool(service).execute(
        ToolContext(taskId: taskId),
        const {'title': 'Title only', 'content': ''},
      );

      expect(result.toJson()['title'], 'Title only');
    });

    test('rejects empty content without a title', () async {
      await expectLater(
        CreateNoteTool(service)
            .execute(ToolContext(taskId: taskId), const {'content': ''}),
        throwsA(isA<ToolValidationException>()),
      );
      expect(await database.notesDao.getActiveNotes(), isEmpty);
    });

    test('accepts a 200-character title and rejects 201', () async {
      final tool = CreateNoteTool(service);
      await executorWith(tool).execute(
        toolName: tool.name,
        arguments: {'title': 'a' * 200, 'content': 'Body'},
        context: ToolContext(taskId: taskId),
        approvalState: ApprovalState.approved,
      );
      await expectInvalid(tool, {'title': 'a' * 201, 'content': 'Body'});
    });

    test('rejects a blank title', () async {
      await expectLater(
        CreateNoteTool(service).execute(ToolContext(taskId: taskId), const {
          'title': '   ',
          'content': 'Body',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('accepts 8000 content characters and rejects 8001', () async {
      final tool = CreateNoteTool(service);
      await executorWith(tool).execute(
        toolName: tool.name,
        arguments: {
          'title': 'Long',
          'content': 'x' * NotesToolSupport.maxWriteContentLength,
        },
        context: ToolContext(taskId: taskId),
        approvalState: ApprovalState.approved,
      );
      await expectInvalid(tool, {
        'title': 'Long',
        'content': 'x' * (NotesToolSupport.maxWriteContentLength + 1),
      });
    });

    test('rejects missing, mistyped, and unknown arguments', () async {
      final tool = CreateNoteTool(service);
      await expectInvalid(tool, const {});
      await expectInvalid(tool, const {'content': 1});
      await expectInvalid(tool, const {'content': 'Body', 'title': 1});
      await expectInvalid(tool, const {'content': 'Body', 'extra': true});
    });
  });

  group('update_note', () {
    late Note note;

    setUp(() async {
      note = await service.createNote(title: 'Old', content: 'Old body');
    });

    test('updates the title only', () async {
      final result = await UpdateNoteTool(service).execute(
        ToolContext(taskId: taskId),
        {'id': note.id, 'title': '  New  '},
      );
      final output = result.toJson();

      expect(output['title'], 'New');
      expect(output['updated'], isTrue);
      expect(output['untrusted_content_notice'], isNotEmpty);
      expect(output.containsKey('content'), isFalse);
      final stored = await database.notesDao.findById(note.id);
      expect(stored!.title, 'New');
      expect(stored.content, 'Old body');
    });

    test('updates the content only', () async {
      final result = await UpdateNoteTool(service).execute(
        ToolContext(taskId: taskId),
        {'id': note.id, 'content': 'New body'},
      );

      expect(result.toJson()['title'], 'Old');
      final stored = await database.notesDao.findById(note.id);
      expect(stored!.content, 'New body');
    });

    test('updates title and content together', () async {
      await UpdateNoteTool(service).execute(ToolContext(taskId: taskId), {
        'id': note.id,
        'title': 'Both',
        'content': 'Both body',
      });

      final stored = await database.notesDao.findById(note.id);
      expect(stored!.title, 'Both');
      expect(stored.content, 'Both body');
    });

    test('accepts empty content to clear the note', () async {
      await UpdateNoteTool(service)
          .execute(ToolContext(taskId: taskId), {'id': note.id, 'content': ''});

      final stored = await database.notesDao.findById(note.id);
      expect(stored!.content, isEmpty);
    });

    test(
      'rejects an update with no fields before calling the service',
      () async {
        final counting = _CountingNotesService(
          database.notesDao,
          journal: database.domainActionJournalDao,
        );
        expect(
          () =>
              UpdateNoteTool(counting)
                  .execute(ToolContext(taskId: taskId), {'id': note.id}),
          throwsA(isA<ToolValidationException>()),
        );
        expect(counting.updateCalls, 0);
      },
    );

    test('rejects missing and deleted notes safely', () async {
      await expectLater(
        UpdateNoteTool(service).execute(ToolContext(taskId: taskId), {
          'id': 'missing',
          'title': 'Title',
        }),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            isNot(contains('does not exist')),
          ),
        ),
      );

      await service.softDeleteNote(note.id);
      await expectLater(
        UpdateNoteTool(service).execute(ToolContext(taskId: taskId), {
          'id': note.id,
          'title': 'Title',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('rejects a blank title and leaves the note unchanged', () async {
      await expectLater(
        UpdateNoteTool(
          service,
        ).execute(ToolContext(taskId: taskId), {'id': note.id, 'title': '   '}),
        throwsA(isA<ToolValidationException>()),
      );

      final stored = await database.notesDao.findById(note.id);
      expect(stored!.title, 'Old');
    });

    test('rejects invalid ids', () async {
      final tool = UpdateNoteTool(service);
      await expectInvalid(tool, const {'title': 'x'});
      await expectInvalid(tool, const {'id': 1, 'title': 'x'});
      await expectInvalid(tool, {'id': 'x' * 65, 'title': 'x'});
      await expectInvalid(tool, const {'id': 'x', 'title': 'x', 'extra': 1});
    });

    test('rejects an empty id', () {
      expect(
        () => UpdateNoteTool(service)
            .execute(ToolContext(taskId: taskId), {'id': '   ', 'title': 'x'}),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('accepts 8000 content characters and rejects 8001', () async {
      final tool = UpdateNoteTool(service);
      await executorWith(tool).execute(
        toolName: tool.name,
        arguments: {
          'id': note.id,
          'content': 'x' * NotesToolSupport.maxWriteContentLength,
        },
        context: ToolContext(taskId: taskId),
        approvalState: ApprovalState.approved,
      );
      await expectInvalid(tool, {
        'id': note.id,
        'content': 'x' * (NotesToolSupport.maxWriteContentLength + 1),
      });
    });

    test('rejects a 201-character title', () async {
      await expectInvalid(UpdateNoteTool(service), {
        'id': note.id,
        'title': 'a' * 201,
      });
    });
  });

  group('shared write-tool behavior', () {
    test('registers all Notes tools with the approved risks', () {
      final tools = createNotesTools(service);
      final byName = {for (final tool in tools) tool.name: tool};

      expect(byName.keys, [
        'list_notes',
        'search_notes',
        'read_note',
        'create_note',
        'update_note',
        'delete_note',
      ]);
      for (final name in ['create_note', 'update_note', 'delete_note']) {
        expect(
          byName[name]!.risk,
          name.startsWith('delete_') ? ToolRisk.destructive : ToolRisk.change,
          reason: name,
        );
        expect(byName[name]!.availability.requiredCapabilities, isEmpty);
        expect(byName[name]!.parameterSchema['additionalProperties'], isFalse);
      }
      for (final name in ['list_notes', 'search_notes', 'read_note']) {
        expect(byName[name]!.risk, ToolRisk.safe, reason: name);
      }
    });

    test('exposes no restore or permanent-delete tool', () {
      final names = createNotesTools(service).map((tool) => tool.name);

      expect(names, isNot(contains('restore_note')));
      expect(names, isNot(contains('permanently_delete_note')));
    });
  });

  group('delete_note', () {
    test('soft-deletes an active note and keeps the row', () async {
      final note = await service.createNote(title: 'Temp', content: 'Body');

      final result = await DeleteNoteTool(service)
          .execute(ToolContext(taskId: taskId), {'id': note.id});

      expect(result.toJson(), {
        'id': note.id,
        'title': 'Temp',
        'deleted': true,
      });
      final stored = await database.notesDao.findById(note.id);
      expect(stored, isNotNull);
      expect(stored!.deletedAt, isNotNull);
      expect(await service.getActiveNote(note.id), isNull);
      expect((await service.listDeletedNotes()).map((n) => n.id), [note.id]);
    });

    test('rejects a missing note with a clear message', () async {
      await expectLater(
        DeleteNoteTool(service)
            .execute(ToolContext(taskId: taskId), {'id': 'missing'}),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            'Note not found or no longer active',
          ),
        ),
      );
    });

    test('rejects an already-deleted note and repeated deletion', () async {
      final note = await service.createNote(title: 'Temp', content: 'Body');
      await DeleteNoteTool(service)
          .execute(ToolContext(taskId: taskId), {'id': note.id});

      await expectLater(
        DeleteNoteTool(service)
            .execute(ToolContext(taskId: taskId), {'id': note.id}),
        throwsA(isA<ToolExecutionException>()),
      );
      expect(await database.notesDao.findById(note.id), isNotNull);
    });

    test('never permanently deletes', () async {
      final note = await service.createNote(title: 'Keep', content: 'Body');
      await DeleteNoteTool(service)
          .execute(ToolContext(taskId: taskId), {'id': note.id});

      expect(await database.notesDao.findById(note.id), isNotNull);
    });

    test('rejects invalid ids', () async {
      final tool = DeleteNoteTool(service);
      await expectInvalid(tool, const {});
      await expectInvalid(tool, const {'id': 1});
      await expectInvalid(tool, {'id': 'x' * 65});
      await expectInvalid(tool, const {'id': 'x', 'extra': true});
    });
  });

  group('cancellation', () {
    test('create_note does not write after cancellation', () async {
      final token = ToolCancellation()..cancel();

      await expectLater(
        CreateNoteTool(service).execute(
          ToolContext(taskId: taskId, cancellation: token),
          const {'content': 'Not written'},
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(await database.notesDao.getActiveNotes(), isEmpty);
    });

    test('update_note does not write after cancellation', () async {
      final note = await service.createNote(content: 'Original');
      final token = ToolCancellation()..cancel();

      await expectLater(
        UpdateNoteTool(service).execute(
          ToolContext(taskId: taskId, cancellation: token),
          {'id': note.id, 'content': 'Changed'},
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect((await database.notesDao.findById(note.id))?.content, 'Original');
    });

    test('delete_note stops between reading and deleting', () async {
      final note = await service.createNote(content: 'Keep me');
      final token = ToolCancellation();
      final cancellingService = _CancellingNotesService(
        database.notesDao,
        onRead: token.cancel,
        journal: database.domainActionJournalDao,
        clock: () => now,
      );

      await expectLater(
        DeleteNoteTool(cancellingService).execute(
          ToolContext(taskId: taskId, cancellation: token),
          {'id': note.id},
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect((await database.notesDao.findById(note.id))?.deletedAt, isNull);
    });
  });

  group('formatting', () {
    const recipe = '# Bread\n- [ ] Flour\n- [x] Salt\n**Bake** it';

    Future<Map<String, Object?>> update(Note note, Object? content) async =>
        (await UpdateNoteTool(service).execute(ToolContext(taskId: taskId), {
          'id': note.id,
          'content': content,
        })).toJson();

    Future<Note> create() async {
      final result = await CreateNoteTool(service)
          .execute(ToolContext(taskId: taskId), {'content': recipe});
      return (await service.getActiveNote('${result.toJson()['id']}'))!;
    }

    test('Markdown becomes formatting, and the text stays plain', () async {
      final note = await create();
      expect(note.title, 'Bread');
      expect(note.content, 'Bread\nFlour\nSalt\nBake it');
      expect(note.richContent, isNotNull);
    });

    test('the model reads Markdown and changes it without loss', () async {
      final note = await create();
      final read = await ReadNoteTool(service)
          .execute(const ToolContext(), {'id': note.id});
      expect(read.toJson()['content'], recipe);

      final done = recipe.replaceFirst('[ ]', '[x]');
      final result = await update(note, done);
      final stored = (await service.getActiveNote(note.id))!;
      expect(NotesToolSupport.readableContent(stored), done);
      expect(result.containsKey('formatting_removed'), isFalse);
    });

    test('says when the formatting is gone', () async {
      final note = await create();
      final result = await update(note, 'Bread\nFlour\nSalt\nBake it');
      expect(result['formatting_removed'], isTrue);
      expect((await service.getActiveNote(note.id))!.richContent, isNull);
    });

    test('text sent back as it was read changes nothing', () async {
      final note = await create();
      final executor = UpdateNoteTool(service);
      await executor.execute(ToolContext(taskId: taskId), {
        'id': note.id,
        'title': 'Loaf',
        'content': recipe,
      });
      final stored = (await service.getActiveNote(note.id))!;
      expect(stored.title, 'Loaf');
      expect(stored.richContent, note.richContent);
    });

    test('a note is pinned and unpinned', () async {
      final note = await create();
      for (final pinned in [true, false]) {
        final result = await UpdateNoteTool(service).execute(
          ToolContext(taskId: taskId),
          {'id': note.id, 'pinned': pinned},
        );
        expect(result.toJson()['pinned'], pinned ? isTrue : isNull);
      }
    });
  });

  group('update_note on a long note', () {
    Future<Note> noteOf(int length) =>
        service.createNote(title: 'Long', content: 'x' * length);
    Future<ToolResult> update(String id, Map<String, Object?> changes) =>
        UpdateNoteTool(service)
            .execute(ToolContext(taskId: taskId), {'id': id, ...changes});

    test('replaces content that can be read in full', () async {
      final note = await noteOf(NotesToolSupport.maxReadContentLength);

      await update(note.id, {'content': 'New'});

      expect((await service.getActiveNote(note.id))!.content, 'New');
    });

    test('refuses to replace content that is only partly readable', () async {
      final note = await noteOf(NotesToolSupport.maxReadContentLength + 1);

      await expectLater(
        update(note.id, {'title': 'Short', 'content': 'New'}),
        throwsA(
          isA<ToolValidationException>().having(
            (e) => e.message,
            'message',
            contains('would lose text'),
          ),
        ),
      );
      final stored = await service.getActiveNote(note.id);
      expect(stored!.content, note.content);
      expect(stored.title, 'Long');
    });

    test('still changes only the title', () async {
      final note = await noteOf(NotesToolSupport.maxReadContentLength + 1);

      await update(note.id, {'title': 'Renamed'});

      final stored = await service.getActiveNote(note.id);
      expect(stored!.title, 'Renamed');
      expect(stored.content, note.content);
    });
  });
}

/// Counts calls so tests can prove an invalid update never reaches the service.
class _CountingNotesService extends NotesService {
  _CountingNotesService(super.dao, {super.journal});

  int updateCalls = 0;

  @override
  Future<Note> updateNote(
    String id, {
    String? title,
    String? content,
    String? richContent,
    bool? isPinned,
    JournalContext? journal,
  }) {
    updateCalls++;
    return super.updateNote(
      id,
      title: title,
      content: content,
      richContent: richContent,
      isPinned: isPinned,
      journal: journal,
    );
  }
}

/// Runs [onRead] after a successful active read, so a test can cancel exactly
/// between the read and the following delete.
class _CancellingNotesService extends NotesService {
  _CancellingNotesService(
    super.dao, {
    required this.onRead,
    super.journal,
    super.clock,
  });

  final void Function() onRead;

  @override
  Future<Note?> getActiveNote(String id) async {
    final note = await super.getActiveNote(id);
    onRead();
    return note;
  }
}
