import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_runner_models.dart';
import '../controllers/agent_task_session.dart';
import '../models/agent_task_session_state.dart';
import '../widgets/task_progress_section.dart';
import '../widgets/tool_permission_dialog.dart';
import '../widgets/understanding_review_card.dart';

/// Main Phase C3 screen: submit a request, review understanding, grant tool
/// permissions, watch real progress, and cancel.
class AgentTaskPage extends ConsumerStatefulWidget {
  const AgentTaskPage({super.key});

  @override
  ConsumerState<AgentTaskPage> createState() => _AgentTaskPageState();
}

class _AgentTaskPageState extends ConsumerState<AgentTaskPage> {
  final TextEditingController _requestController = TextEditingController();
  bool _permissionDialogVisible = false;

  @override
  void dispose() {
    _requestController.dispose();
    super.dispose();
  }

  void _maybeShowPermissionDialog(
    AgentTaskSessionState state,
    AgentTaskSession controller,
  ) {
    final request = state.permissionRequest;
    if (request == null || _permissionDialogVisible) return;
    _permissionDialogVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _permissionDialogVisible = false;
        return;
      }
      final grant = await showToolPermissionDialog(context, request);
      _permissionDialogVisible = false;
      // Resolve even if the page was popped; the controller outlives it.
      controller.resolvePermission(grant ?? ToolPermissionGrant.deny);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(agentTaskSessionProvider);
    final controller = ref.read(agentTaskSessionProvider.notifier);
    _maybeShowPermissionDialog(state, controller);

    final isActive = state.phase.isActive;
    final showProgress = state.taskId != null || isActive;

    return Scaffold(
      appBar: AppBar(title: const Text('Agent Task')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (state.errorMessage != null) ...[
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        state.errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'What should the agent do?',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _requestController,
                    minLines: 2,
                    maxLines: 5,
                    enabled: !isActive,
                    decoration: const InputDecoration(
                      hintText: 'Describe the task…',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: isActive
                          ? null
                          : () => controller.submit(_requestController.text),
                      icon: const Icon(Icons.send),
                      label: const Text('Submit'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (state.phase == AgentSessionPhase.idle) ...[
            const SizedBox(height: 12),
            Text(
              'Tasks run in an app-private development workspace. Load a model '
              'from the AI Runtime Test screen before submitting.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (state.phase == AgentSessionPhase.awaitingUnderstanding &&
              state.proposal != null) ...[
            const SizedBox(height: 8),
            UnderstandingReviewCard(
              proposal: state.proposal!,
              selectedTools: state.selectedTools,
              onToggleTool: controller.toggleToolSelection,
              onApprove: controller.approveUnderstanding,
              onCorrect: controller.correctUnderstanding,
            ),
          ],
          if (showProgress) ...[
            const SizedBox(height: 8),
            TaskProgressSection(state: state, onCancel: controller.cancel),
          ],
          if (state.finalAnswer != null) ...[
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Result', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    SelectableText(state.finalAnswer!),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
