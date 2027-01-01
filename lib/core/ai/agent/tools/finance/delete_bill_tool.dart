import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Soft-deletes an active recurring bill.
class DeleteBillTool
    implements AgentTool, ChecksChange, FindsTarget, NamesTarget {
  DeleteBillTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'delete_bill';

  @override
  String get description =>
      'Soft-delete a recurring bill by id. Payments already made stay.';

  @override
  String get risk => ToolRisk.destructive;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.bills,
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
  Future<String?> targetName(Map<String, Object?> arguments) async =>
      (await _finance.getBill('${arguments['id']}'))?.name;

  @override
  Future<TargetMatches> findTargets(String words) async =>
      FinanceToolSupport.billTargets(await _finance.findBills(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      await _finance.deleteBill(id);
      return ToolResult(FinanceToolSupport.deletedResult(id));
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _finance.getBill(FinanceToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => deletedState(before, after);
}
