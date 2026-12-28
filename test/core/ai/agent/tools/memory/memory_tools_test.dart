import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/memory/memory_tool_support.dart';
import 'package:latentspace/core/ai/agent/tools/memory/memory_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';

void main() {
  late AppDatabase db;
  late MemoryService memory;
  late Map<String, AgentTool> tools;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    memory = MemoryService(
      items: db.memoryItemDao,
      tags: db.memoryTagDao,
      links: db.memoryLinkDao,
      events: db.memoryEventDao,
      settings: SettingsRepository(db.settingsDao),
      clock: () => DateTime.utc(2026, 12, 24, 12, 0),
    );
    tools = {for (final tool in createMemoryTools(memory)) tool.name: tool};
  });

  tearDown(() async {
    await db.close();
  });

  ToolContext context({String? workspaceId, ToolCancellation? cancellation}) =>
      ToolContext(
        taskId: 'task-1',
        workspaceId: workspaceId,
        cancellation: cancellation,
      );

  Future<MemoryItem> seed({
    required String value,
    MemoryKind kind = MemoryKind.fact,
    MemorySensitivity sensitivity = MemorySensitivity.normal,
    String? memoryKey,
    String? workspaceId,
    List<String> tags = const [],
  }) async {
    final result = await memory.contribute(
      MemoryContribution(
        value: value,
        kind: kind,
        sensitivity: sensitivity,
        memoryKey: memoryKey,
        workspaceId: workspaceId,
        tags: tags,
        source: const MemorySource(
          type: MemorySourceType.user,
          label: 'User setting',
        ),
      ),
    );
    return result.item;
  }

  test('exposes two safe reads and three irreversible writes', () {
    expect(tools.keys.toSet(), {
      'list_memories',
      'read_memory',
      'save_memory',
      'correct_memory',
      'delete_memory',
    });
    for (final name in ['list_memories', 'read_memory']) {
      expect(tools[name]!.risk, ToolRisk.safe, reason: name);
      expect(
        tools[name]!.reversibility,
        ToolReversibility.noSideEffects,
        reason: name,
      );
    }
    for (final name in ['save_memory', 'correct_memory', 'delete_memory']) {
      expect(
        tools[name]!.risk,
        name.startsWith('delete_') ? ToolRisk.destructive : ToolRisk.change,
        reason: name,
      );
      expect(
        tools[name]!.reversibility,
        ToolReversibility.irreversible,
        reason: name,
      );
    }
  });

  test('list_memories returns only normal-sensitivity active items', () async {
    final normal = await seed(
      value: 'Prefers metric units',
      kind: MemoryKind.preference,
      tags: const ['units'],
    );
    await seed(
      value: 'Sensitive medical detail',
      sensitivity: MemorySensitivity.sensitive,
    );
    await seed(
      value: 'Restricted personal record',
      sensitivity: MemorySensitivity.restricted,
    );

    final result = await tools['list_memories']!.execute(context(), const {});
    final items = result.data['memories'] as List<Object?>;
    expect(items, hasLength(1));
    final first = items.single as Map<String, Object?>;
    expect(first['id'], normal.id);
    expect(first['value'], 'Prefers metric units');
    expect(first['tags'], ['units']);
    expect(
      result.data['untrusted_content_notice'],
      MemoryToolSupport.untrustedContentNotice,
    );
  });

  test(
    'read_memory hides sensitive, restricted, and deleted items identically',
    () async {
      final sensitive = await seed(
        value: 'Private health note',
        sensitivity: MemorySensitivity.sensitive,
      );
      final restricted = await seed(
        value: 'Private account note',
        sensitivity: MemorySensitivity.restricted,
      );
      final deleted = await seed(value: 'Old fact');
      await memory.softDelete(deleted.id);

      for (final id in [
        'missing-id',
        sensitive.id,
        restricted.id,
        deleted.id,
      ]) {
        await expectLater(
          () => tools['read_memory']!.execute(context(), {'id': id}),
          throwsA(
            isA<ToolExecutionException>().having(
              (e) => e.message,
              'message',
              MemoryToolSupport.notAccessibleMessage,
            ),
          ),
        );
      }
    },
  );

  test(
    'save_memory stores agent-origin memory and enforces credential policy',
    () async {
      final now = DateTime.utc(2026, 12, 24, 12, 0);
      await db.workspaceDao.insertWorkspace(
        WorkspacesCompanion.insert(
          id: 'ws-alpha',
          name: 'Alpha',
          rootUri: 'content://tree/ws-alpha',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final saved = await tools['save_memory']!.execute(
        context(workspaceId: 'ws-alpha'),
        {
          'value': 'Morning focus block starts at 09:00',
          'kind': 'routine',
          'memory_key': 'focus.morning',
          'tags': ['schedule', 'focus'],
        },
      );
      expect(saved.data['outcome'], 'created');
      final stored = await memory.getById(saved.data['id'] as String);
      expect(stored, isNotNull);
      expect(stored!.item.origin, MemoryOrigin.agent.wire);
      expect(stored.item.workspaceId, 'ws-alpha');
      expect(stored.tags, ['focus', 'schedule']);

      final fakeSecret = [
        'api',
        '_key',
        '=',
        'sk',
        '-',
        '1234567890abcdef',
      ].join();
      await expectLater(
        () => tools['save_memory']!.execute(context(), {
          'value': fakeSecret,
          'kind': 'fact',
        }),
        throwsA(
          isA<ToolValidationException>().having(
            (e) => e.message,
            'message',
            isNot(contains('1234567890abcdef')),
          ),
        ),
      );
    },
  );

  test('save_memory does not leak sensitive duplicate metadata', () async {
    await seed(
      value: 'Existing sensitive preference',
      sensitivity: MemorySensitivity.sensitive,
    );

    await expectLater(
      () => tools['save_memory']!.execute(context(), {
        'value': 'Existing sensitive preference',
        'kind': 'preference',
      }),
      throwsA(
        isA<ToolExecutionException>().having(
          (e) => e.message,
          'message',
          MemoryToolSupport.notAccessibleMessage,
        ),
      ),
    );
  });

  test(
    'save_memory rejects sensitive new memory without persisting it',
    () async {
      await expectLater(
        () => tools['save_memory']!.execute(context(), {
          'value': 'Always keep checking balance above 1000',
          'kind': 'finance_rule',
        }),
        throwsA(
          isA<ToolExecutionException>().having(
            (e) => e.message,
            'message',
            MemoryToolSupport.notAccessibleMessage,
          ),
        ),
      );
      final stored = await memory.query(
        const MemoryQuery(includeDeleted: true, limit: 10),
      );
      expect(stored, isEmpty);
    },
  );

  test(
    'save_memory hides key conflict when held by sensitive memory',
    () async {
      await seed(
        value: 'Sensitive value',
        memoryKey: 'private.key',
        sensitivity: MemorySensitivity.sensitive,
      );
      await seed(
        value: 'Normal value',
        memoryKey: 'public.key',
        sensitivity: MemorySensitivity.normal,
      );

      await expectLater(
        () => tools['save_memory']!.execute(context(), {
          'value': 'Different sensitive guess',
          'kind': 'fact',
          'memory_key': 'private.key',
        }),
        throwsA(
          isA<ToolExecutionException>().having(
            (e) => e.message,
            'message',
            MemoryToolSupport.notAccessibleMessage,
          ),
        ),
      );

      await expectLater(
        () => tools['save_memory']!.execute(context(), {
          'value': 'Updated normal value',
          'kind': 'fact',
          'memory_key': 'public.key',
        }),
        throwsA(
          isA<ToolExecutionException>().having(
            (e) => e.message,
            'message',
            contains('already exists'),
          ),
        ),
      );
    },
  );

  test('read, correct, and delete enforce workspace scoping', () async {
    final now = DateTime.utc(2026, 12, 24, 12, 0);
    await db.workspaceDao.insertWorkspace(
      WorkspacesCompanion.insert(
        id: 'ws-other',
        name: 'Other',
        rootUri: 'content://tree/ws-other',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final foreign = await seed(
      value: 'Belongs to another workspace',
      workspaceId: 'ws-other',
    );

    for (final toolCall in [
      () => tools['read_memory']!.execute(context(), {'id': foreign.id}),
      () => tools['correct_memory']!.execute(context(), {
        'id': foreign.id,
        'value': 'Attempted overwrite',
      }),
      () => tools['delete_memory']!.execute(context(), {'id': foreign.id}),
    ]) {
      await expectLater(
        toolCall,
        throwsA(
          isA<ToolExecutionException>().having(
            (e) => e.message,
            'message',
            MemoryToolSupport.notAccessibleMessage,
          ),
        ),
      );
    }
    expect(
      (await memory.getById(foreign.id))!.item.value,
      'Belongs to another workspace',
    );
  });

  test('correct_memory bumps revision and protects sensitive items', () async {
    final normal = await seed(value: 'Prefers concise bullet summaries');
    final sensitive = await seed(
      value: 'Sensitive address note',
      sensitivity: MemorySensitivity.sensitive,
    );

    final updated = await tools['correct_memory']!.execute(context(), {
      'id': normal.id,
      'value': 'Prefers detailed paragraphs',
    });
    expect(updated.data['outcome'], 'corrected');
    expect(updated.data['revision'], 2);
    expect(
      (await memory.getById(normal.id))!.item.value,
      'Prefers detailed paragraphs',
    );

    await expectLater(
      () => tools['correct_memory']!.execute(context(), {
        'id': sensitive.id,
        'value': 'Overwritten',
      }),
      throwsA(
        isA<ToolExecutionException>().having(
          (e) => e.message,
          'message',
          MemoryToolSupport.notAccessibleMessage,
        ),
      ),
    );
  });

  test(
    'delete_memory soft-deletes normal items and protects sensitive items',
    () async {
      final normal = await seed(value: 'Temporary preference');
      final sensitive = await seed(
        value: 'Sensitive item',
        sensitivity: MemorySensitivity.sensitive,
      );

      final result = await tools['delete_memory']!.execute(context(), {
        'id': normal.id,
      });
      expect(result.data['deleted'], isTrue);
      expect(await memory.getById(normal.id), isNull);
      expect(await memory.getById(normal.id, includeDeleted: true), isNotNull);

      await expectLater(
        () => tools['delete_memory']!.execute(context(), {'id': sensitive.id}),
        throwsA(
          isA<ToolExecutionException>().having(
            (e) => e.message,
            'message',
            MemoryToolSupport.notAccessibleMessage,
          ),
        ),
      );
    },
  );

  test('write tools honor cooperative cancellation', () async {
    final item = await seed(value: 'Keep me');
    final cancellation = ToolCancellation()..cancel();

    await expectLater(
      () => tools['save_memory']!.execute(context(cancellation: cancellation), {
        'value': 'Should not save',
        'kind': 'fact',
      }),
      throwsA(isA<ToolCancelledException>()),
    );
    await expectLater(
      () => tools['correct_memory']!.execute(
        context(cancellation: cancellation),
        {'id': item.id, 'value': 'Should not update'},
      ),
      throwsA(isA<ToolCancelledException>()),
    );
    await expectLater(
      () => tools['delete_memory']!.execute(
        context(cancellation: cancellation),
        {'id': item.id},
      ),
      throwsA(isA<ToolCancelledException>()),
    );
    expect((await memory.getById(item.id))!.item.value, 'Keep me');
  });
}
