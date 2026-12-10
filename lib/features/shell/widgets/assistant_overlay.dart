import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../models/shell_destination.dart';
import '../widgets/assistant_composer.dart';

/// Collapsible assistant overlay that appears above the current page.
///
/// The overlay is draggable: dragging upward expands it, dragging downward
/// collapses it. It preserves conversation state when collapsed/expanded.
/// When the circular assistant trigger is tapped, the overlay expands if
/// collapsed, or collapses if expanded.
class AssistantOverlay extends ConsumerWidget {
  const AssistantOverlay({
    super.key,
    required this.expanded,
    required this.onToggle,
    required this.onClose,
  });

  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bgColor = isLight
        ? Color(0xFFFFFFFF)
        : Color(0xFF18181B);
    final surfaceColor = isLight
        ? Color(0xFFF8F9FA)
        : Color(0xFF1E1E1E);

    return Material(
      type: MaterialType.card,
      color: surfaceColor,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _AssistantHandle(),
          const Divider(height: 1),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ConversationHeader(
                    onClose: onClose,
                    expanded: expanded,
                    onToggle: onToggle,
                  ),
                  Expanded(child: _MessageList()),
                  AssistantComposer(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AssistantHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outline;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
      ),
    );
  }
}

class _ConversationHeader extends StatelessWidget {
  const _ConversationHeader({
    required this.onClose,
    required this.expanded,
    required this.onToggle,
  });

  final VoidCallback onClose;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final bgColor = isLight ? Colors.white : Color(0xFF18181B);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      color: bgColor,
      child: Row(
        children: [
          Text(
            'Assistant',
            style: theme.textTheme.titleSmall,
          ),
          const Spacer(),
          Tooltip(
            message: expanded ? 'Collapse' : 'Expand',
            child: IconButton(
              icon: Icon(
                expanded ? Icons.remove : Icons.add,
                size: 18,
              ),
              onPressed: onToggle,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _MessageList extends ConsumerWidget {
  const _MessageList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Start a conversation with the assistant',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}