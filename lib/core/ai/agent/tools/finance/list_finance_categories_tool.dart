import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Lists active finance categories with bounded summaries.
class ListFinanceCategoriesTool implements AgentTool {
  ListFinanceCategoriesTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'list_finance_categories';

  @override
  String get description =>
      'List finance categories. Returns bounded '
      'summaries (id, name, kind) only.';

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolBehavior get behavior => const ToolBehavior(
    ApplicationAreaId.finances,
    ToolOperation.find,
    RepeatEffect.reads,
  );

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => {
    'type': 'object',
    'properties': {
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': FinanceToolSupport.maxListLimit,
      },
    },
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final limit =
        ToolArguments.optionalInt(arguments, 'limit') ??
        FinanceToolSupport.defaultListLimit;

    return FinanceToolSupport.guard(() async {
      final categories = await _finance.listActiveCategories(limit: limit);
      return ToolResult(FinanceToolSupport.categoryListResult(categories));
    });
  }
}
