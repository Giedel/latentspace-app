import '../../../../finance/finance_service.dart';
import '../../../application_knowledge/application_knowledge_models.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../change_check.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Creates a finance transaction and returns a compact summary.
class CreateTransactionTool implements AgentTool, ChecksChange, FindsCategory {
  CreateTransactionTool(this._finance, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final FinanceService _finance;
  final DateTime Function() _clock;

  @override
  String get name => 'create_transaction';

  @override
  String get description =>
      'Add an income or an expense. Amounts are positive integer '
      'minor units (for example cents) with a three-letter currency code. '
      'An optional category id must name an active category. The occurrence '
      'date is a calendar date; leave it out for today, never guess it.';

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
      'note': {'type': 'string', 'maxLength': FinanceToolSupport.maxNoteLength},
      'occurred_at': {
        'type': 'string',
        'minLength': 1,
        'maxLength': FinanceToolSupport.maxDateLength,
      },
    },
    'required': ['kind', 'amount_minor', 'currency'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

  @override
  Future<String?> findCategoryId(String name, {String? kind}) =>
      FinanceToolSupport.findCategoryId(_finance, name, kind: kind);

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final kind = FinanceToolSupport.requireKind(arguments);
    final amountMinor = FinanceToolSupport.requireInt(
      arguments,
      'amount_minor',
    );
    final currency = FinanceToolSupport.requireCurrency(arguments);
    final categoryId = FinanceToolSupport.optionalId(arguments, 'category_id');
    final note = ToolArguments.optionalString(arguments, 'note');
    final today = _clock();
    final occurredAt =
        FinanceToolSupport.optionalDate(arguments, 'occurred_at') ??
        DateTime.utc(today.year, today.month, today.day);

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final transaction = await _finance.createTransaction(
        id: context.toolCallId,
        kind: kind,
        amountMinor: amountMinor,
        currency: currency,
        categoryId: categoryId,
        note: note ?? '',
        occurredAt: occurredAt,
      );
      return ToolResult(
        FinanceToolSupport.createdTransactionResult(transaction),
      );
    });
  }

  @override
  Future<Object?> stored(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async {
    final id = context.toolCallId;
    return id == null ? null : _finance.getTransaction(id);
  }

  @override
  ChangeState compare(
    Map<String, Object?> arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => FinanceToolSupport.compareTransaction(after, arguments);
}
