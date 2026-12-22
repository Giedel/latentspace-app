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
