import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notes/note_state.dart';

Note _note({
  String id = 'note-1',
  String title = 'Title',
  String content = 'Body',
  DateTime? deletedAt,
  DateTime? createdAt,
  DateTime? updatedAt,
}) {
  final created = createdAt ?? DateTime.utc(2026, 1, 1, 12);
  return Note(
    id: id,
    title: title,
    content: content,
    createdAt: created,
    updatedAt: updatedAt ?? created,
    deletedAt: deletedAt,
  );
}

void main() {
  group('NoteState', () {
    test('round-trips the existing journal JSON shape', () {
      final note = _note(deletedAt: DateTime.utc(2026, 1, 2));

      final json = NoteState.fromNote(note).toJson();

      expect(json.keys.toSet(), {
        'id',
        'title',
        'content',
        'deletedAt',
        'createdAt',
        'updatedAt',
      });
      expect(json['deletedAt'], '2026-01-02T00:00:00.000Z');
      expect(NoteState.fromJson(json).matches(note), isTrue);
    });

    test('matches timestamps at second precision', () {
      final note = _note(createdAt: DateTime.utc(2026, 1, 1, 12, 0, 0, 250));
      final sameSecond = NoteState.fromNote(
        _note(createdAt: DateTime.utc(2026, 1, 1, 12, 0, 0, 900)),
      );
      final differentSecond = NoteState.fromNote(
        _note(createdAt: DateTime.utc(2026, 1, 1, 12, 0, 1)),
      );

      expect(sameSecond.matches(note), isTrue);
      expect(differentSecond.matches(note), isFalse);
    });

    test('matches the same instant across UTC and local time', () {
      final instant = DateTime.utc(2026, 1, 1, 12);
      final note = _note(createdAt: instant, updatedAt: instant);
      final json = NoteState.fromNote(note).toJson();

      final state = NoteState.fromJson({
        ...json,
        'createdAt': instant.toLocal().toIso8601String(),
      });

      expect(state.matches(note), isTrue);
    });

    test('detects changes to every persisted field', () {
      final state = NoteState.fromNote(_note());

      expect(state.matches(_note(id: 'note-2')), isFalse);
      expect(state.matches(_note(title: 'Other')), isFalse);
      expect(state.matches(_note(content: 'Other')), isFalse);
      expect(
        state.matches(_note(deletedAt: DateTime.utc(2026, 1, 2))),
        isFalse,
      );
      expect(
        state.matches(_note(createdAt: DateTime.utc(2026, 1, 2))),
        isFalse,
      );
      expect(
        state.matches(_note(updatedAt: DateTime.utc(2026, 1, 2))),
        isFalse,
      );
    });

    test('formatting and a pin are written only for notes that have them', () {
      final plain = _note();
      expect(NoteState.fromNote(plain).toJson().keys, [
        'id',
        'title',
        'content',
        'deletedAt',
        'createdAt',
        'updatedAt',
      ]);
      final rich = plain.copyWith(
        richContent: const Value('[]'),
        pinnedAt: Value(DateTime.utc(2026, 1, 3)),
      );
      final state = NoteState.fromJson(NoteState.fromNote(rich).toJson());
      expect(state.matches(rich), isTrue);
      expect(state.matches(plain), isFalse);
      expect(NoteState.fromNote(plain).matches(rich), isFalse);
    });

    test('round-trips a null deletedAt', () {
      final note = _note();
      final json = NoteState.fromNote(note).toJson();

      expect(json['deletedAt'], isNull);
      expect(NoteState.fromJson(json).matches(note), isTrue);
    });

    test('rejects missing or invalid fields', () {
      final valid = NoteState.fromNote(_note()).toJson();

      for (final key in ['id', 'title', 'content', 'createdAt', 'updatedAt']) {
        expect(
          () => NoteState.fromJson({...valid}..remove(key)),
          throwsFormatException,
          reason: key,
        );
      }
      expect(
        () => NoteState.fromJson({...valid, 'id': ''}),
        throwsFormatException,
      );
      expect(
        () => NoteState.fromJson({...valid, 'title': 7}),
        throwsFormatException,
      );
      expect(
        () => NoteState.fromJson({...valid, 'createdAt': 'not-a-date'}),
        throwsFormatException,
      );
      expect(
        () => NoteState.fromJson({...valid, 'deletedAt': 7}),
        throwsFormatException,
      );
      expect(
        () => NoteState.fromJson({...valid, 'deletedAt': 'not-a-date'}),
        throwsFormatException,
      );
    });
  });
}
