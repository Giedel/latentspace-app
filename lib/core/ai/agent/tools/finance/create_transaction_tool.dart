import '../../../../finance/finance_service.dart';
import '../../agent_status.dart';
import '../agent_tool.dart';
import '../tool_arguments.dart';
import '../tool_reversibility.dart';
import 'finance_tool_support.dart';

/// Creates a finance transaction and returns a compact summary.
class CreateTransactionTool implements AgentTool {
  CreateTransactionTool(this._finance);

  final FinanceService _finance;

  @override
  String get name => 'create_transaction';

  @override
  String get description =>
      'Create an income or expense transaction. Amounts are positive integer '
      'minor units (for example cents) with a three-letter currency code. '
      'An optional category id must name an active category. The occurrence '
      'date is stored as a calendar date. Returns a compact summary.';

  @override
  String get risk => ToolRisk.destructive;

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
    'required': ['kind', 'amount_minor', 'currency', 'occurred_at'],
    'additionalProperties': false,
  };

  @override
  ToolAvailability get availability => const ToolAvailability();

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
    final occurredAt = FinanceToolSupport.requireDate(arguments, 'occurred_at');

    return FinanceToolSupport.guard(() async {
      context.throwIfCancelled();
      final transaction = await _finance.createTransaction(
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
}
