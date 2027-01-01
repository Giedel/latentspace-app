import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Soft-deletes an active finance transaction.
class DeleteTransactionTool
    implements AgentTool, ChecksChange, NamesTarget, FindsTarget {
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
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.finances,
    ToolOperation.delete,
    RepeatEffect.sets,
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
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<String?> targetName(Map<String, Object?> arguments) async {
    final item = await _finance.getTransaction('${arguments['id']}');
    return item == null ? null : FinanceToolSupport.transactionLabel(item);
  }

  @override
  Future<TargetMatches> findTargets(String words) =>
      FinanceToolSupport.findTransactions(_finance, words);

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

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _finance.getTransaction(FinanceToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => deletedState(before, after);
}
