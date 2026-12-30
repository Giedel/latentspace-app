import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/library/pages/note_editor_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

class _FailingCreateNotesService extends NotesService {
  _FailingCreateNotesService(super.dao);

  @override
  Future<Note> createNote({
    String? title,
    required String content,
    String? richContent,
    JournalContext? journal,
  }) {
    throw StateError('raw database failure');
  }
}

class _FailingDetailNotesService extends NotesService {
  _FailingDetailNotesService(super.dao);

  @override
  Future<Note?> getActiveNote(String id) {
    throw StateError('raw database failure');
  }
}

void _useSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(520, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  late AppDatabase database;
  late NotesService notes;
  late DateTime clock;

  setUp(() {
    database = createTestDatabase();
    clock = DateTime(2026, 12, 22, 10);
    notes = NotesService(database.notesDao, clock: () => clock);
  });

  tearDown(() async {
    await database.close();
  });

  Future<Note> seedNote(String title, String content) {
    clock = clock.add(const Duration(minutes: 1));
    return notes.createNote(title: title, content: content);
  }

  Future<void> pumpEditor(
    WidgetTester tester, {
    String? noteId,
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          ...overrides,
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NoteEditorPage(noteId: noteId),
                    ),
                  ),
                  child: const Text('open editor'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open editor'));
    await tester.pumpAndSettle();
  }

  testWidgets('creates a note and returns to the previous page', (
    tester,
  ) async {
    _useSurface(tester);
    await pumpEditor(tester);

    await tester.enterText(
      find.byKey(const ValueKey('note-title-field')),
      '  Shopping  ',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-content-field')),
      'Milk\neggs',
    );
    await tester.tap(find.byKey(const ValueKey('note-save')));
    await tester.pumpAndSettle();

    expect(find.byType(NoteEditorPage), findsNothing);
    expect(find.text('open editor'), findsOneWidget);
    final stored = await database.notesDao.getActiveNotes();
    expect(stored.single.title, 'Shopping');
    expect(stored.single.content, 'Milk\neggs');

    await _disposeApp(tester);
  });

  testWidgets('derives the title from content when none is typed', (
    tester,
  ) async {
    _useSurface(tester);
    await pumpEditor(tester);

    await tester.enterText(
      find.byKey(const ValueKey('note-content-field')),
      'First thought\nmore detail',
    );
    await tester.tap(find.byKey(const ValueKey('note-save')));
    await tester.pumpAndSettle();

    final stored = await database.notesDao.getActiveNotes();
    expect(stored.single.title, 'First thought');

    await _disposeApp(tester);
  });

  testWidgets('rejects an empty note without writing', (tester) async {
    _useSurface(tester);
    await pumpEditor(tester);

    await tester.tap(find.byKey(const ValueKey('note-save')));
    await tester.pumpAndSettle();

    expect(
      find.text('Add a title or start the note with some text.'),
      findsOneWidget,
    );
    expect(find.byType(NoteEditorPage), findsOneWidget);
    expect(await database.notesDao.getActiveNotes(), isEmpty);

    await _disposeApp(tester);
  });

  testWidgets('edits an existing note', (tester) async {
    _useSurface(tester);
    final note = await seedNote('Old title', 'Old body');
    await pumpEditor(tester, noteId: note.id);

    expect(find.text('Old title'), findsOneWidget);
    expect(find.text('Old body'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('note-title-field')),
      'New title',
    );
    await tester.enterText(
      find.byKey(const ValueKey('note-content-field')),
      'New body',
    );
    await tester.tap(find.byKey(const ValueKey('note-save')));
    await tester.pumpAndSettle();

    expect(find.byType(NoteEditorPage), findsNothing);
    final stored = await database.notesDao.findById(note.id);
    expect(stored?.title, 'New title');
    expect(stored?.content, 'New body');

    await _disposeApp(tester);
  });

  testWidgets('delete asks for confirmation and soft-deletes the note', (
    tester,
  ) async {
    _useSurface(tester);
    final note = await seedNote('Delete me', 'Body');
    await pumpEditor(tester, noteId: note.id);

    await tester.tap(find.byKey(const ValueKey('note-delete')));
    await tester.pumpAndSettle();

    expect(find.text('Delete note?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('note-delete-confirm')));
    await tester.pumpAndSettle();

    expect(find.byType(NoteEditorPage), findsNothing);
    expect(await database.notesDao.getActiveNotes(), isEmpty);
    final deleted = await database.notesDao.getDeletedNotes();
    expect(deleted.single.id, note.id);
    // Soft delete keeps the row for later recovery.
    expect(await database.notesDao.findById(note.id), isNotNull);

    await _disposeApp(tester);
  });

  testWidgets('cancelling delete keeps the note', (tester) async {
    _useSurface(tester);
    final note = await seedNote('Keep me', 'Body');
    await pumpEditor(tester, noteId: note.id);

    await tester.tap(find.byKey(const ValueKey('note-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('note-delete-cancel')));
    await tester.pumpAndSettle();

    expect(find.byType(NoteEditorPage), findsOneWidget);
    expect(await database.notesDao.getActiveNotes(), hasLength(1));

    await _disposeApp(tester);
  });

  testWidgets('shows a safe error when saving fails', (tester) async {
    _useSurface(tester);
    await pumpEditor(
      tester,
      overrides: [
        notesServiceProvider.overrideWithValue(
          _FailingCreateNotesService(database.notesDao),
        ),
      ],
    );

    await tester.enterText(
      find.byKey(const ValueKey('note-content-field')),
      'Something worth keeping',
    );
    await tester.tap(find.byKey(const ValueKey('note-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('note-editor-error')), findsOneWidget);
    expect(
      find.text('The note could not be saved. Your text is still here.'),
      findsOneWidget,
    );
    expect(find.textContaining('raw database failure'), findsNothing);
    expect(find.byType(NoteEditorPage), findsOneWidget);
    expect(await database.notesDao.getActiveNotes(), isEmpty);

    await _disposeApp(tester);
  });

  testWidgets('shows a safe error when the note cannot be loaded', (
    tester,
  ) async {
    _useSurface(tester);
    final note = await seedNote('Unreadable', 'Body');
    await pumpEditor(
      tester,
      noteId: note.id,
      overrides: [
        notesServiceProvider.overrideWithValue(
          _FailingDetailNotesService(database.notesDao),
        ),
      ],
    );

    expect(find.text('This note could not be opened'), findsOneWidget);
    expect(find.textContaining('raw database failure'), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('shows a calm state when the note no longer exists', (
    tester,
  ) async {
    _useSurface(tester);
    await pumpEditor(tester, noteId: 'missing-note');

    expect(find.text('Note not found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    await _disposeApp(tester);
  });

  group('closing the editor', () {
    final content = find.byKey(const ValueKey('note-content-field'));
    final discard = find.byKey(const ValueKey('note-discard-confirm'));
    final keep = find.byKey(const ValueKey('note-discard-cancel'));

    Future<void> systemBack(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    Future<void> arrow(WidgetTester tester) async {
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }

    for (final (name, goBack) in [
      ('system Back', systemBack),
      ('the app bar arrow', arrow),
    ]) {
      testWidgets('with $name asks before dropping changes', (tester) async {
        _useSurface(tester);
        await pumpEditor(tester);
        await tester.enterText(content, 'Unsaved thought');
        await tester.pump();

        await goBack(tester);
        await tester.tap(keep);
        await tester.pumpAndSettle();
        expect(find.text('Unsaved thought'), findsOneWidget);

        await goBack(tester);
        await tester.tap(discard);
        await tester.pumpAndSettle();
        expect(find.byType(NoteEditorPage), findsNothing);
        expect(await notes.listActiveNotes(), isEmpty);
        await _disposeApp(tester);
      });

      testWidgets('with $name closes at once without changes', (tester) async {
        _useSurface(tester);
        final note = await seedNote('Kept', 'Text');
        await pumpEditor(tester, noteId: note.id);

        await goBack(tester);

        expect(discard, findsNothing);
        expect(find.byType(NoteEditorPage), findsNothing);
        await _disposeApp(tester);
      });
    }

    testWidgets('saves an untitled note with a very long first line', (
      tester,
    ) async {
      _useSurface(tester);
      final note = await seedNote('Kept', 'Text');
      await pumpEditor(tester, noteId: note.id);
      await tester.enterText(
        find.byKey(const ValueKey('note-title-field')),
        '',
      );
      await tester.enterText(content, 'b' * 300);

      await tester.tap(find.byKey(const ValueKey('note-save')));
      await tester.pumpAndSettle();

      final stored = await notes.getActiveNote(note.id);
      expect(stored!.title, 'b' * NotesService.maxTitleLength);
      expect(stored.content, 'b' * 300);
      await _disposeApp(tester);
    });
  });
}
