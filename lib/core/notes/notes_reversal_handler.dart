import 'dart:convert';

import '../database/app_database.dart' show DomainActionJournalEntry;
import '../reversal/reversal_handler.dart';
import 'note_state.dart';
import 'notes_service.dart';

/// Reverses Notes actions recorded in the domain action journal.
///
/// Ownership and state come only from the trusted journal entry written by
/// [NotesService]; model-provided tool arguments are never consulted. Invalid
/// journal data is rejected before [NotesService] is called, so it can never
/// cause a Note mutation.
class NotesReversalHandler implements ReversalHandler {
  NotesReversalHandler(this._notes);

  final NotesService _notes;

  static const Set<String> _supportedActions = {'create', 'update', 'delete'};

  @override
  String get domain => 'notes';

  @override
  bool supports(DomainActionJournalEntry entry) =>
      _supportedActions.contains(entry.action);

  @override
  Future<ReversalResult> reverse(DomainActionJournalEntry entry) async {
    final expected = _parseState(entry.expectedStateJson);
    final prior = entry.priorStateJson == null
        ? null
        : _parseState(entry.priorStateJson!);
    if (entry.domain != 'notes' ||
        !supports(entry) ||
        entry.targetId.isEmpty ||
        expected == null ||
        expected.id != entry.targetId ||
        !_isValidCombination(entry.action, expected, prior)) {
      return _invalidState();
    }

    try {
      switch (entry.action) {
        case 'create':
          return _map(
            await _notes.reverseCreatedNote(entry.targetId, expected: expected),
            missingIsAlreadyReversed: true,
          );
        case 'update':
          return _map(
            await _notes.reverseUpdatedNote(
              entry.targetId,
              expected: expected,
              prior: prior!,
            ),
            missingIsAlreadyReversed: false,
          );
        case 'delete':
          return _map(
            await _notes.reverseDeletedNote(
              entry.targetId,
              expected: expected,
              prior: prior!,
            ),
            missingIsAlreadyReversed: false,
          );
      }
    } catch (_) {
      return _failed();
    }
    return _invalidState();
  }

  NoteState? _parseState(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, Object?>) return null;
      return NoteState.fromJson(decoded);
    } on FormatException {
      return null;
    }
  }

  /// Whether [expected] and [prior] form a plausible pair for [action].
  bool _isValidCombination(
    String action,
    NoteState expected,
    NoteState? prior,
  ) {
    switch (action) {
      case 'create':
        return prior == null && expected.deletedAt == null;
      case 'update':
        return prior != null &&
            prior.id == expected.id &&
            prior.deletedAt == null &&
            expected.deletedAt == null &&
            _sameInstant(prior.createdAt, expected.createdAt);
      case 'delete':
        return prior != null &&
            prior.id == expected.id &&
            prior.deletedAt == null &&
            expected.deletedAt != null &&
            _sameInstant(prior.createdAt, expected.createdAt);
    }
    return false;
  }

  ReversalResult _map(
    NoteReversalOutcome outcome, {
    required bool missingIsAlreadyReversed,
  }) {
    switch (outcome) {
      case NoteReversalOutcome.restored:
        return const ReversalResult.reversed();
      case NoteReversalOutcome.alreadyReversed:
        return const ReversalResult.skipped(
          reasonCode: 'already_reversed',
          safeMessage: 'The note action was already undone.',
        );
      case NoteReversalOutcome.stateChanged:
        return const ReversalResult.skipped(
          reasonCode: 'state_changed',
          safeMessage: 'The note changed after the task, so it was kept.',
        );
      case NoteReversalOutcome.targetMissing:
        return missingIsAlreadyReversed
            ? const ReversalResult.skipped(
                reasonCode: 'already_reversed',
                safeMessage: 'The note action was already undone.',
              )
            : const ReversalResult.failed(
                reasonCode: 'target_missing',
                safeMessage:
                    'The note no longer exists and could not be restored.',
              );
    }
  }

  ReversalResult _invalidState() => const ReversalResult.failed(
    reasonCode: 'invalid_state',
    safeMessage: 'The recorded note state was invalid.',
  );

  ReversalResult _failed() => const ReversalResult.failed(
    reasonCode: 'reversal_error',
    safeMessage: 'The note action could not be reversed safely.',
  );

  static bool _sameInstant(DateTime a, DateTime b) =>
      a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;
}
