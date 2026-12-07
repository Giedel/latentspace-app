import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/status_chip.dart';

/// Shows a blocking permission prompt and returns the user's explicit choice.
///
/// Returns `null` only if the dialog is dismissed without a choice; callers
/// should treat that as no approval. The runner never auto-approves.
Future<ToolPermissionGrant?> showToolPermissionDialog(
  BuildContext context,
  ToolPermissionRequest request,
) {
  return showDialog<ToolPermissionGrant>(
    context: context,
    barrierDismissible: false,
    builder: (context) => ToolPermissionDialog(request: request),
  );
}

class ToolPermissionDialog extends StatelessWidget {
  const ToolPermissionDialog({super.key, required this.request});

  final ToolPermissionRequest request;

  bool get _canApproveForTask =>
      request.risk != ToolRisk.sensitive && request.risk != ToolRisk.external;

  String get _argumentsPreview {
    try {
      final encoded = jsonEncode(request.arguments);
      return encoded.length > 300 ? '${encoded.substring(0, 300)}…' : encoded;
    } catch (_) {
      return '<unavailable>';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Tool permission required'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(request.toolName, style: theme.textTheme.titleSmall),
                const SizedBox(width: 8),
                StatusChip(
                  label: toolRiskLabel(request.risk),
                  color: toolRiskColor(request.risk),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(request.reason, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 8),
            Text('Arguments', style: theme.textTheme.labelMedium),
            Text(
              _argumentsPreview,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!_canApproveForTask) ...[
              const SizedBox(height: 12),
              Text(
                'This ${request.risk} tool always requires a per-call decision.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(ToolPermissionGrant.deny),
          child: const Text('Deny'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop(ToolPermissionGrant.allowOnce),
          child: const Text('Allow once'),
        ),
        if (_canApproveForTask)
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(ToolPermissionGrant.allowForTask),
            child: const Text('Allow for task'),
          ),
      ],
    );
  }
}
