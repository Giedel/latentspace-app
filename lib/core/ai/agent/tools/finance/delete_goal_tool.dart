import '../../../../finance/finance_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Soft-deletes an active savings goal.
class DeleteGoalTool implements AgentTool, FindsTarget, NamesTarget {
  DeleteGoalTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'delete_goal';

  @override
  String get description => 'Soft-delete a savings goal by id.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolReversibility get reversibility =>
      ToolReversibility.conditionallyReversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxIdLength,
      },
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<String?> targetName(Map<String, Object?> arguments) async =>
      (await _finance.getGoal('${arguments['id']}'))?.name;

  @override
  Future<TargetMatches> findTargets(String words) async =>
      FinanceToolSupport.goalTargets(await _finance.findGoals(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      await _finance.deleteGoal(id);
      return ToolResult(FinanceToolSupport.deletedResult(id));
    });
  }
}
