import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';

void main() {
  group('PermissionPromptMode values', () {
    test('askDestructive value', () {
      expect(PermissionPromptMode.askDestructive, equals('ask_destructive'));
    });

    test('neverAsk value', () {
      expect(PermissionPromptMode.neverAsk, equals('never_ask'));
    });

    test('defaultMode value', () {
      expect(PermissionPromptMode.defaultMode, equals('ask_destructive'));
    });
  });

  group('PermissionPromptMode all constant', () {
    test('contains both modes', () {
      final all = PermissionPromptMode.all;
      expect(all.length, equals(2));
      expect(all.contains(PermissionPromptMode.askDestructive), isTrue);
      expect(all.contains(PermissionPromptMode.neverAsk), isTrue);
    });
  });
}
