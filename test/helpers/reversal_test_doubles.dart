import 'package:drift/drift.dart' show Value;
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';

/// Records every entry it is asked to reverse and returns a scripted result.
class RecordingReversalHandler implements ReversalHandler {
  RecordingReversalHandler(
    this.domain, {
    this.result = const ReversalResult.reversed(),
    this.error,
    this.supportedActions,
  });

  @override
  final String domain;

  /// Returned for every supported entry unless [error] is set.
  final ReversalResult result;

  /// When set, [reverse] records the entry and then throws this error.
  final Object? error;

  /// Actions this handler supports; null means every action.
  final Set<String>? supportedActions;

  final List<DomainActionJournalEntry> reversedEntries = [];

  @override
  bool supports(DomainActionJournalEntry entry) =>
      supportedActions == null || supportedActions!.contains(entry.action);

  @override
  Future<ReversalResult> reverse(DomainActionJournalEntry entry) async {
    reversedEntries.add(entry);
    final failure = error;
    if (failure != null) throw failure;
    return result;
  }
}

/// Companion for inserting one journal entry in tests.
DomainActionJournalCompanion journalEntry({
  required String id,
  required String taskId,
  String domain = 'notes',
  String action = 'update',
  String targetId = 'note-1',
  String? priorStateJson = '{"title":"before"}',
  String expectedStateJson = '{"title":"after"}',
  String status = 'pending',
  int attempts = 0,
  DateTime? resolvedAt,
}) {
  return DomainActionJournalCompanion.insert(
    id: id,
    taskId: taskId,
    domain: domain,
    action: action,
    targetId: targetId,
    priorStateJson: Value(priorStateJson),
    expectedStateJson: expectedStateJson,
    status: Value(status),
    attempts: Value(attempts),
    resolvedAt: Value(resolvedAt),
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}
