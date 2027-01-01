import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Updates an active recurring bill.
class UpdateBillTool
    implements AgentTool, ChecksChange, FindsTarget, FindsCategory {
  UpdateBillTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'update_bill';

  @override
  String get description =>
      'Update a recurring bill by id. Omitted fields stay unchanged. Use '
      'pay_bill to record a payment.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.bills,
    ToolOperation.change,
    RepeatEffect.sets,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.irreversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxIdLength,
      },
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
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<TargetMatches> findTargets(String words) async =>
      FinanceToolSupport.billTargets(await _finance.findBills(words));

  @override
  Future<String?> findCategoryId(String name, {String? kind}) =>
      FinanceToolSupport.findCategoryId(_finance, name, kind: 'expense');

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);
    if (arguments.values.nonNulls.length < 2) {
      throw const ToolValidationException(
        'At least one field must be provided',
      );
    }
    final name = ToolArguments.optionalString(arguments, 'name');
    final amountMinor = ToolArguments.optionalInt(arguments, 'amount_minor');
    final currency = ToolArguments.optionalString(arguments, 'currency');
    final frequency = FinanceToolSupport.optionalFrequency(arguments);
    final dueOn = FinanceToolSupport.optionalDate(arguments, 'due_on');
    final categoryId = FinanceToolSupport.optionalId(arguments, 'category_id');
    final onCalendar = arguments['show_on_calendar'] == null
        ? null
        : ToolArguments.optionalBool(arguments, 'show_on_calendar');

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final bill = await _finance.updateBill(
        id,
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
        'updated': true,
      });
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
  }) => FinanceToolSupport.compareBill(after, arguments);
}
