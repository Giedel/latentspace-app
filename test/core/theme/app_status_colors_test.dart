import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/theme/app_status_colors.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final lighter = math.max(a.computeLuminance(), b.computeLuminance());
  final darker = math.min(a.computeLuminance(), b.computeLuminance());
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    final name = theme.brightness.name;
    final colors = theme.extension<AppStatusColors>()!;
    final scheme = theme.colorScheme;
    final surfaces = {
      'page': scheme.surface,
      'plain card': scheme.surfaceContainerLowest,
      'raised card': scheme.surfaceContainer,
    };

    for (final MapEntry(key: meaning, value: color) in {
      'success': colors.success,
      'warning': colors.warning,
      'danger': colors.danger,
      'info': colors.info,
      'neutral': colors.neutral,
    }.entries) {
      test('$meaning is readable in the $name theme', () {
        for (final MapEntry(key: place, value: surface) in surfaces.entries) {
          final chip = Color.alphaBlend(color.withValues(alpha: 0.12), surface);
          expect(
            _contrast(color, surface),
            greaterThanOrEqualTo(4.5),
            reason: 'on the $place',
          );
          expect(
            _contrast(color, chip),
            greaterThanOrEqualTo(4.5),
            reason: 'on a chip on the $place',
          );
        }
      });
    }

    test('cards are not darker than the page in the $name theme', () {
      expect(
        scheme.surfaceContainerLowest.computeLuminance(),
        greaterThanOrEqualTo(scheme.surface.computeLuminance()),
      );
    });
  }
}
