import 'memory_models.dart';

/// A typed memory failure: invalid input, a missing record, a state conflict
/// or a storage error.
///
/// The message is safe to show to the user: it never contains the memory
/// value, a tag, a link target or any other stored content. Only the code and
/// optional identifiers are available for programmatic handling.
class MemoryException implements Exception {
  const MemoryException(
    this.code,
    this.message, {
    this.memoryId,
    this.memoryKey,
  });

  /// What went wrong, for programmatic handling.
  final MemoryErrorCode code;

  /// A short, fixed explanation that contains no memory content.
  final String message;

  /// The memory the failure is about, when one is known.
  final String? memoryId;

  /// The normalized memory key the failure is about, when one is known.
  final String? memoryKey;

  @override
  String toString() => message;
}
