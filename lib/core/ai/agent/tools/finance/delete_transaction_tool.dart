import '../../../../finance/finance_service.dart';
import '../../../../finance/money.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Soft-deletes an active finance transaction.
class DeleteTransactionTool implements AgentTool, NamesTarget {
  DeleteTransactionTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'delete_transaction';

  @override
  String get description =>
      'Soft-delete an active transaction by id. The row stays stored and is '
      'excluded from lists and summaries; this tool never permanently deletes '
      'it.';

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
  Future<String?> targetName(Map<String, Object?> arguments) async {
    final item = await _finance.getTransaction('${arguments['id']}');
    if (item == null) return null;
    final money = Money(minorUnits: item.amountMinor, currency: item.currency);
    return [
      money.format(locale: 'en'),
      if (item.note.isNotEmpty) item.note,
      FinanceToolSupport.dateOnly(item.occurredAt),
    ].join(', ');
  }

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      await _finance.deleteTransaction(id);
      return ToolResult(FinanceToolSupport.deletedResult(id));
    });
  }
}
