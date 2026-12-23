/// A transaction form's values, ready for the finance controller.
class FinanceTransactionDraft {
  const FinanceTransactionDraft({
    this.id,
    required this.kind,
    required this.amountMinor,
    required this.currency,
    this.categoryId,
    this.note = '',
    required this.occurredAt,
  });

  /// Null creates a transaction; otherwise the transaction to update.
  final String? id;

  /// `expense` or `income`.
  final String kind;

  /// Amount in minor units, always positive.
  final int amountMinor;

  /// ISO 4217 currency code.
  final String currency;

  /// Optional category; null leaves the transaction uncategorized.
  final String? categoryId;

  final String note;

  /// Calendar date of the transaction.
  final DateTime occurredAt;
}

/// A budget form's values, ready for the finance controller.
class FinanceBudgetDraft {
  const FinanceBudgetDraft({
    this.id,
    required this.categoryId,
    required this.amountMinor,
    required this.currency,
  });

  /// Null creates a budget; otherwise the budget to update.
  final String? id;

  final String categoryId;

  /// Monthly limit in minor units.
  final int amountMinor;

  /// ISO 4217 currency code.
  final String currency;
}
