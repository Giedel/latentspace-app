import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';

void main() {
  const cleanup = CancellationCleanupResult(
    taskId: 'task-1',
    status: CancellationCleanupStatus.cleaned,
    removedMessages: 2,
  );
  const understanding = UnderstandingProposal(
    understanding: 'Do the thing',
    proposedActions: ['Do it'],
  );

  group('AgentRunResult cancellation cleanup', () {
    test('is null when no cleanup result was attached', () {
      const result = AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
      );

      expect(result.cancellationCleanup, isNull);
    });

    test('withCancellationCleanup attaches the exact cleanup result', () {
      const result = AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
      );

      expect(
        result.withCancellationCleanup(cleanup).cancellationCleanup,
        same(cleanup),
      );
    });

    test('withCancellationCleanup preserves every existing field', () {
      const result = AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
        finalAnswer: 'answer',
        errorDetails: 'details',
        stepsUsed: 3,
        understanding: understanding,
      );

      final attached = result.withCancellationCleanup(cleanup);

      expect(attached.taskId, 'task-1');
      expect(attached.status, AgentTaskStatus.cancelled);
      expect(attached.finalAnswer, 'answer');
      expect(attached.errorDetails, 'details');
      expect(attached.stepsUsed, 3);
      expect(attached.understanding, same(understanding));
    });
  });
}
