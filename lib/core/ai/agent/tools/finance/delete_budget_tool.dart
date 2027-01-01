import '../../../../finance/finance_service.dart';
import '../../../../finance/money.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Soft-deletes an active budget.
class DeleteBudgetTool implements AgentTool, ChecksChange, NamesTarget {
  DeleteBudgetTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'delete_budget';

  @override
  String get description =>
      'Soft-delete an active budget by id, freeing its category for a new '
      'budget. The row stays stored; this tool never permanently deletes it.';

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
    for (final budget in await _finance.listActiveBudgets()) {
      if (budget.id != arguments['id']) continue;
      final amount = Money(
        minorUnits: budget.amountMinor,
        currency: budget.currency,
      ).format(locale: 'en');
      final categories = await _finance.listActiveCategories();
      return [
        for (final category in categories)
          if (category.id == budget.categoryId) category.name,
        amount,
      ].join(', ');
    }
    return null;
  }

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      await _finance.deleteBudget(id);
      return ToolResult(FinanceToolSupport.deletedResult(id));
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
  }) => deletedState(before, after);
}
