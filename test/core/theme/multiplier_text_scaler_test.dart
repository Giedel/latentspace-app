import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/preferences/app_preferences.dart';
import 'package:latentspace/core/theme/multiplier_text_scaler.dart';
import 'package:material_ui/material_ui.dart';

/// A deliberately non-linear scaler that mimics platform accessibility curves:
/// small fonts are doubled, larger fonts are only shifted by a constant.
class _NonLinearTextScaler extends TextScaler {
  const _NonLinearTextScaler();

  @override
  double scale(double fontSize) {
    if (fontSize <= 16) return fontSize * 2.0;
    return fontSize + 16.0;
  }

  @override
  double get textScaleFactor => scale(1.0);

  @override
  bool operator ==(Object other) => other is _NonLinearTextScaler;

  @override
  int get hashCode => (_NonLinearTextScaler).hashCode;
}

void main() {
  group('applyUserTextScale', () {
    test(
      'returns the platform scaler unchanged for the default multiplier',
      () {
        const platform = _NonLinearTextScaler();
        final result = applyUserTextScale(platform, 1.0);

        expect(identical(result, platform), isTrue);
        expect(result.scale(10), 20);
        expect(result.scale(20), 36);
      },
    );

    test('keeps linear platform scaling when no user multiplier is set', () {
      final platform = TextScaler.linear(1.5);
      final result = applyUserTextScale(platform, 1.0);

      expect(result.scale(10), 15);
      expect(result.scale(24), 36);
    });

    test('applies the user multiplier on top of linear platform scaling', () {
      final platform = TextScaler.linear(2.0);
      final scaledUp = applyUserTextScale(platform, 1.25);
      final scaledDown = applyUserTextScale(platform, 0.8);

      expect(scaledUp.scale(10), 25);
      expect(scaledDown.scale(10), 16);
    });

    test('preserves non-linear scaling at different font sizes', () {
      const platform = _NonLinearTextScaler();
      final result = applyUserTextScale(platform, 1.5);

      expect(result.scale(10), 30);
      expect(result.scale(20), 54);

      // The non-linear curve shape is retained: doubling the base font size
      // does not double the scaled size. A plain linear scaler would.
      expect(result.scale(20) / result.scale(10), closeTo(1.8, 0.0001));
    });

    test('reports an estimated textScaleFactor consistent with the base', () {
      const platform = _NonLinearTextScaler();
      final result = applyUserTextScale(platform, 1.5);

      // ignore: deprecated_member_use
      expect(result.textScaleFactor, 3.0);
    });

    test('two wrappers with the same base and multiplier compare equal', () {
      final a = applyUserTextScale(TextScaler.linear(1.2), 1.1);
      final b = applyUserTextScale(TextScaler.linear(1.2), 1.1);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });

  group('AppPreferences default text scale', () {
    test('is neutral so platform scaling is preserved by default', () {
      expect(AppPreferences.defaults.textScale, 1.0);
    });
  });
}
