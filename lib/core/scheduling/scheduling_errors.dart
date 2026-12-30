/// Raised when scheduling input cannot be handled safely.
///
/// Parsing an unsupported recurrence rule or expanding an impossible range
/// fails with this exception instead of guessing an approximation.
class SchedulingValidationException implements Exception {
  /// Creates a validation error with a human-readable [message].
  const SchedulingValidationException(this.message);

  /// A short explanation of what was rejected.
  final String message;

  @override
  String toString() => message;
}

/// Raised when an active to-do list already has the name.
class ListNameTakenException extends SchedulingValidationException {
  const ListNameTakenException() : super('A list with this name exists');
}

/// Raised when a reminder is set to a time that has already passed, because
/// it could never alert.
class PastReminderException extends SchedulingValidationException {
  const PastReminderException()
    : super('A reminder needs a time in the future');
}
