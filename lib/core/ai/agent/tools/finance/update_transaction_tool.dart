import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_exceptions.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Updates an active finance transaction and returns a compact summary.
class UpdateTransactionTool
    implements AgentTool, ChecksChange, FindsTarget, FindsCategory {
  UpdateTransactionTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'update_transaction';

  @override
  String get description =>
      'Update an active transaction by id. Supply at least one field; omitted '
      'fields stay unchanged. Set clear_category to remove the category, or '
      'give a category id, but never both. Returns a compact summary.';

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
      'kind': {
        'type': 'string',
        'enum': ['expense', 'income'],
      },
      'amount_minor': {
        'type': 'integer',
        'minimum': 1,
        'maximum': FinanceService.maxAmountMinor,
      },
      'currency': {'type': 'string', 'minLength': 3, 'maxLength': 3},
      'category_id': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxIdLength,
      },
      'clear_category': {'type': 'boolean'},
      'note': {'type': 'string', 'maxLength': FinanceToolSupport.maxNoteLength},
      'occurred_at': {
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
  Future<TargetMatches> findTargets(String words) =>
      FinanceToolSupport.findTransactions(_finance, words);

  @override
  Future<String?> findCategoryId(String name, {String? kind}) =>
      FinanceToolSupport.findCategoryId(_finance, name, kind: kind);

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = FinanceToolSupport.requireId(arguments);
    final kind = ToolArguments.optionalString(arguments, 'kind');
    final amountMinor = ToolArguments.optionalInt(arguments, 'amount_minor');
    final currency = ToolArguments.optionalString(arguments, 'currency');
    final categoryId = FinanceToolSupport.optionalId(arguments, 'category_id');
    final clearCategory = ToolArguments.optionalBool(
      arguments,
      'clear_category',
    );
    final note = ToolArguments.optionalString(arguments, 'note');
    final occurredAt = FinanceToolSupport.optionalDate(
      arguments,
      'occurred_at',
    );
    if (kind == null &&
        amountMinor == null &&
        currency == null &&
        categoryId == null &&
        !clearCategory &&
        note == null &&
        occurredAt == null) {
      throw const ToolValidationException(
        'At least one field must be provided',
      );
    }
    final resolvedKind = kind == null
        ? null
        : FinanceToolSupport.requireKind(arguments);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final transaction = await _finance.updateTransaction(
        id,
        kind: resolvedKind,
        amountMinor: amountMinor,
        currency: currency,
        categoryId: categoryId,
        clearCategory: clearCategory,
        note: note,
        occurredAt: occurredAt,
      );
      return ToolResult(
        FinanceToolSupport.updatedTransactionResult(transaction),
      );
    });
  }

  @override
  Future<Object?> stored(ToolContext context, Map<String, Object?> arguments) =>
      _finance.getTransaction(FinanceToolSupport.requireId(arguments));

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareTransaction(after, arguments);
}
