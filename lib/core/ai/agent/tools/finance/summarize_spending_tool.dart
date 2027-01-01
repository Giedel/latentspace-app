import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Summarizes one month of spending, budgets and income.
class SummarizeSpendingTool implements AgentTool {
  SummarizeSpendingTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'summarize_spending';

  @override
  String get description =>
      'Summarize one month of income, spending and budgets. Gives income, '
      'expense and net per currency, totals per category, and whether '
      'uncategorized spending or several currencies are present. Insights '
      'compare with earlier months and say what is safe to spend. Give the '
      'month as an ISO-8601 date; any day of the month works. Amounts are '
      'integer minor units and are never converted between currencies.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.finances,
    ToolOperation.read,
    RepeatEffect.reads,
    isCommon: true,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'month': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxDateLength,
      },
    },
    'required': ['month'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final month = FinanceToolSupport.requireDate(arguments, 'month');

    return FinanceToolSupport.guard(() async {
      final summary = await _finance.getMonthSummary(month);
      final insights = await _finance.getInsights(month);
      return ToolResult({
        ...FinanceToolSupport.summaryResult(summary),
        'insights': FinanceToolSupport.insightsResult(insights),
      });
    });
  }
}
