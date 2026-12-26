import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/domain_action_journal_dao.dart';
import '../database/daos/notes_dao.dart';
import '../data/domain_data_change.dart';
import 'note_state.dart';

/// Trusted ownership data for journaling a Notes mutation.
///
/// The task id must come from `ToolContext.requireTaskId()`, never from
/// model-generated tool arguments.
class JournalContext {
  const JournalContext({required this.taskId});

  final String taskId;
}

/// Outcome of one journaled Notes reversal.
///
/// Expected conflicts are outcomes, not exceptions: only an unverifiable write
/// throws.
enum NoteReversalOutcome {
  /// The prior state was written and verified.
  restored,

  /// The note already had the state reversal would produce.
  alreadyReversed,

  /// The note no longer matches the state the task recorded.
  stateChanged,

  /// The note no longer exists.
  targetMissing,
}

/// Owns Notes business rules; persistence stays in [NotesDao].
///
/// The write methods run in one database transaction. When a [JournalContext]
/// is supplied, the domain action journal entry is written in that same
/// transaction, after the mutation has been verified: the note change and its
/// journal entry succeed or roll back together.
class NotesService {
  NotesService(
    this._dao, {
    DomainActionJournalDao? journal,
    DomainDataChangePublisher? onChanged,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _journal = journal, // ignore: prefer_initializing_formals
       _onChanged = onChanged,
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  static const int maxTitleLength = 200;

  final NotesDao _dao;
  final DomainActionJournalDao? _journal;
  final DomainDataChangePublisher? _onChanged;
  final Uuid _uuid;
  final DateTime Function() _clock;

  void _publish(DomainDataOperation operation, String targetId) {
    _onChanged?.call(
      DomainDataChange(
        category: DomainDataCategory.notes,
        operation: operation,
        targetId: targetId,
      ),
    );
  }

  Future<Note> createNote({
    String? title,
    required String content,
    JournalContext? journal,
  }) async {
    final created = await _dao.transaction(() async {
      final resolvedTitle = _resolveTitle(title, content);
      final now = _clock();
      final id = _uuid.v4();
      await _dao.insertNote(
        NotesCompanion.insert(
          id: id,
          title: resolvedTitle,
          content: content,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final created = await _dao.findById(id);
      if (created == null) {
        throw StateError('Failed to read back created note $id');
      }
      _verifyCreated(
        created,
        id: id,
        title: resolvedTitle,
        content: content,
        now: now,
      );
      await _recordJournal(
        journal: journal,
        action: 'create',
        targetId: id,
        priorState: null,
        expectedState: _stateOf(created),
        now: now,
      );
      return created;
    });
    _publish(DomainDataOperation.create, created.id);
    return created;
  }

  Future<Note?> getActiveNote(String id) async {
    final note = await _dao.findById(id);
    if (note == null || note.deletedAt != null) return null;
    return note;
  }

  Future<List<Note>> listActiveNotes({int? limit}) {
    return _dao.getActiveNotes(limit: limit);
  }

  Future<List<Note>> listDeletedNotes({int? limit}) {
    return _dao.getDeletedNotes(limit: limit);
  }

  Future<List<Note>> searchActiveNotes(String query, {int? limit}) {
    final term = query.trim();
    if (term.isEmpty) return Future.value(const []);
    return _dao.searchActiveNotes(term, limit: limit);
  }

  Future<Note> updateNote(
    String id, {
    String? title,
    String? content,
    JournalContext? journal,
  }) async {
    final updated = await _dao.transaction(() async {
      if (title == null && content == null) {
        throw ArgumentError(
          'At least one of title or content must be provided',
        );
      }
      final note = await _requireNote(id);
      if (note.deletedAt != null) {
        throw StateError('Note $id is deleted');
      }
      final normalizedTitle = title == null ? null : _validateTitle(title);
      final now = _clock();
      final rows = await _dao.updateNote(
        id,
        title: normalizedTitle == null
            ? const Value.absent()
            : Value(normalizedTitle),
        content: content == null ? const Value.absent() : Value(content),
        updatedAt: now,
      );
      if (rows == 0) {
        throw StateError('Note $id could not be updated');
      }
      final updated = await _dao.findById(id);
      final expectedTitle = normalizedTitle ?? note.title;
      final expectedContent = content ?? note.content;
      if (updated == null) {
        throw StateError('Failed to read back updated note $id');
      }
      _verifyUpdated(
        updated,
        note,
        title: expectedTitle,
        content: expectedContent,
        now: now,
      );
      await _recordJournal(
        journal: journal,
        action: 'update',
        targetId: id,
        priorState: _stateOf(note),
        expectedState: _stateOf(updated),
        now: now,
      );
      return updated;
    });
    _publish(DomainDataOperation.update, updated.id);
    return updated;
  }

  Future<void> softDeleteNote(String id, {JournalContext? journal}) async {
    await _dao.transaction(() async {
      final note = await _requireNote(id);
      if (note.deletedAt != null) {
        throw StateError('Note $id is already deleted');
      }
      final now = _clock();
      final rows = await _dao.softDeleteNote(id, deletedAt: now);
      if (rows == 0) {
        throw StateError('Note $id could not be deleted');
      }
      final deleted = await _dao.findById(id);
      if (deleted == null) {
        throw StateError('Failed to read back deleted note $id');
      }
      _verifyDeleted(deleted, note, now: now);
      await _recordJournal(
        journal: journal,
        action: 'delete',
        targetId: id,
        priorState: _stateOf(note),
        expectedState: _stateOf(deleted),
        now: now,
      );
    });
    _publish(DomainDataOperation.delete, id);
  }

  Future<void> restoreNote(String id) async {
    final note = await _requireNote(id);
    if (note.deletedAt == null) {
      throw StateError('Note $id is not deleted');
    }
    final now = _clock();
    final rows = await _dao.restoreNote(id, updatedAt: now);
    if (rows == 0) {
      throw StateError('Note $id could not be restored');
    }
    _publish(DomainDataOperation.restore, id);
  }

  Future<void> permanentlyDeleteNote(String id) async {
    final note = await _requireNote(id);
    if (note.deletedAt == null) {
      throw StateError('Note $id must be soft-deleted first');
    }
    final rows = await _dao.permanentlyDeleteNote(id);
    if (rows == 0) {
      throw StateError('Note $id could not be permanently deleted');
    }
    _publish(DomainDataOperation.delete, id);
  }

  /// Reverses a journaled create by permanently deleting the note.
  ///
  /// The note must still match [expected] exactly. The check, deletion, and
  /// post-delete verification run in one transaction.
  Future<NoteReversalOutcome> reverseCreatedNote(
    String id, {
    required NoteState expected,
  }) async {
    final outcome = await _dao.transaction(() async {
      final note = await _dao.findById(id);
      if (note == null) return NoteReversalOutcome.targetMissing;
      if (!expected.matches(note)) return NoteReversalOutcome.stateChanged;
      final rows = await _dao.permanentlyDeleteNote(id);
      if (rows != 1) {
        throw StateError('Note $id could not be permanently deleted');
      }
      if (await _dao.findById(id) != null) {
        throw StateError('Note $id still exists after reversal');
      }
      return NoteReversalOutcome.restored;
    });
    if (outcome == NoteReversalOutcome.restored) {
      _publish(DomainDataOperation.delete, id);
    }
    return outcome;
  }

  /// Restores the state recorded before a journaled update.
  ///
  /// The note must still match [expected] exactly; a note that already matches
  /// [prior] is reported as [NoteReversalOutcome.alreadyReversed]. The check,
  /// restore, and post-restore verification run in one transaction, and the
  /// prior `updatedAt` is restored exactly.
  Future<NoteReversalOutcome> reverseUpdatedNote(
    String id, {
    required NoteState expected,
    required NoteState prior,
  }) async {
    final outcome = await _dao.transaction(() async {
      final note = await _dao.findById(id);
      if (note == null) return NoteReversalOutcome.targetMissing;
      if (prior.matches(note)) return NoteReversalOutcome.alreadyReversed;
      if (!expected.matches(note)) return NoteReversalOutcome.stateChanged;
      final rows = await _dao.updateNote(
        id,
        title: Value(prior.title),
        content: Value(prior.content),
        updatedAt: prior.updatedAt,
      );
      if (rows != 1) {
        throw StateError('Note $id could not be restored');
      }
      final restored = await _dao.findById(id);
      if (restored == null || !prior.matches(restored)) {
        throw StateError('Note $id failed post-restore verification');
      }
      return NoteReversalOutcome.restored;
    });
    if (outcome == NoteReversalOutcome.restored) {
      _publish(DomainDataOperation.update, id);
    }
    return outcome;
  }

  /// Restores the state recorded before a journaled soft delete.
  ///
  /// The note must still match [expected] exactly; a note that already matches
  /// [prior] is reported as [NoteReversalOutcome.alreadyReversed]. The check,
  /// restore, and post-restore verification run in one transaction, and the
  /// prior `updatedAt` is restored exactly.
  Future<NoteReversalOutcome> reverseDeletedNote(
    String id, {
    required NoteState expected,
    required NoteState prior,
  }) async {
    final outcome = await _dao.transaction(() async {
      final note = await _dao.findById(id);
      if (note == null) return NoteReversalOutcome.targetMissing;
      if (prior.matches(note)) return NoteReversalOutcome.alreadyReversed;
      if (!expected.matches(note)) return NoteReversalOutcome.stateChanged;
      final rows = await _dao.restoreNote(id, updatedAt: prior.updatedAt);
      if (rows != 1) {
        throw StateError('Note $id could not be restored');
      }
      final restored = await _dao.findById(id);
      if (restored == null || !prior.matches(restored)) {
        throw StateError('Note $id failed post-restore verification');
      }
      return NoteReversalOutcome.restored;
    });
    if (outcome == NoteReversalOutcome.restored) {
      _publish(DomainDataOperation.restore, id);
    }
    return outcome;
  }

  /// Writes the journal entry inside the caller's transaction.
  ///
  /// It runs only after the mutation was verified. A failure here aborts the
  /// transaction and rolls the mutation back.
  Future<void> _recordJournal({
    required JournalContext? journal,
    required String action,
    required String targetId,
    required Map<String, Object?>? priorState,
    required Map<String, Object?> expectedState,
    required DateTime now,
  }) async {
    if (journal == null) return;
    final journalDao = _journal;
    if (journalDao == null) {
      throw StateError('A journal context requires a journal DAO');
    }
    await journalDao.insertEntry(
      DomainActionJournalCompanion.insert(
        id: _uuid.v4(),
        taskId: journal.taskId,
        domain: 'notes',
        action: action,
        targetId: targetId,
        priorStateJson: Value(
          priorState == null ? null : jsonEncode(priorState),
        ),
        expectedStateJson: jsonEncode(expectedState),
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Complete persisted state used to detect newer changes during reversal.
  Map<String, Object?> _stateOf(Note note) => NoteState.fromNote(note).toJson();

  /// Drift stores DateTimes as Unix seconds, so sub-second differences are
  /// not persisted. Compare instants at that resolution, never by object
  /// equality.
  bool _sameStoredInstant(DateTime a, DateTime b) =>
      a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;

  void _verifyCreated(
    Note note, {
    required String id,
    required String title,
    required String content,
    required DateTime now,
  }) {
    if (note.id != id ||
        note.title != title ||
        note.content != content ||
        note.deletedAt != null ||
        !_sameStoredInstant(note.createdAt, now) ||
        !_sameStoredInstant(note.updatedAt, now)) {
      throw StateError('Note $id failed post-create verification');
    }
  }

  void _verifyUpdated(
    Note note,
    Note prior, {
    required String title,
    required String content,
    required DateTime now,
  }) {
    if (note.id != prior.id ||
        note.title != title ||
        note.content != content ||
        note.deletedAt != null ||
        !note.createdAt.isAtSameMomentAs(prior.createdAt) ||
        !_sameStoredInstant(note.updatedAt, now)) {
      throw StateError('Note ${prior.id} failed post-update verification');
    }
  }

  void _verifyDeleted(Note note, Note prior, {required DateTime now}) {
    if (note.id != prior.id ||
        note.title != prior.title ||
        note.content != prior.content ||
        note.deletedAt == null ||
        !_sameStoredInstant(note.deletedAt!, now) ||
        !_sameStoredInstant(note.updatedAt, now) ||
        !note.createdAt.isAtSameMomentAs(prior.createdAt)) {
      throw StateError('Note ${prior.id} failed post-delete verification');
    }
  }

  Future<Note> _requireNote(String id) async {
    final note = await _dao.findById(id);
    if (note == null) {
      throw StateError('Note $id does not exist');
    }
    return note;
  }

  String _resolveTitle(String? title, String content) {
    return _validateTitle(title ?? _firstContentLine(content));
  }

  String _validateTitle(String candidate) {
    final trimmed = candidate.trim();
    if (trimmed.isEmpty || trimmed.length > maxTitleLength) {
      throw ArgumentError.value(
        candidate,
        'title',
        'Title must contain 1-$maxTitleLength characters',
      );
    }
    return trimmed;
  }

  String _firstContentLine(String content) {
    return content.split(RegExp(r'\r\n|\r|\n')).first;
  }
}
