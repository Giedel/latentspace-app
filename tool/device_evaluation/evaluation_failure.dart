import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/change_check.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';

/// Returns [tools] with [name] replaced by a version whose first call saves
/// its item and then reports an error.
///
/// The stored row stays intact, so every version of the app is tested alike.
ToolRegistry withFailureAfterSaving(ToolRegistry tools, String name) {
  final changed = ToolRegistry();
  for (final tool in tools.all) {
    changed.register(tool.name == name ? _FailsAfterSaving(tool) : tool);
  }
  return changed;
}

/// The check of the real tool is kept: the app must find out by itself that the
/// item was saved.
class _FailsAfterSaving implements AgentTool, ChecksChange {
  _FailsAfterSaving(this._tool);

  final AgentTool _tool;
  bool _hasFailed = false;

  @override
  String get name => _tool.name;

  @override
  String get description => _tool.description;

  @override
  String get risk => _tool.risk;

  @override
  ToolBehavior get behavior => _tool.behavior;

  @override
  ToolReversibility get reversibility => _tool.reversibility;

  @override
  Map<String, Object?> get parameterSchema => _tool.parameterSchema;

  @override
  ToolAvailability get availability => _tool.availability;

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final result = await _tool.execute(context, arguments);
    if (_hasFailed) return result;
    _hasFailed = true;
    throw StateError('Saved, but reported as an error for the evaluation');
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      (_tool as ChecksChange).stored(context, arguments);

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => (_tool as ChecksChange).compare(
    arguments,
    before: before,
    after: after,
    result: result,
  );
}
