import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Updates an active budget and returns a compact summary.
class UpdateBudgetTool implements AgentTool, ChecksChange {
  UpdateBudgetTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'update_budget';

  @override
  String get description =>
      'Update an active budget by id. Supply at least one of the limit or '
      'currency; omitted fields stay unchanged. Returns a compact summary.';

  @override
  String get risk => ToolRisk.change;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.finances,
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
      'amount_minor': {
        'type': 'integer',
        'minimum': 0,
        'maximum': FinanceService.maxAmountMinor,
      },
      'currency': {'type': 'string', 'minLength': 3, 'maxLength': 3},
    },
    'required': ['id'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);
    final amountMinor = ToolArguments.optionalInt(arguments, 'amount_minor');
    final currency = ToolArguments.optionalString(arguments, 'currency');
    if (amountMinor == null && currency == null) {
      throw const ToolValidationException(
        'At least one field must be provided',
      );
    }

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final budget = await _finance.updateBudget(
        id,
        amountMinor: amountMinor,
        currency: currency,
      );
      return ToolResult(FinanceToolSupport.updatedBudgetResult(budget));
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _finance.getBudget(FinanceToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareBudget(after, arguments);
}
