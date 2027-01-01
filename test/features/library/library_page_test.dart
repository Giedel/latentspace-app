import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/library/pages/library_page.dart';
import 'package:latentspace/features/library/pages/note_editor_page.dart';
import 'package:latentspace/features/library/widgets/note_tile.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/note_text.dart';
import '../../helpers/test_database.dart';

class _FailingListNotesService extends NotesService {
  _FailingListNotesService(super.dao);

  @override
  Future<List<Note>> listActiveNotes({int? limit}) {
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

  Future<void> pumpLibrary(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          ...overrides,
        ],
        child: const MaterialApp(home: Scaffold(body: LibraryPage())),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows an empty state when no notes exist', (tester) async {
    _useSurface(tester);
    await pumpLibrary(tester);

    expect(find.text('No notes yet'), findsOneWidget);
    expect(find.text('Create a note'), findsOneWidget);
    expect(find.byType(NoteTile), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('lists active notes newest update first', (tester) async {
    _useSurface(tester);
    await seedNote('Older note', 'older body');
    await seedNote('Newer note', 'newer body');
    final deleted = await seedNote('Deleted note', 'gone body');
    await notes.softDeleteNote(deleted.id);

    await pumpLibrary(tester);

    final tiles = tester.widgetList<NoteTile>(find.byType(NoteTile)).toList();
    expect(tiles.map((tile) => tile.note.title), ['Newer note', 'Older note']);
    expect(find.text('newer body'), findsOneWidget);
    expect(find.text('Deleted note'), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('search filters active notes through the service', (
    tester,
  ) async {
    _useSurface(tester);
    await seedNote('Groceries', 'Milk and eggs');
    await seedNote('Ideas', 'A quiet garden');
    final deleted = await seedNote('Old groceries', 'Milk note');
    await notes.softDeleteNote(deleted.id);

    await pumpLibrary(tester);
    await tester.enterText(
      find.byKey(const ValueKey('library-search')),
      'milk',
    );
    await tester.pumpAndSettle();

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Ideas'), findsNothing);
    expect(find.text('Old groceries'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('library-search-clear')));
    await tester.pumpAndSettle();

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Ideas'), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('search without matches shows a clean empty state', (
    tester,
  ) async {
    _useSurface(tester);
    await seedNote('Groceries', 'Milk and eggs');
    await pumpLibrary(tester);

    await tester.enterText(find.byKey(const ValueKey('library-search')), 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No matching notes'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);

    await tester.tap(find.text('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('Groceries'), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('shows a safe error state without raw exception text', (
    tester,
  ) async {
    _useSurface(tester);
    await pumpLibrary(
      tester,
      overrides: [
        notesServiceProvider.overrideWithValue(
          _FailingListNotesService(database.notesDao),
        ),
      ],
    );

    expect(find.text('Notes are unavailable'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('raw database failure'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('pinned notes come first and show pin badge only when pinned', (
    tester,
  ) async {
    _useSurface(tester);
    final first = await seedNote('First', 'body');
    final second = await seedNote('Second', 'body');
    await notes.updateNote(first.id, isPinned: true);
    await pumpLibrary(tester);
    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('First'), lessThan(top('Second')));
    expect(find.byKey(ValueKey('note-pin-${second.id}')), findsNothing);
    await _disposeApp(tester);
  });

  testWidgets('segmented tabs switch between All, Notes, and To-dos', (
    tester,
  ) async {
    _useSurface(tester);
    await seedNote('Alpha', 'Note body');
    await pumpLibrary(tester);

    expect(find.byKey(const ValueKey('library-tabs')), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-add-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-new-todo')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('library-todo-quick-input')),
      'Buy milk',
    );
    await tester.tap(find.byKey(const ValueKey('library-todo-quick-add')));
    await tester.pumpAndSettle();
    expect(find.text('Buy milk'), findsOneWidget);

    await tester.tap(find.text('Notes (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Buy milk'), findsNothing);

    await tester.tap(find.text('To-dos (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Buy milk'), findsOneWidget);
    await _disposeApp(tester);
  });

  testWidgets('opens an existing note from the list', (tester) async {
    _useSurface(tester);
    await seedNote('Open me', 'Body text');
    await pumpLibrary(tester);

    await tester.tap(find.byType(NoteTile));
    await tester.pumpAndSettle();

    expect(find.byType(NoteEditorPage), findsOneWidget);
    expect(find.text('Open me'), findsOneWidget);
    expect(findNoteText('Body text'), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('creates a note from the editor and shows it in the list', (
    tester,
  ) async {
    _useSurface(tester);
    await pumpLibrary(tester);

    await tester.tap(find.byKey(const ValueKey('library-add-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-new-note')));
    await tester.pumpAndSettle();

    expect(find.byType(NoteEditorPage), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('note-title-field')),
      'Shopping',
    );
    await enterNoteText(tester, 'Milk\neggs');
    await tester.tap(find.byKey(const ValueKey('note-save')));
    await tester.pumpAndSettle();

    expect(find.byType(NoteEditorPage), findsNothing);
    expect(find.text('Shopping'), findsOneWidget);
    final stored = await database.notesDao.getActiveNotes();
    expect(stored.single.title, 'Shopping');
    expect(stored.single.content, 'Milk\neggs');

    await _disposeApp(tester);
  });
}
