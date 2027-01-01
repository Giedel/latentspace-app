import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Creates a category budget and returns a compact summary.
class CreateBudgetTool implements AgentTool, ChecksChange {
  CreateBudgetTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'create_budget';

  @override
  String get description =>
      'Create a monthly category budget. Only one active '
      'budget exists per category. The limit is a non-negative integer in '
      'minor units with a three-letter currency code. Returns a compact '
      'summary.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.finances,
    ToolOperation.add,
    RepeatEffect.adds,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.irreversible;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'category_id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxIdLength,
      },
      'amount_minor': {
        'type': 'integer',
        'minimum': 0,
        'maximum': FinanceService.maxAmountMinor,
      },
      'currency': {'type': 'string', 'minLength': 3, 'maxLength': 3},
    },
    'required': ['category_id', 'amount_minor', 'currency'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final categoryId = FinanceToolSupport.optionalId(arguments, 'category_id');
    if (categoryId == null) {
      throw const ToolValidationException('category_id is required');
    }
    final amountMinor = FinanceToolSupport.requireInt(
      arguments,
      'amount_minor',
    );
    final currency = FinanceToolSupport.requireCurrency(arguments);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final budget = await _finance.createBudget(
        id: context.toolCallId,
        categoryId: categoryId,
        amountMinor: amountMinor,
        currency: currency,
      );
      return ToolResult(FinanceToolSupport.createdBudgetResult(budget));
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    return id == null ? null : _finance.getBudget(id);
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareBudget(after, arguments);
}
