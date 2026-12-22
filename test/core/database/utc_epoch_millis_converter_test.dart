import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/converters/utc_epoch_millis_converter.dart';

void main() {
  const converter = UtcEpochMillisConverter();

  group('UtcEpochMillisConverter', () {
    test('stores a local DateTime as UTC epoch milliseconds', () {
      final local = DateTime(2026, 3, 1, 10, 30);

      expect(converter.toSql(local), local.toUtc().millisecondsSinceEpoch);
    });

    test('stores a UTC DateTime unchanged', () {
      final utc = DateTime.utc(2026, 3, 1, 10, 30);

      expect(converter.toSql(utc), utc.millisecondsSinceEpoch);
    });

    test('reads back the same instant in UTC', () {
      final millis = DateTime.utc(2026, 3, 1, 10, 30).millisecondsSinceEpoch;

      final value = converter.fromSql(millis);

      expect(value.isUtc, isTrue);
      expect(value.millisecondsSinceEpoch, millis);
    });

    test('round-trips through SQL', () {
      final instant = DateTime.utc(2026, 7, 4, 23, 59, 59, 123);

      expect(converter.fromSql(converter.toSql(instant)), instant);
    });
  });
}
