import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';

/// How much of a limit or goal is reached. The empty part has the same hue, so
/// the state shows across the whole bar.
class FinanceMeter extends StatelessWidget {
  const FinanceMeter({super.key, required this.value, required this.color});

  /// Between 0 and 1.
  final double value;
  final Color color;

  static const double _height = 8;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // The amounts beside it say the same in words.
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: LinearProgressIndicator(
        value: value,
        minHeight: _height,
        color: color,
        backgroundColor: color.withValues(alpha: 0.16),
      ),
    ),
  );
}
