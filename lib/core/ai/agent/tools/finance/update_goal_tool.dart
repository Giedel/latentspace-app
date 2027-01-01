import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Updates an active savings goal.
class UpdateGoalTool implements AgentTool, ChecksChange, FindsTarget {
  UpdateGoalTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'update_goal';

  @override
  String get description =>
      'Update a savings goal by id. Use add_to_goal to change what is saved.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.goals,
    ToolOperation.change,
    RepeatEffect.sets,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.irreversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxIdLength,
      },
      'name': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceService.maxNameLength,
      },
      'target_minor': {
        'type': 'integer',
        'minimum': 1,
        'maximum': FinanceService.maxAmountMinor,
      },
      'target_date': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxDateLength,
      },
    },
    'required': ['id'],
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
    if (arguments.values.nonNulls.length < 2) {
      throw const ToolValidationException(
        'At least one field must be provided',
      );
    }
    final name = ToolArguments.optionalString(arguments, 'name');
    final targetMinor = ToolArguments.optionalInt(arguments, 'target_minor');
    final targetDate = FinanceToolSupport.optionalDate(
      arguments,
      'target_date',
    );

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final goal = await _finance.updateGoal(
        id,
        name: name,
        targetMinor: targetMinor,
        targetDate: targetDate,
      );
      return ToolResult({
        ...FinanceToolSupport.goalSummary(goal),
        'updated': true,
      });
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _finance.getGoal(FinanceToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareGoal(after, arguments);
}
