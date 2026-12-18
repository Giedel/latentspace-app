import '../agent_status.dart';
import 'agent_tool.dart';
import 'tool_arguments.dart';
import 'tool_exceptions.dart';
import 'tool_permissions.dart';
import 'tool_registry.dart';

/// Validates arguments, applies the permission policy, and runs a tool.
class ToolExecutor {
  ToolExecutor({
    required this.registry,
    this.policy = const ToolPermissionPolicy(),
  });

  final ToolRegistry registry;
  final ToolPermissionPolicy policy;

  Future<ToolResult> execute({
    required String toolName,
    required Map<String, Object?> arguments,
    required ToolContext context,
    String approvalState = ApprovalState.notRequired,
  }) async {
    final tool = registry.find(toolName);
    if (tool == null) {
      throw UnknownToolException(toolName);
    }

    final errors = ToolArgumentValidator.validate(
      arguments,
      tool.parameterSchema,
    );
    if (errors.isNotEmpty) {
      throw ToolValidationException(errors.join('; '));
    }

    final decision = policy.evaluate(
      risk: tool.risk,
      toolName: tool.name,
      requestedState: approvalState,
    );
    if (!decision.allowed) {
      throw ToolPermissionException(
        'Tool "${tool.name}" not allowed (${decision.state}): '
        '${decision.reason}',
      );
    }

    try {
      // No await may separate this guard from the invocation below.
      context.throwIfUnavailable();
      return await tool.execute(context, arguments);
    } on ToolException {
      rethrow;
    } catch (error) {
      throw ToolExecutionException('Tool "${tool.name}" failed: $error');
    }
  }
}
