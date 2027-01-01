import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Adds money to a savings goal, or takes some out.
class AddToGoalTool implements AgentTool, FindsTarget {
  AddToGoalTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'add_to_goal';

  @override
  String get description =>
      'Add money to a savings goal, or take some out. It is not a transaction, '
      'so spending stays the same.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.goals,
    ToolOperation.change,
    RepeatEffect.adds,
  );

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
      'amount_minor': {
        'type': 'integer',
        'minimum': 1,
        'maximum': FinanceService.maxAmountMinor,
      },
      'direction': {
        'type': 'string',
        'enum': ['add', 'take_out'],
      },
    },
    'required': ['id', 'amount_minor'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<TargetMatches> findTargets(String words) async =>
      FinanceToolSupport.goalTargets(await _finance.findGoals(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);
    final amount = FinanceToolSupport.requireInt(arguments, 'amount_minor');
    if (amount < 1) {
      throw const ToolValidationException('amount_minor must be above zero');
    }
    final isTakenOut =
        ToolArguments.optionalString(arguments, 'direction') == 'take_out';

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final goal = await _finance.addToGoal(id, isTakenOut ? -amount : amount);
      return ToolResult({
        ...FinanceToolSupport.goalSummary(goal),
        'updated': true,
      });
    });
  }
}
