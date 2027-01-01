import '../../../../memory/memory_errors.dart';
import '../../../../memory/memory_models.dart';
import '../../../../memory/memory_policy.dart';
import '../../../../memory/memory_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'memory_tool_support.dart';

/// Saves a derived memory through [MemoryService.contribute].
///
/// Writes are marked [MemoryOrigin.agent] so retention and policy rules apply.
class SaveMemoryTool implements AgentTool, ChecksChange {
  SaveMemoryTool(this._memory);

  final MemoryService _memory;

  @override
  String get name => 'save_memory';

  @override
  String get description =>
      'Save a concise user fact, preference, or routine to shared memory. '
      'Never store passwords, tokens, API keys, or secrets.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.memory,
    ToolOperation.add,
    RepeatEffect.adds,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.irreversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'value': {
        'type': 'string',
        'minLength': 1,
        'maxLength': MemoryToolSupport.maxValueLength,
      },
      'kind': {
        'type': 'string',
        'enum': MemoryKind.values.map((k) => k.wire).toList(growable: false),
      },
      'memory_key': {
        'type': 'string',
        'minLength': 1,
        'maxLength': MemoryToolSupport.maxKeyLength,
      },
      'tags': {
        'type': 'array',
        'maxItems': MemoryToolSupport.maxTags,
        'items': {
          'type': 'string',
          'minLength': 1,
          'maxLength': MemoryToolSupport.maxTagLength,
        },
      },
    },
    'required': ['value', 'kind'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) {
    final value = ToolArguments.requireString(arguments, 'value');
    final kind = MemoryToolSupport.requireKind(arguments);
    final memoryKey = ToolArguments.optionalString(arguments, 'memory_key');
    final tags = MemoryToolSupport.optionalTags(arguments);

    return MemoryToolSupport.guard(() async {
      context.throwIfCancelled();
      final policy = const MemoryPolicy();
      final normalizedValue = policy.normalizeValue(value);
      final normalizedWorkspaceId = policy.validateWorkspaceId(
        context.workspaceId,
      );
      final sensitivity = policy.sensitivityFor(
        kind: kind,
        normalizedValue: normalizedValue,
      );
      if (sensitivity != MemorySensitivity.normal) {
        throw const ToolExecutionException(
          MemoryToolSupport.notAccessibleMessage,
        );
      }
      final MemoryWriteResult result;
      try {
        result = await _memory.contribute(
          MemoryContribution(
            id: context.toolCallId,
            value: value,
            kind: kind,
            origin: MemoryOrigin.agent,
            source: const MemorySource(
              type: MemorySourceType.conversation,
              label: 'Assistant conversation',
            ),
            memoryKey: memoryKey,
            tags: tags,
            workspaceId: normalizedWorkspaceId,
          ),
        );
      } on MemoryException catch (error) {
        if (error.code == MemoryErrorCode.memoryConflict && memoryKey != null) {
          final normalizedKey = policy.normalizeMemoryKey(memoryKey);
          final hasAccessibleConflict = await _hasAccessibleKeyConflict(
            normalizedKey: normalizedKey,
            workspaceId: normalizedWorkspaceId,
          );
          if (!hasAccessibleConflict) {
            throw const ToolExecutionException(
              MemoryToolSupport.notAccessibleMessage,
            );
          }
        }
        rethrow;
      }
      if (!MemoryToolSupport.isAgentAccessible(
        result.item,
        workspaceId: normalizedWorkspaceId,
      )) {
        throw const ToolExecutionException(
          MemoryToolSupport.notAccessibleMessage,
        );
      }
      return ToolResult({
        'id': result.item.id,
        'kind': result.item.kind,
        'outcome': result.outcome.name,
        'revision': result.item.revision,
        'at_or_above_quota': result.quota.isAtOrAboveCap,
      });
    });
  }

  Future<bool> _hasAccessibleKeyConflict({
    required String? normalizedKey,
    required String? workspaceId,
  }) async {
    var offset = 0;
    while (true) {
      final page = await _memory.query(
        MemoryQuery(
          state: MemoryState.active,
          sensitivity: MemorySensitivity.normal,
          workspaceId: workspaceId,
          limit: MemoryQuery.maxLimit,
          offset: offset,
        ),
      );
      if (page.any(
        (hit) =>
            MemoryToolSupport.isAgentAccessible(
              hit.item,
              workspaceId: workspaceId,
            ) &&
            hit.item.memoryKey == normalizedKey,
      )) {
        return true;
      }
      if (page.length < MemoryQuery.maxLimit) {
        return false;
      }
      offset += MemoryQuery.maxLimit;
    }
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    final created = id == null ? null : await _memory.getById(id);
    if (created != null) return created.item;
    // Saving what is already known keeps the memory there is.
    return MemoryToolSupport.guard(
      () => _memory.findSame(
        ToolArguments.requireString(arguments, 'value'),
        workspaceId: context.workspaceId,
      ),
    );
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => ChangeState.of(
    isAsRequested:
        after is MemoryItem && MemoryToolSupport.hasValueOf(after, arguments),
  );
}
