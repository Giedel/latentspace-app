import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/backup/pages/your_data_page.dart';
import 'package:latentspace/features/backup/providers/backup_providers.dart';
import 'package:latentspace/features/backup/widgets/backup_tile.dart';
import 'package:latentspace/shared/widgets/app_skeleton.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_backup_library.dart';
import '../../helpers/fake_file_saver.dart';
import '../../helpers/test_database.dart';

void main() {
  late FakeBackupLibrary library;
  late FakeFileSaver saver;

  setUp(() {
    library = FakeBackupLibrary();
    saver = FakeFileSaver();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    double width = 420,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final database = createTestDatabase();
    addTearDown(database.close);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          backupLibraryProvider.overrideWithValue(library),
          fileSaverProvider.overrideWithValue(saver),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const YourDataPage(),
        ),
      ),
    );
  }

  final create = find.byKey(const ValueKey('backup-create'));
  final deleteButton = find.byTooltip('Delete backup');
  final confirm = find.byKey(const ValueKey('backup-delete-confirm'));

  testWidgets('shows progress while backups load', (tester) async {
    await pumpPage(tester);
    expect(find.byType(AppSkeleton), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('explains an empty list', (tester) async {
    await pumpPage(tester);
    await tester.pumpAndSettle();

    expect(find.text('No backups yet'), findsOneWidget);
  });

  testWidgets('a load failure hides the error and can be retried', (
    tester,
  ) async {
    library.listError = const FileSystemException('secret path');
    await pumpPage(tester);
    await tester.pumpAndSettle();

    expect(find.text('Backups are unavailable'), findsOneWidget);
    expect(find.textContaining('secret path'), findsNothing);

    library
      ..listError = null
      ..add(DateTime.utc(2026, 12, 29));
    await tester.ensureVisible(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.byType(BackupTile), findsOneWidget);
  });

  testWidgets('creates a backup and shows it', (tester) async {
    await pumpPage(tester);
    await tester.pumpAndSettle();
    library.gate = Completer<void>();

    await tester.tap(create);
    await tester.pump();
    expect(find.text('Creating backup…'), findsOneWidget);
    await tester.tap(create);
    library.gate!.complete();
    await tester.pumpAndSettle();

    expect(library.createCalls, 1);
    expect(find.text('Backup created'), findsOneWidget);
    expect(find.byType(BackupTile), findsOneWidget);
    expect(find.text('3 KB'), findsOneWidget);
  });

  testWidgets('says when a backup could not be created', (tester) async {
    await pumpPage(tester);
    await tester.pumpAndSettle();
    library.error = const FileSystemException('disk full');

    await tester.tap(create);
    await tester.pumpAndSettle();

    expect(find.textContaining('could not be created'), findsOneWidget);
    expect(find.textContaining('disk full'), findsNothing);
  });

  testWidgets('deletes a backup only after confirmation', (tester) async {
    final backup = library.add(DateTime.utc(2026, 12, 29, 12));
    await pumpPage(tester);
    await tester.pumpAndSettle();

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    final label = backupTimeLabel(tester.element(deleteButton), backup);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining(label),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(library.backups, hasLength(1));

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(library.backups, isEmpty);
    expect(find.text('Backup deleted'), findsOneWidget);
    expect(find.text('No backups yet'), findsOneWidget);
  });

  testWidgets('a failed delete keeps the backup on screen', (tester) async {
    library.add(DateTime.utc(2026, 12, 29, 12));
    await pumpPage(tester);
    await tester.pumpAndSettle();
    library.error = const FileSystemException('busy');

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(find.textContaining('could not be deleted'), findsOneWidget);
    expect(find.byType(BackupTile), findsOneWidget);
  });

  testWidgets('saves a copy of a backup where the user chooses', (
    tester,
  ) async {
    final backup = library.add(DateTime.utc(2026, 12, 29, 12));
    await pumpPage(tester);
    await tester.pumpAndSettle();
    final saveCopy = find.byTooltip('Save a copy');

    saver.accepts = false;
    await tester.tap(saveCopy);
    await tester.pumpAndSettle();
    expect(find.text('Copy saved'), findsNothing);

    saver.accepts = true;
    await tester.tap(saveCopy);
    await tester.pumpAndSettle();
    expect(saver.saved.last.source.path, backup.file.path);
    expect(saver.saved.last.fileName, backup.name);
    expect(find.text('Copy saved'), findsOneWidget);

    saver.error = const FileSystemException('disk full');
    await tester.tap(saveCopy);
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(find.textContaining('disk full'), findsNothing);
    expect(find.byType(BackupTile), findsOneWidget);
  });

  testWidgets('fits large text and meets the touch target size', (
    tester,
  ) async {
    library.add(DateTime.utc(2026, 12, 29, 12));
    final semantics = tester.ensureSemantics();
    await pumpPage(tester, textScale: 2);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  test('sizes use readable units', () {
    expect(backupSizeLabel(1), '1 KB');
    expect(backupSizeLabel(204800), '205 KB');
    expect(backupSizeLabel(2500000), '2.5 MB');
  });
}
