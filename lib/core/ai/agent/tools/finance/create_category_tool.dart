import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Creates a finance category and returns a compact summary.
class CreateCategoryTool implements AgentTool, ChecksChange {
  CreateCategoryTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'create_category';

  @override
  String get description =>
      'Create a finance category, only when the user asks for one. '
      'Returns a compact summary.';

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
      'name': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceService.maxCategoryNameLength,
      },
      'kind': {
        'type': 'string',
        'enum': ['expense', 'income'],
      },
    },
    'required': ['name', 'kind'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final name = ToolArguments.requireString(arguments, 'name');
    final kind = FinanceToolSupport.requireKind(arguments);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final category = await _finance.createCategory(
        id: context.toolCallId,
        name: name,
        kind: kind,
      );
      return ToolResult(FinanceToolSupport.createdCategoryResult(category));
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    return id == null ? null : _finance.getCategory(id);
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareCategory(after, arguments);
}
