import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/filesystem/filesystem_reversal_handler.dart';
import 'package:latentspace/core/notes/notes_reversal_handler.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/reversal/journal_reversal_service.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';

import '../../helpers/filesystem_tool_test_context.dart';

void main() {
  late FilesystemToolTestContext context;
  late NotesService notes;
  late JournalReversalService service;

  setUp(() async {
    context = await FilesystemToolTestContext.create();
    notes = NotesService(
      context.database.notesDao,
      journal: context.database.domainActionJournalDao,
    );
    service = JournalReversalService(
      journal: context.database.domainActionJournalDao,
      reports: context.database.reversalFailureReportDao,
      handlers: ReversalHandlerRegistry([
        NotesReversalHandler(notes),
        FilesystemReversalHandler(
          fileSystem: context.fileSystem,
          snapshots: context.snapshots,
          workspaceId: context.workspaceId,
        ),
      ]),
    );
  });

  tearDown(() async {
    await context.dispose();
  });

  test('reverses Notes and filesystem actions newest-first', () async {
    final note = await notes.createNote(
      content: 'note content',
      journal: JournalContext(taskId: context.taskId),
    );
    await context.runApproved('create_file', {
      'path': 'a.txt',
      'content': 'file content',
    });

    final summary = await service.reverseTaskActions(taskId: context.taskId);

    expect(summary.reversed, 2);
    expect(summary.failed, 0);
    expect(summary.skipped, 0);
    expect(summary.unresolved, 0);
    expect(await context.database.notesDao.findById(note.id), isNull);
    expect(await context.fileSystem.exists('a.txt'), isFalse);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      isEmpty,
    );
  });

  test('keeps a user-changed file while still reversing the note', () async {
    final note = await notes.createNote(
      content: 'note content',
      journal: JournalContext(taskId: context.taskId),
    );
    await context.runApproved('create_file', {
      'path': 'a.txt',
      'content': 'file content',
    });
    await context.fileSystem.writeText('a.txt', 'user content');

    final summary = await service.reverseTaskActions(taskId: context.taskId);

    expect(summary.reversed, 1);
    expect(summary.skipped, 1);
    expect(await context.database.notesDao.findById(note.id), isNull);
    expect(await context.fileSystem.readText('a.txt'), 'user content');
  });
}
