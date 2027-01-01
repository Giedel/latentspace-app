import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Renames an active finance category.
class UpdateCategoryTool implements AgentTool, ChecksChange {
  UpdateCategoryTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'update_category';

  @override
  String get description =>
      'Rename an active finance category by id. The category kind cannot be '
      'changed. Returns a compact summary.';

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
      'name': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceService.maxCategoryNameLength,
      },
    },
    'required': ['id', 'name'],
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
    final name = ToolArguments.requireString(arguments, 'name');

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final category = await _finance.renameCategory(id, name);
      return ToolResult(FinanceToolSupport.updatedCategoryResult(category));
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _finance.getCategory(FinanceToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareCategory(after, arguments);
}
