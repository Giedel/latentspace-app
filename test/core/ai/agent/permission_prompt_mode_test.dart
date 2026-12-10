import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';

void main() {
  group('PermissionPromptMode values', () {
    test('askEveryTime value', () {
      expect(PermissionPromptMode.askEveryTime, equals('ask_every_time'));
    });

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
    test('contains all three modes', () {
      final all = PermissionPromptMode.all;
      expect(all.length, equals(3));
      expect(all.contains(PermissionPromptMode.askEveryTime), isTrue);
      expect(all.contains(PermissionPromptMode.askDestructive), isTrue);
      expect(all.contains(PermissionPromptMode.neverAsk), isTrue);
    });
  });
}
