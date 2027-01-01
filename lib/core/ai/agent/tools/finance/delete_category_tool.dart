import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Soft-deletes an active finance category.
class DeleteCategoryTool implements AgentTool, NamesTarget {
  DeleteCategoryTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'delete_category';

  @override
  String get description =>
      'Soft-delete an active category by id. Its transactions stay stored and '
      'are treated as uncategorized; this tool never permanently deletes the '
      'category.';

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
    for (final category in await _finance.listActiveCategories()) {
      if (category.id == arguments['id']) return category.name;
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
      await _finance.deleteCategory(id);
      return ToolResult(FinanceToolSupport.deletedResult(id));
    });
  }
}
