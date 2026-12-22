import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/library/utils/note_display.dart';

void main() {
  group('notePreview', () {
    test('collapses whitespace and newlines into one line', () {
      expect(
        notePreview('  First line\n\nSecond\tline  '),
        'First line Second line',
      );
    });

    test('keeps short content unchanged', () {
      expect(notePreview('Milk and eggs'), 'Milk and eggs');
    });

    test('truncates long content with an ellipsis', () {
      final preview = notePreview('a' * 200);

      expect(preview.length, 141);
      expect(preview.endsWith('…'), isTrue);
    });

    test('does not leave trailing spaces before the ellipsis', () {
      final preview = notePreview('${'a' * 139}    b');

      expect(preview, '${'a' * 139}…');
    });
  });

  group('formatNoteUpdatedAt', () {
    final now = DateTime(2026, 12, 22, 15, 30);

    test('shows "Just now" for the current minute', () {
      expect(
        formatNoteUpdatedAt(
          now.subtract(const Duration(seconds: 20)),
          now: now,
        ),
        'Just now',
      );
    });

    test('shows "Just now" for timestamps in the future', () {
      expect(
        formatNoteUpdatedAt(now.add(const Duration(minutes: 5)), now: now),
        'Just now',
      );
    });

    test('shows minutes within the current hour', () {
      expect(
        formatNoteUpdatedAt(DateTime(2026, 12, 22, 15, 0), now: now),
        '30 min ago',
      );
    });

    test('shows the time for an earlier hour today', () {
      expect(
        formatNoteUpdatedAt(DateTime(2026, 12, 22, 9, 5), now: now),
        'Today · 09:05',
      );
    });

    test('shows yesterday with its time', () {
      expect(
        formatNoteUpdatedAt(DateTime(2026, 12, 21, 23, 59), now: now),
        'Yesterday · 23:59',
      );
    });

    test('shows day and month within the same year', () {
      expect(
        formatNoteUpdatedAt(DateTime(2026, 3, 4, 8, 7), now: now),
        '4 Mar · 08:07',
      );
    });

    test('includes the year for older notes', () {
      expect(
        formatNoteUpdatedAt(DateTime(2025, 3, 4, 8, 7), now: now),
        '4 Mar 2025',
      );
    });
  });
}
