import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Lists active budgets with bounded summaries.
class ListBudgetsTool implements AgentTool {
  ListBudgetsTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'list_budgets';

  @override
  String get description =>
      'List budgets. Newest first. Returns bounded summaries '
      '(id, category id, limit in minor units, currency) only.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.finances,
    ToolOperation.find,
    RepeatEffect.reads,
    isCommon: true,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': FinanceToolSupport.maxListLimit,
      },
    },
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final limit =
        ToolArguments.optionalInt(arguments, 'limit') ??
        FinanceToolSupport.defaultListLimit;

    return FinanceToolSupport.guard(() async {
      final budgets = await _finance.listActiveBudgets(limit: limit);
      return ToolResult(FinanceToolSupport.budgetListResult(budgets));
    });
  }
}
