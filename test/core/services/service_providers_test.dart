import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late ProviderContainer container;

  setUp(() {
    database = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  test('notes DAO provider uses the shared database', () {
    expect(container.read(notesDaoProvider), same(database.notesDao));
  });

  test('notes service persists through the shared database', () async {
    final service = container.read(notesServiceProvider);

    expect(service, isA<NotesService>());
    final note = await service.createNote(title: 'Title', content: 'Body');
    expect(await database.notesDao.findById(note.id), isNotNull);
  });

  test('registry contains filesystem and all Notes tools', () {
    final tools = container.read(toolRegistryProvider).all;
    final byName = {for (final tool in tools) tool.name: tool};

    expect(
      byName.keys,
      containsAll([
        'read_file',
        'create_file',
        'list_notes',
        'search_notes',
        'read_note',
        'create_note',
        'update_note',
        'delete_note',
      ]),
    );
    for (final name in ['list_notes', 'search_notes', 'read_note']) {
      expect(byName[name]!.risk, ToolRisk.safe, reason: name);
    }
    for (final name in ['create_note', 'update_note', 'delete_note']) {
      expect(byName[name]!.risk, ToolRisk.destructive, reason: name);
    }
  });

  test('Notes tools remain available without a filesystem', () {
    final available = container
        .read(toolRegistryProvider)
        .availableIn(const ToolEnvironment())
        .all
        .map((tool) => tool.name);

    expect(
      available,
      containsAll([
        'list_notes',
        'search_notes',
        'read_note',
        'create_note',
        'update_note',
        'delete_note',
      ]),
    );
    expect(available, isNot(contains('read_file')));
  });
}
