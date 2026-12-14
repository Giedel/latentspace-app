import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/features/settings/models/permission_preset.dart';

void main() {
  group('PermissionPreset', () {
    test('offers exactly the three approved presets in order', () {
      expect(PermissionPreset.values, hasLength(3));
      expect(PermissionPreset.values.map((preset) => preset.label), [
        'Ask every time',
        'Ask before sensitive operations',
        'Auto',
      ]);
    });

    test('every preset has a short trigger label and short subtext', () {
      final shortLabels = <String>[];
      for (final preset in PermissionPreset.values) {
        expect(preset.shortLabel, isNotEmpty);
        expect(preset.shortLabel, isNot(contains('\n')));
        expect(preset.description, isNotEmpty);
        expect(preset.description, isNot(contains('\n')));
        shortLabels.add(preset.shortLabel);
      }
      expect(shortLabels.toSet(), hasLength(PermissionPreset.values.length));
    });

    test('every preset persists an implemented runtime mode', () {
      for (final preset in PermissionPreset.values) {
        expect(
          PermissionPromptMode.all,
          contains(preset.mode),
          reason: '${preset.label} must map to a real runtime mode',
        );
      }
    });

    test('presets map to the existing runtime permission modes', () {
      expect(
        PermissionPreset.askEveryTime.mode,
        PermissionPromptMode.askEveryTime,
      );
      expect(
        PermissionPreset.askBeforeSensitive.mode,
        PermissionPromptMode.askDestructive,
      );
      expect(PermissionPreset.auto.mode, PermissionPromptMode.neverAsk);
    });

    test('a persisted mode resolves back to its preset', () {
      expect(
        PermissionPreset.fromMode(PermissionPromptMode.askEveryTime),
        PermissionPreset.askEveryTime,
      );
      expect(
        PermissionPreset.fromMode(PermissionPromptMode.askDestructive),
        PermissionPreset.askBeforeSensitive,
      );
      expect(
        PermissionPreset.fromMode(PermissionPromptMode.neverAsk),
        PermissionPreset.auto,
      );
    });

    test('unknown persisted values fall back to the runtime default', () {
      expect(
        PermissionPreset.fromMode('something_else'),
        PermissionPreset.askBeforeSensitive,
      );
      expect(
        PermissionPreset.askBeforeSensitive.mode,
        PermissionPromptMode.defaultMode,
      );
    });
  });
}
