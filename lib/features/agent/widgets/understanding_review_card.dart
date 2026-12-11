import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_response.dart';
import '../../../core/theme/app_tokens.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Displays the model's structured understanding and lets the user either
/// approve it or send a correction before anything runs.
///
/// Approval grants every tool the model proposed; actual execution is still
/// governed by [ToolPermissionPolicy] and the selected permission mode.
class UnderstandingReviewCard extends StatefulWidget {
  const UnderstandingReviewCard({
    super.key,
    required this.proposal,
    required this.onApprove,
    required this.onCorrect,
  });

  final UnderstandingProposal proposal;
  final VoidCallback onApprove;
  final ValueChanged<String> onCorrect;

  @override
  State<UnderstandingReviewCard> createState() =>
      _UnderstandingReviewCardState();
}

class _UnderstandingReviewCardState extends State<UnderstandingReviewCard> {
  final TextEditingController _instructionsController = TextEditingController();

  @override
  void dispose() {
    _instructionsController.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _instructionsController.text.trim();
    _instructionsController.clear();
    if (text.isEmpty) {
      widget.onApprove();
    } else {
      widget.onCorrect(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final proposal = widget.proposal;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.xs + 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    Symbols.auto_awesome_rounded,
                    size: AppSizes.iconSm,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('Review the plan', style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(proposal.understanding, style: theme.textTheme.bodyMedium),
            if (proposal.proposedActions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              for (final action in proposal.proposedActions)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Icon(
                          Symbols.circle,
                          size: 5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          action,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _instructionsController,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                hintText: 'Add instructions or corrections (optional)',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Approve'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
