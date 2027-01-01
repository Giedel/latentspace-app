import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Creates a savings goal.
class CreateGoalTool implements AgentTool, ChecksChange {
  CreateGoalTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'create_goal';

  @override
  String get description =>
      'Create a savings goal. Amounts are integer minor units.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.goals,
    ToolOperation.add,
    RepeatEffect.adds,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.irreversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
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
      'currency': {'type': 'string', 'minLength': 3, 'maxLength': 3},
      'saved_minor': {
        'type': 'integer',
        'minimum': 0,
        'maximum': FinanceService.maxAmountMinor,
      },
      'target_date': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxDateLength,
      },
    },
    'required': ['name', 'target_minor', 'currency'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final name = ToolArguments.requireString(arguments, 'name');
    final targetMinor = FinanceToolSupport.requireInt(
      arguments,
      'target_minor',
    );
    final currency = FinanceToolSupport.requireCurrency(arguments);
    final savedMinor = ToolArguments.optionalInt(arguments, 'saved_minor');
    final targetDate = FinanceToolSupport.optionalDate(
      arguments,
      'target_date',
    );

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final goal = await _finance.createGoal(
        id: context.toolCallId,
        name: name,
        targetMinor: targetMinor,
        currency: currency,
        savedMinor: savedMinor ?? 0,
        targetDate: targetDate,
      );
      return ToolResult({
        ...FinanceToolSupport.goalSummary(goal),
        'created': true,
      });
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    return id == null ? null : _finance.getGoal(id);
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareGoal(after, arguments);
}
