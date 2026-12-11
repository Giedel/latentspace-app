import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_response.dart';

/// Displays the model's structured understanding and lets the user explicitly
/// choose which proposed tools may run without per-call prompts.
///
/// Approval always requires a user tap; nothing is auto-approved here.
class UnderstandingReviewCard extends StatefulWidget {
  const UnderstandingReviewCard({
    super.key,
    required this.proposal,
    required this.selectedTools,
    required this.onToggleTool,
    required this.onApprove,
    required this.onCorrect,
  });

  final UnderstandingProposal proposal;
  final Set<String> selectedTools;
  final void Function(String toolName, bool selected) onToggleTool;
  final VoidCallback onApprove;
  final ValueChanged<String> onCorrect;

  @override
  State<UnderstandingReviewCard> createState() =>
      _UnderstandingReviewCardState();
}

class _UnderstandingReviewCardState extends State<UnderstandingReviewCard> {
  final TextEditingController _correctionController = TextEditingController();
  bool _showCorrection = false;
  String? _correctionError;

  @override
  void dispose() {
    _correctionController.dispose();
    super.dispose();
  }

  void _submitCorrection() {
    final text = _correctionController.text.trim();
    if (text.isEmpty) {
      setState(() => _correctionError = 'Describe what should change.');
      return;
    }
    setState(() {
      _correctionError = null;
      _showCorrection = false;
    });
    _correctionController.clear();
    widget.onCorrect(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final proposal = widget.proposal;
    final tools = proposal.allowedTools.toSet().toList()..sort();

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Review the plan', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(proposal.understanding, style: theme.textTheme.bodyMedium),
            if (proposal.proposedActions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Proposed actions', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              for (final action in proposal.proposedActions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text('• $action', style: theme.textTheme.bodyMedium),
                ),
            ],
            if (tools.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Tool access', style: theme.textTheme.labelLarge),
              Text(
                'Selected tools are added to the approved task scope for '
                'autonomous mode. Sensitive and external tools always ask again.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              for (final tool in tools)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(tool),
                  value: widget.selectedTools.contains(tool),
                  onChanged: (value) =>
                      widget.onToggleTool(tool, value ?? false),
                ),
            ],
            const SizedBox(height: 8),
            if (_showCorrection) ...[
              TextField(
                controller: _correctionController,
                minLines: 1,
                maxLines: 3,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'What should change?',
                  errorText: _correctionError,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => setState(() => _showCorrection = false),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _submitCorrection,
                    child: const Text('Submit correction'),
                  ),
                ],
              ),
            ] else
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => setState(() => _showCorrection = true),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Correct'),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: widget.onApprove,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Approve & run'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
