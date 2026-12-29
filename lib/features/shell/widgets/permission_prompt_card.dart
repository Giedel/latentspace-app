import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/permission_prompt_text.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Asks the user to resolve one pending tool permission request.
///
/// Only internet access can be allowed for the whole request. Deleting and
/// changing files are asked each time, because each call affects another item.
class PermissionPromptCard extends StatelessWidget {
  const PermissionPromptCard({
    super.key,
    required this.request,
    required this.onResolve,
  });

  final ToolPermissionRequest request;
  final ValueChanged<ToolPermissionGrant> onResolve;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prompt = describePermissionRequest(request);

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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Symbols.gpp_maybe_rounded,
                  size: AppSizes.iconMd,
                  color: colors.onTertiaryContainer,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    prompt.question,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (prompt.detail case final detail?) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                detail,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onTertiaryContainer.withValues(alpha: 0.85),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                TextButton(
                  onPressed: () => onResolve(ToolPermissionGrant.deny),
                  child: const Text("Don't allow"),
                ),
                OutlinedButton(
                  onPressed: () => onResolve(ToolPermissionGrant.allowOnce),
                  child: const Text('Allow once'),
                ),
                if (request.risk == ToolRisk.external)
                  FilledButton(
                    onPressed: () =>
                        onResolve(ToolPermissionGrant.allowForTask),
                    child: const Text('Allow for this request'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
