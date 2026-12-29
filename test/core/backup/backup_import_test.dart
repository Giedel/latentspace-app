import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/backup/backup_check.dart';
import 'package:latentspace/core/backup/backup_library.dart';
import 'package:latentspace/core/backup/database_restore.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  const savedName = 'latentspace-20250304-120000000Z.sqlite';
  final savedAt = DateTime.utc(2025, 3, 4, 12);
  final now = DateTime.utc(2026, 12, 29, 6, 30);

  late Directory root;
  late Directory support;
  late Directory folder;
  late BackupLibrary library;

  /// A copy that the user saved outside the app.
  late File saved;

  Future<T> withDatabase<T>(
    File file,
    Future<T> Function(AppDatabase database) action,
  ) async {
    final database = AppDatabase(NativeDatabase(file));
    try {
      return await action(database);
    } finally {
      await database.close();
    }
  }

  void change(void Function(Database handle) action) {
    final handle = sqlite3.open(saved.path);
    action(handle);
    handle.close();
  }

  Future<AddedBackup> add([String name = savedName]) =>
      library.addFile(name: name, content: saved.openRead());

  /// Everything in the folder, so that leftovers are noticed.
  List<String> files() => folder.existsSync()
      ? ([for (final entry in folder.listSync()) p.basename(entry.path)]
          ..sort())
      : [];

  setUp(() async {
    root = await Directory.systemTemp.createTemp('latentspace_import_');
    support = Directory(p.join(root.path, 'support'))..createSync();
    folder = Directory(p.join(support.path, BackupLibrary.folderName));
    library = BackupLibrary(folder: () async => folder, now: () => now);
    saved = File(p.join(root.path, 'saved'));
    await withDatabase(
      saved,
      (database) =>
          NotesService(database.notesDao)
              .createNote(title: 'From the old phone', content: ''),
    );
  });

  tearDown(() => root.delete(recursive: true));

  test('adds a saved copy, which can then be restored', () async {
    final added = await add();

    expect(added.wasHere, isFalse);
    expect(added.backup.createdAt, savedAt);
    expect(added.backup.sizeInBytes, saved.lengthSync());
    expect((await library.list()).single.name, savedName);
    expect(files(), [savedName]);

    await DatabaseRestore(support: () async => support).prepare(added.backup);
    await DatabaseRestore.applyPending(support);
    final notes = await withDatabase(
      File(p.join(support.path, AppDatabase.fileName)),
      (database) => NotesService(database.notesDao).listActiveNotes(),
    );
    expect(notes.single.title, 'From the old phone');
  });

  test('finds the time in a name the system changed', () async {
    final added = await add('latentspace-20250304-120000000Z (1).sqlite.bin');

    expect(added.backup.createdAt, savedAt);
  });

  group('a renamed file', () {
    test('is dated by its last change', () async {
      final lastChange = DateTime.utc(2025, 6, 1, 8);
      change((handle) {
        final tables = handle.select(
          'SELECT m.name FROM sqlite_master AS m '
          'JOIN pragma_table_info(m.name) AS c '
          "WHERE m.type = 'table' AND c.name = 'updated_at'",
        );
        for (final table in tables) {
          handle.execute('UPDATE ${table['name']} SET updated_at = 1');
        }
        // Notes store seconds.
        handle.execute('UPDATE notes SET updated_at = ?', [
          lastChange.millisecondsSinceEpoch ~/ 1000,
        ]);
      });

      expect((await add('my phone.db')).backup.createdAt, lastChange);

      // Finance stores milliseconds.
      final later = lastChange.add(const Duration(days: 1));
      change(
        (handle) => handle.execute(
          'UPDATE finance_categories SET updated_at = ?',
          [later.millisecondsSinceEpoch],
        ),
      );
      expect((await add('my phone.db')).backup.createdAt, later);
    });

    test('is dated by the import when nothing else is known', () async {
      change((handle) {
        handle
          ..execute('DELETE FROM notes')
          ..execute('DELETE FROM finance_categories');
      });

      expect((await add('my phone.db')).backup.createdAt, now);
    });
  });

  test('the same file is not added twice', () async {
    await add();
    final again = await add();

    expect(again.wasHere, isTrue);
    expect(again.backup.name, savedName);
    expect(files(), [savedName]);
  });

  test('a different file with the same time is kept beside it', () async {
    final first = await add();
    // The one here was damaged since; its size stays the same.
    final bytes = first.backup.file.readAsBytesSync();
    bytes[bytes.length - 1] ^= 0xff;
    first.backup.file.writeAsBytesSync(bytes);

    final second = await add();

    expect(second.wasHere, isFalse);
    expect(
      second.backup.createdAt,
      savedAt.add(const Duration(milliseconds: 1)),
    );
    expect(await library.list(), hasLength(2));
  });

  group('refuses', () {
    Future<void> expectRefused(RestoreProblem problem) async {
      await expectLater(
        add(),
        throwsA(
          isA<RestoreException>().having((e) => e.problem, 'problem', problem),
        ),
      );
      expect(files(), isEmpty);
    }

    test('a damaged file', () async {
      final bytes = saved.readAsBytesSync();
      bytes.fillRange(4096, bytes.length ~/ 2, 0x5a);
      saved.writeAsBytesSync(bytes);
      await expectRefused(RestoreProblem.unusable);
    });

    test('an empty file', () async {
      saved.writeAsBytesSync([]);
      await expectRefused(RestoreProblem.unusable);
    });

    test('a file that is not a database, without reading it all', () async {
      var chunks = 0;
      Stream<List<int>> video() async* {
        while (chunks < 100) {
          chunks++;
          yield List.filled(1024, 7);
        }
      }

      await expectLater(
        library.addFile(name: 'video.mp4', content: video()),
        throwsA(isA<RestoreException>()),
      );

      expect(chunks, lessThan(3));
      expect(files(), isEmpty);
    });

    test('the database of another app', () async {
      saved.deleteSync();
      change((handle) {
        handle
          ..execute('CREATE TABLE songs (id INTEGER)')
          ..userVersion = 3;
      });
      await expectRefused(RestoreProblem.unusable);
    });

    test('a newer schema', () async {
      change(
        (handle) => handle.userVersion = AppDatabase.currentSchemaVersion + 1,
      );
      await expectRefused(RestoreProblem.newerVersion);
    });

    test('a trigger that would turn a permission back on', () async {
      change(
        (handle) => handle.execute('''
          CREATE TRIGGER trg_file_snapshots_creation_order_2
          AFTER INSERT ON agent_tasks BEGIN
            INSERT OR REPLACE INTO app_settings (key, value)
            VALUES ('permission_prompt_mode', 'neverAsk');
          END'''),
      );
      await expectRefused(RestoreProblem.unusable);
    });

    test('a changed trigger under a name of the app', () async {
      change((handle) {
        handle
          ..execute('DROP TRIGGER trg_file_snapshots_creation_order')
          ..execute('''
            CREATE TRIGGER trg_file_snapshots_creation_order
            AFTER INSERT ON agent_tasks BEGIN
              DELETE FROM notes;
            END''');
      });
      await expectRefused(RestoreProblem.unusable);
    });

    test('a view', () async {
      change((handle) => handle.execute('CREATE VIEW v AS SELECT 1'));
      await expectRefused(RestoreProblem.unusable);
    });
  });

  test('a read that fails midway leaves nothing behind', () async {
    Stream<List<int>> interrupted() async* {
      yield saved.readAsBytesSync().sublist(0, 5000);
      throw const FileSystemException('unplugged');
    }

    await expectLater(
      library.addFile(name: savedName, content: interrupted()),
      throwsA(isA<FileSystemException>()),
    );
    expect(files(), isEmpty);
  });
}
