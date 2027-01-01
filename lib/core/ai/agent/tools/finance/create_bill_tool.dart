import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Creates a recurring bill.
class CreateBillTool implements AgentTool, ChecksChange, FindsCategory {
  CreateBillTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'create_bill';

  @override
  String get description =>
      'Create a recurring bill, such as rent or a subscription. It is only a '
      'plan: paying it adds the expense. Amounts are integer minor units.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.bills,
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
      'amount_minor': {
        'type': 'integer',
        'minimum': 1,
        'maximum': FinanceService.maxAmountMinor,
      },
      'currency': {'type': 'string', 'minLength': 3, 'maxLength': 3},
      'frequency': FinanceToolSupport.frequencySchema,
      'due_on': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxDateLength,
      },
      'category_id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxIdLength,
      },
      'show_on_calendar': {'type': 'boolean'},
    },
    'required': ['name', 'amount_minor', 'currency', 'frequency', 'due_on'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<String?> findCategoryId(String name, {String? kind}) =>
      FinanceToolSupport.findCategoryId(_finance, name, kind: 'expense');

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final name = ToolArguments.requireString(arguments, 'name');
    final amountMinor = FinanceToolSupport.requireInt(
      arguments,
      'amount_minor',
    );
    final currency = FinanceToolSupport.requireCurrency(arguments);
    final frequency = FinanceToolSupport.optionalFrequency(arguments);
    if (frequency == null) {
      throw const ToolValidationException('frequency is required');
    }
    final dueOn = FinanceToolSupport.requireDate(arguments, 'due_on');
    final categoryId = FinanceToolSupport.optionalId(arguments, 'category_id');
    final onCalendar = ToolArguments.optionalBool(
      arguments,
      'show_on_calendar',
      defaultValue: true,
    );

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final bill = await _finance.createBill(
        id: context.toolCallId,
        name: name,
        amountMinor: amountMinor,
        currency: currency,
        frequency: frequency,
        dueOn: dueOn,
        categoryId: categoryId,
        showOnCalendar: onCalendar,
      );
      return ToolResult({
        ...FinanceToolSupport.billSummary(bill),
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
    return id == null ? null : _finance.getBill(id);
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareBill(after, arguments);
}
