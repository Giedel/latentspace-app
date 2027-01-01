import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Lists savings goals with their progress.
class ListGoalsTool implements AgentTool {
  ListGoalsTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'list_goals';

  @override
  String get description => 'List savings goals with their progress.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.goals,
    ToolOperation.find,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {},
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    return FinanceToolSupport.guard(() async {
      final goals = await _finance.listActiveGoals();
      return ToolResult(FinanceToolSupport.goalListResult(goals));
    });
  }
}
