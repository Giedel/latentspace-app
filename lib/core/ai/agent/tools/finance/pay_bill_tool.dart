import '../../../../database/app_database.dart'
    show FinanceBill, FinanceTransaction;
import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Records one payment of a recurring bill.
class PayBillTool implements AgentTool, ChecksChange, FindsTarget {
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
      final payment = await _finance.payBill(
        id,
        paidOn: paidOn,
        transactionId: context.toolCallId,
      );
      return ToolResult({
        ...FinanceToolSupport.billSummary(payment.bill),
        'paid': true,
        'paid_due_on': FinanceToolSupport.dateOnly(payment.dueOn),
        'transaction_id': payment.transaction.id,
      });
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final bill = await _finance.getBill(
      FinanceToolSupport.requireId(arguments),
    );
    final id = context.toolCallId;
    return (
      bill: bill,
      expense: id == null ? null : await _finance.getTransaction(id),
    );
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) {
    if (before is! _Payment || after is! _Payment) return ChangeState.other;
    final (bill: oldBill, expense: _) = before;
    final (:bill, :expense) = after;
    if (expense == null || oldBill == null) return ChangeState.other;
    final isPaid =
        expense.amountMinor == oldBill.amountMinor &&
        expense.currency == oldBill.currency &&
        hasValue(
          FinanceToolSupport.optionalDate(arguments, 'paid_on'),
          expense.occurredAt,
        ) &&
        bill != null &&
        bill.nextDueOn.isAfter(oldBill.nextDueOn);
    return isPaid ? ChangeState.asRequested : ChangeState.partly;
  }
}

/// The bill and the expense that has the id of the call.
typedef _Payment = ({FinanceBill? bill, FinanceTransaction? expense});
