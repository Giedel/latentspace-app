import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Records one payment of a recurring bill.
class PayBillTool implements AgentTool, FindsTarget {
  PayBillTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'pay_bill';

  @override
  String get description =>
      'Record a bill payment. Adds its expense and moves the due date on. '
      'Leave paid_on out for today.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.bills,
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
      'paid_on': {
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
      FinanceToolSupport.billTargets(await _finance.findBills(words));

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);
    final paidOn = FinanceToolSupport.optionalDate(arguments, 'paid_on');

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final payment = await _finance.payBill(id, paidOn: paidOn);
      return ToolResult({
        ...FinanceToolSupport.billSummary(payment.bill),
        'paid': true,
        'paid_due_on': FinanceToolSupport.dateOnly(payment.dueOn),
        'transaction_id': payment.transaction.id,
      });
    });
  }
}
