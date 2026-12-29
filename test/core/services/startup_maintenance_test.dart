import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../helpers/test_database.dart';

void main() {
  test(
    'the first start with the trash erases nothing deleted before',
    () async {
      final database = createTestDatabase();
      addTearDown(database.close);
      DateTime longAgo() => DateTime.now().subtract(const Duration(days: 300));
      final notes = NotesService(database.notesDao, clock: longAgo);
      final note = await notes.createNote(title: 'Old', content: '');
      await notes.softDeleteNote(note.id);
      final memory = MemoryService(
        items: database.memoryItemDao,
        tags: database.memoryTagDao,
        links: database.memoryLinkDao,
        events: database.memoryEventDao,
        settings: SettingsRepository(database.settingsDao),
        clock: longAgo,
      );
      final created = await memory.contribute(
        const MemoryContribution(
          value: 'Likes tea',
          kind: MemoryKind.fact,
          sensitivity: MemorySensitivity.normal,
          source: MemorySource(type: MemorySourceType.user, label: 'You'),
        ),
      );
      await memory.softDelete(created.item.id);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          startupPrerequisitesProvider.overrideWith((ref) async {}),
        ],
      );
      addTearDown(container.dispose);
      await container.read(memoryMaintenanceProvider.future);
      await container.read(trashMaintenanceProvider.future);

      final trash = await container.read(trashServiceProvider).load();
      expect(trash.items, hasLength(2));
      for (final item in trash.items) {
        expect(
          item.erasedAt.difference(DateTime.now()).inDays,
          greaterThanOrEqualTo(29),
        );
      }
    },
  );
}
