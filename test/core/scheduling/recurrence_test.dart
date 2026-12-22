import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/scheduling_errors.dart';

void main() {
  group('SchedulingValidationException', () {
    test('is an Exception whose toString is exactly its message', () {
      const error = SchedulingValidationException(
        'Unsupported recurrence rule',
      );

      expect(error, isA<Exception>());
      expect(error.message, 'Unsupported recurrence rule');
      expect(error.toString(), 'Unsupported recurrence rule');
    });
  });
}
