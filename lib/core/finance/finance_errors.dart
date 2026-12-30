/// Why a finance operation could not be completed.
///
/// The codes are stable for callers; the message is safe to show to the user
/// because it never contains an amount, a note or a category name.
enum FinanceErrorCode {
  /// A category name is empty or longer than the allowed length.
  invalidCategoryName,

  /// The name of a bill or goal is empty or longer than the allowed length.
  invalidName,

  /// A category kind is not `expense` or `income`.
  invalidCategoryKind,

  /// A transaction kind is not `expense` or `income`.
  invalidTransactionKind,

  /// An amount is negative, not positive where it must be, or above the
  /// supported maximum.
  invalidAmount,

  /// A transaction note is longer than the allowed length.
  invalidNote,

  /// A currency code is not three uppercase letters.
  invalidCurrency,

  /// Only one of the two range bounds was given, or the range is empty.
  invalidDateRange,

  /// A read limit is outside its allowed bounds.
  invalidLimit,

  /// Two arguments contradict each other.
  conflictingArguments,

  /// No active category exists with that id.
  categoryNotFound,

  /// No active transaction exists with that id.
  transactionNotFound,

  /// No active budget exists with that id.
  budgetNotFound,

  /// No active bill exists with that id.
  billNotFound,

  /// The bill was already paid for that due date.
  billAlreadyPaid,

  /// No active goal exists with that id.
  goalNotFound,

  /// An active budget already exists for the category.
  budgetAlreadyExists,

  /// The database write failed for an unexpected reason.
  storageFailure,
}

/// A typed finance failure: validation, a missing record or a storage error.
///
/// Raw database errors never escape the finance service; they are converted
/// into this exception with a safe [message].
class FinanceException implements Exception {
  const FinanceException(this.code, this.message);

  /// What went wrong, for programmatic handling.
  final FinanceErrorCode code;

  /// A short, safe explanation that contains no financial data.
  final String message;

  @override
  String toString() => message;
}
