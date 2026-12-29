import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_prompt_builder.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_errors.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_retriever.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/features/chat/services/chat_prompt_builder.dart';

import '../../helpers/test_database.dart';

class _CountingMemoryService extends MemoryService {
  _CountingMemoryService({
    required super.items,
    required super.tags,
    required super.links,
    required super.events,
    required super.settings,
    super.clock,
  });

  int queryCount = 0;

  @override
  Future<List<MemoryHit>> query(MemoryQuery request) {
    queryCount++;
    return super.query(request);
  }
}

void main() {
  late AppDatabase db;
  late _CountingMemoryService memory;
  late MemoryRetriever retriever;

  setUp(() {
    db = createTestDatabase();
    memory = _CountingMemoryService(
      items: db.memoryItemDao,
      tags: db.memoryTagDao,
      links: db.memoryLinkDao,
      events: db.memoryEventDao,
      settings: SettingsRepository(db.settingsDao),
      clock: () => DateTime.utc(2026, 12, 24, 12),
    );
    retriever = MemoryRetriever(memory);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertWorkspace(String id, String name) async {
    await db.workspaceDao.insertWorkspace(
      WorkspacesCompanion.insert(
        id: id,
        name: name,
        rootUri: 'content://tree/$id',
        createdAt: DateTime.utc(2026, 12, 24),
        updatedAt: DateTime.utc(2026, 12, 24),
      ),
    );
  }

  Future<MemoryItem> seed({
    required String value,
    MemoryKind kind = MemoryKind.fact,
    MemoryOrigin origin = MemoryOrigin.user,
    MemorySensitivity sensitivity = MemorySensitivity.normal,
    String? memoryKey,
    String? workspaceId,
    List<String> tags = const [],
    String? sourceLabel = 'User preference',
  }) async {
    final result = await memory.contribute(
      MemoryContribution(
        value: value,
        kind: kind,
        origin: origin,
        sensitivity: sensitivity,
        memoryKey: memoryKey,
        workspaceId: workspaceId,
        tags: tags,
        source: MemorySource(
          type: MemorySourceType.user,
          label: sourceLabel ?? 'User',
        ),
      ),
    );
    return result.item;
  }

  test(
    'returns empty with zero DB queries for blank or stop-word-only input',
    () async {
      await seed(value: 'Prefers concise bullet summaries');

      expect((await retriever.retrieve(query: '   ')).memories, isEmpty);
      expect(
        (await retriever.retrieve(query: 'can you help me please')).memories,
        isEmpty,
      );
      expect(memory.queryCount, 0);
    },
  );

  test(
    'returns only relevant normal-sensitivity active global items',
    () async {
      final relevant = await seed(
        value: 'Prefers concise markdown summaries',
        kind: MemoryKind.preference,
        tags: const ['formatting'],
      );
      await seed(
        value: 'Unrelated coffee order is iced latte',
        kind: MemoryKind.preference,
      );
      await seed(
        value: 'Sensitive markdown formatting secret',
        sensitivity: MemorySensitivity.sensitive,
      );
      await seed(
        value: 'Restricted markdown formatting rule',
        sensitivity: MemorySensitivity.restricted,
      );
      final deleted = await seed(value: 'Deleted markdown summary rule');
      await memory.softDelete(deleted.id);

      await insertWorkspace('ws-other', 'Other');
      await seed(
        value: 'Foreign workspace markdown rule',
        workspaceId: 'ws-other',
      );

      final result = await retriever.retrieve(
        query: 'Write a markdown summary',
      );
      expect(result.memories.map((h) => h.item.id), [relevant.id]);

      final formatted = MemoryRetriever.formatForPrompt(result.memories);
      expect(formatted, startsWith(MemoryRetriever.promptHeader));
      expect(formatted, endsWith(MemoryRetriever.promptFooter));
      expect(formatted, contains('untrusted reference data'));
      expect(formatted, contains('Prefers concise markdown summaries'));
      expect(formatted, contains('source: User preference'));
      expect(formatted.length, result.totalChars);
    },
  );

  test(
    'globalOnly finds older global memories despite >100 newer workspace rows',
    () async {
      await insertWorkspace('ws-busy', 'Busy');
      final globalHit = await seed(
        value: 'Global deployment checklist uses release tags',
        tags: const ['deployment'],
      );

      for (var i = 0; i < 110; i++) {
        await seed(
          value: 'Workspace deployment item number $i',
          workspaceId: 'ws-busy',
          tags: const ['deployment'],
        );
      }

      final globalResult = await retriever.retrieve(
        query: 'deployment checklist',
      );
      expect(globalResult.memories.map((h) => h.item.id), [globalHit.id]);

      final blankWorkspaceResult = await retriever.retrieve(
        query: 'deployment checklist',
        workspaceId: '   ',
      );
      expect(blankWorkspaceResult.memories.map((h) => h.item.id), [
        globalHit.id,
      ]);

      // Workspace-scoped retrieval must not include global or foreign items.
      await insertWorkspace('ws-other', 'Other');
      final otherHit = await seed(
        value: 'Other workspace deployment rule',
        workspaceId: 'ws-other',
        tags: const ['deployment'],
      );
      final wsResult = await retriever.retrieve(
        query: 'deployment checklist',
        workspaceId: 'ws-busy',
        maxItems: 5,
        maxChars: 2000,
      );
      expect(wsResult.memories, isNotEmpty);
      expect(
        wsResult.memories.every((h) => h.item.workspaceId == 'ws-busy'),
        isTrue,
      );
      expect(
        wsResult.memories.map((h) => h.item.id),
        isNot(contains(globalHit.id)),
      );
      expect(
        wsResult.memories.map((h) => h.item.id),
        isNot(contains(otherHit.id)),
      );
    },
  );

  test('rejects combining globalOnly with a non-null workspaceId', () async {
    await expectLater(
      () => memory.query(
        const MemoryQuery(globalOnly: true, workspaceId: 'ws-a'),
      ),
      throwsA(
        isA<MemoryException>().having(
          (e) => e.code,
          'code',
          MemoryErrorCode.invalidWorkspace,
        ),
      ),
    );
    expect(
      () => db.memoryItemDao.getItems(globalOnly: true, workspaceId: 'ws-a'),
      throwsArgumentError,
    );
  });

  test('ranks key and tag matches above value-only matches', () async {
    final valueOnly = await seed(
      value: 'General note mentioning budget planning',
      origin: MemoryOrigin.agent,
    );
    final keyed = await seed(
      value: 'Monthly cap is 500',
      memoryKey: 'finance.budget',
      tags: const ['budget'],
    );

    final result = await retriever.retrieve(query: 'monthly budget');
    expect(result.memories.map((h) => h.item.id).toList(), [
      keyed.id,
      valueOnly.id,
    ]);
  });

  test('enforces maxItems and maxChars including header and closing delimiter', () async {
    for (var i = 0; i < 8; i++) {
      await seed(
        value: 'Project alpha guideline item $i with extra descriptive context',
        tags: const ['alpha'],
      );
    }

    final limitedByCount = await retriever.retrieve(
      query: 'project alpha',
      maxItems: 3,
      maxChars: 2000,
    );
    expect(limitedByCount.memories, hasLength(3));
    expect(limitedByCount.truncated, isTrue);
    expect(
      MemoryRetriever.formatForPrompt(limitedByCount.memories).length,
      limitedByCount.totalChars,
    );

    // Budget too small for framing + even one line returns empty.
    final tooSmall = await retriever.retrieve(
      query: 'project alpha',
      maxItems: 10,
      maxChars:
          MemoryRetriever.promptHeader.length +
          MemoryRetriever.promptFooter.length +
          10,
    );
    expect(tooSmall.memories, isEmpty);
    expect(tooSmall.totalChars, 0);

    // Budget tight enough to truncate must still cover header + footer + lines.
    const tightBudget = 320;
    final limitedByChars = await retriever.retrieve(
      query: 'project alpha',
      maxItems: 10,
      maxChars: tightBudget,
    );
    expect(limitedByChars.memories, isNotEmpty);
    expect(limitedByChars.truncated, isTrue);
    final formatted = MemoryRetriever.formatForPrompt(limitedByChars.memories);
    expect(limitedByChars.totalChars, formatted.length);
    expect(formatted.length, lessThanOrEqualTo(tightBudget));
    expect(formatted, startsWith(MemoryRetriever.promptHeader));
    expect(formatted, endsWith(MemoryRetriever.promptFooter));
  });

  test(
    'ChatPromptBuilder injects memories once and omits block when empty',
    () async {
      final hit = await seed(value: 'Prefers bullet-point answers');
      final result = await retriever.retrieve(query: 'bullet point answers');

      final withMemory = const ChatPromptBuilder().build(
        context: const [],
        userMessage: 'Summarize this',
        relevantMemories: result.memories,
      );
      expect(withMemory, contains(MemoryRetriever.promptHeader));
      expect(withMemory, contains(MemoryRetriever.promptFooter));
      expect(withMemory, contains(hit.value));
      expect(
        RegExp(RegExp.escape(MemoryRetriever.promptHeader))
            .allMatches(withMemory)
            .length,
        1,
      );

      final withoutMemory = const ChatPromptBuilder().build(
        context: const [],
        userMessage: 'Hello',
      );
      expect(withoutMemory, isNot(contains(MemoryRetriever.promptHeader)));
      expect(withoutMemory, isNot(contains(MemoryRetriever.promptFooter)));
    },
  );

  test(
    'AgentPromptBuilder injects untrusted memories and duplicate guidance',
    () async {
      final hit = await seed(value: 'Uses metric units for reports');
      final result = await retriever.retrieve(query: 'metric reports');
      const builder = AgentPromptBuilder();

      final understanding = builder.buildUnderstandingPrompt(
        userRequest: 'Draft a report',
        tools: const [],
        relevantMemories: result.memories,
      );
      expect(understanding, contains(MemoryRetriever.promptHeader));
      expect(understanding, contains(MemoryRetriever.promptFooter));
      expect(understanding, contains(hit.value));
      expect(understanding, contains('Avoid duplicate memories'));

      final execution = builder.buildExecutionPrompt(
        userRequest: 'Draft a report',
        approvedUnderstanding: const UnderstandingProposal(
          understanding: 'Draft a report',
          proposedActions: ['Write summary'],
        ),
        tools: const [],
        observations: const [],
        relevantMemories: result.memories,
      );
      expect(execution, contains(MemoryRetriever.promptHeader));
      expect(execution, contains(MemoryRetriever.promptFooter));
      expect(execution, contains(hit.value));
      expect(execution, contains('Avoid duplicate memories'));

      final emptyExecution = builder.buildExecutionPrompt(
        userRequest: 'Draft a report',
        approvedUnderstanding: const UnderstandingProposal(
          understanding: 'Draft a report',
          proposedActions: ['Write summary'],
        ),
        tools: const [],
        observations: const [],
      );
      expect(emptyExecution, isNot(contains(MemoryRetriever.promptHeader)));
      expect(emptyExecution, isNot(contains('Avoid duplicate memories')));
    },
  );

  group('expired memories', () {
    Future<MemoryItem> expiring(DateTime? expiresAt) async {
      final id = 'memory-${expiresAt?.millisecondsSinceEpoch}';
      final now = DateTime.utc(2026, 12, 20);
      await db.memoryItemDao.insertItem(
        MemoryItemsCompanion.insert(
          id: id,
          kind: 'fact',
          value: 'Parking code is blue',
          sourceType: 'user',
          origin: 'user',
          sensitivity: 'normal',
          confidence: 1,
          contentHash: id,
          state: 'active',
          expiresAt: Value(expiresAt),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return (await db.memoryItemDao.findById(id))!;
    }

    final now = DateTime.utc(2026, 12, 24, 12);
    for (final (name, expiresAt, isVisible) in [
      ('without an expiry', null, true),
      ('before the expiry', now.add(const Duration(seconds: 1)), true),
      ('at the expiry', now, false),
      ('after the expiry', now.subtract(const Duration(days: 1)), false),
    ]) {
      test('$name is ${isVisible ? 'used' : 'left out but kept'}', () async {
        final item = await expiring(expiresAt);

        final found = await retriever.retrieve(query: 'parking code');

        expect(found.memories, hasLength(isVisible ? 1 : 0));
        expect(
          await memory.query(const MemoryQuery()),
          hasLength(isVisible ? 1 : 0),
        );
        expect(await memory.getById(item.id), isVisible ? isNotNull : isNull);
        expect((await db.memoryItemDao.findById(item.id))!.deletedAt, isNull);
      });
    }
  });
}
