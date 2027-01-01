import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' show ChangeSource;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notes/note_document.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/library/pages/note_editor_page.dart';
import 'package:latentspace/features/library/utils/note_editing.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/note_text.dart';
import '../../helpers/test_database.dart';

class _FailingCreateNotesService extends NotesService {
  _FailingCreateNotesService(super.dao);

  @override
  Future<Note> createNote({
    String? id,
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
    await enterNoteText(tester, 'Milk\neggs');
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

    await enterNoteText(tester, 'First thought\nmore detail');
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
    expect(findNoteText('Old body'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('note-title-field')),
      'New title',
    );
    await enterNoteText(tester, 'New body');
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

    await enterNoteText(tester, 'Something worth keeping');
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

  group('formatting', () {
    Finder format(String name) => find.byKey(ValueKey('note-format-$name'));

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> select(WidgetTester tester, int start, int end) async {
      noteBody(tester).updateSelection(
        TextSelection(baseOffset: start, extentOffset: end),
        ChangeSource.local,
      );
      await tester.pump();
    }

    Future<Note> save(WidgetTester tester) async {
      await tap(tester, find.byKey(const ValueKey('note-save')));
      return (await notes.listActiveNotes()).single;
    }

    String markdown(Note note) =>
        NoteDocument.fromDelta(note.richContent!).toMarkdown();

    testWidgets('each button gives its look, and it is saved', (tester) async {
      _useSurface(tester);
      await pumpEditor(tester);
      await enterNoteText(
        tester,
        'bold\nitalic\nunderline\nstrike\nhighlight\n'
        'checklist\nbullets\nnumbers\nquote',
      );
      for (final name in [
        'bold',
        'italic',
        'underline',
        'strike',
        'highlight',
        'checklist',
        'bullets',
        'numbers',
        'quote',
      ]) {
        final start = noteBody(tester).document.toPlainText().indexOf(name);
        await select(tester, start, start + name.length);
        await tap(tester, format(name));
      }

      final note = await save(tester);
      expect(
        markdown(note),
        '**bold**\n_italic_\n<u>underline</u>\n~~strike~~\n==highlight==\n'
        '- [ ] checklist\n- bullets\n1. numbers\n> quote',
      );
      expect(note.content, startsWith('bold\nitalic\n'));
      await _disposeApp(tester);
    });

    testWidgets('a second tap removes the look, and undo and redo work', (
      tester,
    ) async {
      _useSurface(tester);
      await pumpEditor(tester);
      await enterNoteText(tester, 'word');
      await select(tester, 0, 4);
      await tap(tester, format('bold'));
      expect(noteBody(tester).note.toMarkdown(), '**word**');
      await tap(tester, format('bold'));
      expect(noteBody(tester).note.isFormatted, isFalse);
      // Edits in quick succession are one step.
      await tap(tester, format('undo'));
      expect(noteBody(tester).note.plainText, isEmpty);
      await tap(tester, format('redo'));
      expect(noteBody(tester).note.plainText, 'word');
      await _disposeApp(tester);
    });

    testWidgets('the style menu changes whole lines', (tester) async {
      _useSurface(tester);
      await pumpEditor(tester);
      await enterNoteText(tester, 'Trip\nPacking\nfine print');
      for (final (offset, style) in [
        (1, 'title'),
        (6, 'section'),
        (15, 'small'),
      ]) {
        await select(tester, offset, offset);
        await tap(tester, find.byKey(const ValueKey('note-style')));
        await tap(tester, find.byKey(ValueKey('note-style-$style')));
      }
      expect(
        noteBody(tester).note.toMarkdown(),
        '# Trip\n## Packing\n<small>fine print</small>',
      );

      await select(tester, 1, 1);
      await tap(tester, find.byKey(const ValueKey('note-style')));
      await tap(tester, find.byKey(const ValueKey('note-style-normal')));
      expect(noteBody(tester).note.toMarkdown(), startsWith('Trip\n'));
      await _disposeApp(tester);
    });

    testWidgets('a divider gets a line of its own', (tester) async {
      _useSurface(tester);
      await pumpEditor(tester);
      await enterNoteText(tester, 'Before\nAfter');
      await select(tester, 3, 3);
      await tap(tester, format('divider'));

      final note = await save(tester);
      expect(markdown(note), 'Before\n---\n\nAfter');
      await _disposeApp(tester);
    });

    testWidgets('changing only the look is a change', (tester) async {
      _useSurface(tester);
      final stored = await seedNote('Kept', 'word');
      await pumpEditor(tester, noteId: stored.id);
      await select(tester, 0, 4);
      await tap(tester, format('bold'));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('note-discard-cancel')), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('note-discard-cancel')));

      expect(markdown(await save(tester)), '**word**');
      await _disposeApp(tester);
    });

    testWidgets('text that looks like Markdown stays as it was typed', (
      tester,
    ) async {
      _useSurface(tester);
      final stored = await seedNote('Kept', '# not a title\n* a * b');
      await pumpEditor(tester, noteId: stored.id);
      expect(findNoteText('# not a title'), findsOneWidget);
      await enterNoteText(tester, '# still not');

      final note = await save(tester);
      expect(note.content, '# still not');
      expect(note.richContent, isNull);
      await _disposeApp(tester);
    });

    testWidgets('a checklist item becomes a to-do, with undo', (tester) async {
      _useSurface(tester);
      await pumpEditor(tester);
      await enterNoteText(tester, 'Buy a tent');
      await select(tester, 2, 2);
      expect(tester.widget<IconButton>(format('todo')).onPressed, isNull);
      await tap(tester, format('checklist'));
      await tap(tester, format('todo'));

      expect(find.text('"Buy a tent" is now a to-do.'), findsOneWidget);
      expect(
        (await database.todoItemDao.getOpenTodos()).single.title,
        'Buy a tent',
      );
      await tap(tester, find.text('Undo'));
      expect(await database.todoItemDao.getOpenTodos(), isEmpty);
      await _disposeApp(tester);
    });

    testWidgets('pinning keeps unsaved text', (tester) async {
      _useSurface(tester);
      final stored = await seedNote('Kept', 'Text');
      await pumpEditor(tester, noteId: stored.id);
      await enterNoteText(tester, 'Unsaved');
      final pin = find.byKey(const ValueKey('note-pin'));
      await tap(tester, pin);
      expect((await notes.getActiveNote(stored.id))!.pinnedAt, isNotNull);
      expect(findNoteText('Unsaved'), findsOneWidget);
      await tap(tester, pin);
      expect((await notes.getActiveNote(stored.id))!.pinnedAt, isNull);
      await _disposeApp(tester);
    });

    testWidgets('the context menu opens', (tester) async {
      _useSurface(tester);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.hasStrings' ? {'value': true} : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final stored = await seedNote('Kept', 'Several words here');
      await pumpEditor(tester, noteId: stored.id);
      final words = tester.getTopLeft(findNoteText('Several words'));
      await tester.tapAt(words + const Offset(30, 10));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await tester.longPressAt(words + const Offset(30, 10));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Copy'), findsOneWidget);
      await _disposeApp(tester);
    });
  });

  group('closing the editor', () {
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
        await enterNoteText(tester, 'Unsaved thought');
        await tester.pump();

        await goBack(tester);
        await tester.tap(keep);
        await tester.pumpAndSettle();
        expect(findNoteText('Unsaved thought'), findsOneWidget);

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
      await enterNoteText(tester, 'b' * 300);

      await tester.tap(find.byKey(const ValueKey('note-save')));
      await tester.pumpAndSettle();

      final stored = await notes.getActiveNote(note.id);
      expect(stored!.title, 'b' * NotesService.maxTitleLength);
      expect(stored.content, 'b' * 300);
      await _disposeApp(tester);
    });
  });
}
