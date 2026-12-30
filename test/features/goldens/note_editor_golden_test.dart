import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notes/note_document.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/library/pages/note_editor_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_app.dart';
import '../../helpers/sample_data.dart';
import '../../helpers/test_database.dart';

const _note = '''
# Lisbon trip
Take the <u>early</u> train to **Sintra** and book _before Friday_.
## Packing
- [x] Passport
- [ ] Small camera
- [ ] ==Rain jacket==
### Places
1. Alfama
2. Belém
- ~~Museum~~ closed on Monday
  - Try the garden
> The best light is just after sunrise.
---
<small>Prices from last year.</small>''';

/// A note with every look, in light and dark.
///
/// After an intended change, run this file with `--update-goldens` and look at
/// every image before committing it.
void main() {
  for (final brightness in Brightness.values) {
    testWidgets('formatted note, ${brightness.name}', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      useGoldenSurface(tester, const Size(420, 900));
      final database = createTestDatabase();
      addTearDown(database.close);
      final text = NoteDocument.fromMarkdown(_note);
      final note = await NotesService(
        database.notesDao,
        clock: () => sampleNow,
      ).createNote(content: text.plainText, richContent: text.toDelta());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: brightness == Brightness.light
                ? AppTheme.lightTheme
                : AppTheme.darkTheme,
            home: NoteEditorPage(noteId: note.id),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('images/note_editor_${brightness.name}.png'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  }
}
