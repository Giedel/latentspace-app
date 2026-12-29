import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/shared/friendly_time.dart';

void main() {
  test('says yesterday around midnight and across a month', () {
    expect(
      friendlyTimestamp(DateTime(2026, 11, 30, 9, 5), now: DateTime(2026, 12)),
      'Yesterday · 09:05',
    );
  });

  test('drops the time for another year', () {
    expect(
      friendlyTimestamp(DateTime(2025, 12, 3, 9), now: DateTime(2026, 1, 9)),
      '3 Dec 2025',
    );
  });

  test('writes a full date and time for details', () {
    expect(fullTimestamp(DateTime(2026, 1, 1, 9, 5, 7)), '1 Jan 2026 · 09:05');
  });
}
