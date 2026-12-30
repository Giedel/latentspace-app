import '../../../core/finance/bill_schedule.dart';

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

/// A bill form's values, ready for the finance controller.
class FinanceBillDraft {
  const FinanceBillDraft({
    this.id,
    required this.name,
    required this.amountMinor,
    required this.currency,
    required this.frequency,
    required this.dueOn,
    this.isScheduleChanged = true,
    this.categoryId,
    required this.showOnCalendar,
  });

  /// Null creates a bill; otherwise the bill to update.
  final String? id;
  final String name;
  final int amountMinor;
  final String currency;
  final BillFrequency frequency;

  /// Calendar date of the next payment.
  final DateTime dueOn;

  /// Whether [frequency] or [dueOn] differ from the stored bill.
  final bool isScheduleChanged;
  final String? categoryId;
  final bool showOnCalendar;
}

/// A savings goal form's values, ready for the finance controller.
class FinanceGoalDraft {
  const FinanceGoalDraft({
    this.id,
    required this.name,
    required this.targetMinor,
    required this.currency,
    this.targetDate,
  });

  /// Null creates a goal; otherwise the goal to update.
  final String? id;
  final String name;
  final int targetMinor;

  /// Fixed once the goal exists.
  final String currency;
  final DateTime? targetDate;
}
