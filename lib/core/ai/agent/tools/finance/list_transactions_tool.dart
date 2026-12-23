import '../../../../finance/finance_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Lists active transactions with bounded summaries.
class ListTransactionsTool implements AgentTool {
  ListTransactionsTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'list_transactions';

  @override
  String get description =>
      'List active transactions newest first. Optionally filter by a date '
      'range: give both from and to as ISO-8601 dates (the to date is '
      'exclusive). '
      'Returns bounded summaries with truncated notes only.';

  @override
  String get risk => ToolRisk.safe;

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
      'from': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxDateLength,
      },
      'to': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxDateLength,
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
    final from = FinanceToolSupport.optionalDate(arguments, 'from');
    final to = FinanceToolSupport.optionalDate(arguments, 'to');

    return FinanceToolSupport.guard(() async {
      final transactions = await _finance.listTransactions(
        from: from,
        to: to,
        limit: limit,
      );
      return ToolResult(FinanceToolSupport.transactionListResult(transactions));
    });
  }
}
