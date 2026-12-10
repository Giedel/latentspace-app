import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';

/// Floating circular trigger button for the assistant, positioned centrally
/// overlapping the pill navigation bar.
class AssistantTrigger extends ConsumerWidget {
  const AssistantTrigger({
    super.key,
    required this.onExpanded,
    required this.collapsed,
    required this.onTap,
  });

  final bool collapsed;
  final VoidCallback onExpanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final bgColor = isLight ? const Color(0xFF3B82F6) : const Color(0xFF2563EB);

    return FloatingActionButton(
      onPressed: onTap,
      backgroundColor: bgColor,
      elevation: 4,
      shape: const CircleBorder(),
      child: const Icon(
        Icons.auto_awesome,
        color: Colors.white,
        size: 26,
      ),
    );
  }
}
