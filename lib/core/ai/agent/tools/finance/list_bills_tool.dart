import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Lists recurring bills, soonest due first.
class ListBillsTool implements AgentTool {
  ListBillsTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'list_bills';

  @override
  String get description =>
      'List recurring bills. The next one due comes first.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.bills,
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
      final bills = await _finance.listActiveBills();
      return ToolResult(FinanceToolSupport.billListResult(bills));
    });
  }
}
