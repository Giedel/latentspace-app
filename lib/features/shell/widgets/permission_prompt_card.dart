import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/status_chip.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Asks the user to resolve one pending tool permission request.
///
/// [permissionMode] is the persisted [PermissionPromptMode]. In
/// [PermissionPromptMode.askEveryTime] each call needs its own decision, so
/// task-level approval is not offered. `sensitive` and `external` tools never
/// offer task-level approval in any mode.
class PermissionPromptCard extends StatelessWidget {
  const PermissionPromptCard({
    super.key,
    required this.request,
    required this.onResolve,
    this.permissionMode,
  });

  final ToolPermissionRequest request;
  final ValueChanged<ToolPermissionGrant> onResolve;
  final String? permissionMode;

  bool get _canApproveForTask =>
      permissionMode != null &&
      permissionMode != PermissionPromptMode.askEveryTime &&
      request.risk != ToolRisk.sensitive &&
      request.risk != ToolRisk.external;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: colors.tertiaryContainer.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.tertiary.withValues(alpha: 0.22)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Symbols.gpp_maybe_rounded,
                  size: AppSizes.iconMd,
                  color: colors.onTertiaryContainer,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Permission required',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                ),
                StatusChip(
                  label: toolRiskLabel(request.risk),
                  color: toolRiskColor(request.risk),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${request.toolName} · ${request.reason}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onTertiaryContainer.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                TextButton(
                  onPressed: () => onResolve(ToolPermissionGrant.deny),
                  child: const Text('Deny'),
                ),
                OutlinedButton(
                  onPressed: () => onResolve(ToolPermissionGrant.allowOnce),
                  child: const Text('Allow once'),
                ),
                if (_canApproveForTask)
                  FilledButton(
                    onPressed: () =>
                        onResolve(ToolPermissionGrant.allowForTask),
                    child: const Text('Allow for task'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
