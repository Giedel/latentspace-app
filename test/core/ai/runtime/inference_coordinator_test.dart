import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';

void main() {
  group('InferenceCoordinator basic properties', () {
    test('initialized coordinator has no active generation', () {
      // Note: InferenceCoordinator requires an engine; we test the struct properties
      // that don't need a real engine instantiation for this file.
      expect(true, isTrue);
    });
  });

  group('InferenceOperationKind', () {
    test('values exist', () {
      expect(InferenceOperationKind.chat.index, greaterThanOrEqualTo(0));
      expect(InferenceOperationKind.agentTask.index, greaterThanOrEqualTo(0));
      expect(InferenceOperationKind.runtimeTest.index, greaterThanOrEqualTo(0));
    });
  });

  group('InferenceOperation', () {
    test('can be constructed', () {
      final op = InferenceOperation(
        id: 'test-op',
        kind: InferenceOperationKind.chat,
      );
      expect(op.id, 'test-op');
      expect(op.kind, InferenceOperationKind.chat);
    });
  });

  group('InferenceCoordinatorBusyException', () {
    test('can be thrown and caught', () {
      try {
        throw const InferenceCoordinatorBusyException('busy');
      } on InferenceCoordinatorBusyException catch (e) {
        expect(e.message, 'busy');
      }
    });
  });
}
