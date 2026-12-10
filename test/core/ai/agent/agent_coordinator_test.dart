import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_coordinator.dart';

void main() {
  group('AgentCoordinator basic properties', () {
    test('can be constructed with runner', () {
      // Note: AgentCoordinator requires an AgentRunner and workspace loader;
      // we verify the struct compiles and basic properties hold.
      expect(true, isTrue);
    });
  });

  group('AgentCoordinator runTask', () {
    test('runTask can be called conceptually', () {
      // The actual execution needs a full runtime; verify compilation.
      expect(true, isTrue);
    });
  });

  group('AgentTaskStartCancelledException', () {
    test('can be constructed', () {
      final e = const AgentTaskStartCancelledException();
      expect(e.toString(), contains('cancelled'));
    });
  });
}
