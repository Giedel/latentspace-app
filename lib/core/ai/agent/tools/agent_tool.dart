import '../../../matching/word_matcher.dart';
import '../../application_knowledge/application_knowledge_models.dart';
import '../../../filesystem/filesystem_action_journal.dart';
import '../../../filesystem/sandbox_file_system.dart';
import '../../../filesystem/file_snapshot_service.dart';
import 'tool_cancellation.dart';
import 'tool_exceptions.dart';
import 'tool_reversibility.dart';

/// A capability a tool may require from the execution environment.
///
/// Only the capabilities that real tools need are listed. A future domain adds
/// a value here and supplies it through [ToolEnvironment]; the agent runner
/// does not need to know about it.
enum ToolCapability { fileSystem }

/// What one tool needs from the execution environment.
class ToolAvailability {
  const ToolAvailability({this.requiredCapabilities = const {}});

  final Set<ToolCapability> requiredCapabilities;

  bool isSatisfiedBy(ToolEnvironment environment) =>
      environment.capabilities.containsAll(requiredCapabilities);
}

/// Capabilities available for one task.
class ToolEnvironment {
  const ToolEnvironment({this.capabilities = const {}});

  final Set<ToolCapability> capabilities;
}

/// Per-call dependencies handed to a tool by the agent engine.
///
/// Tools never construct their own filesystem or snapshot service, which keeps
/// them independent of Android SAF and easy to test. The filesystem is optional
/// because general-domain tools do not need a workspace.
class ToolContext {
  const ToolContext({
    this.fileSystem,
    this.snapshots,
    this.filesystemActions,
    this.taskId,
    this.workspaceId,
    this.toolCallId,
    this.cancellation,
  });

  final SandboxFileSystem? fileSystem;
  final FileSnapshotService? snapshots;

  /// Journal used to record filesystem mutations before they happen.
  ///
  /// Null only for contexts that cannot mutate the workspace; every mutation
  /// tool requires it and stops before touching the filesystem without it.
  final FilesystemActionJournal? filesystemActions;
  final String? taskId;
  final String? workspaceId;
  final String? toolCallId;

  /// Cancellation signal for the owning task, when one is available.
  ///
  /// Tools may check it before starting irreversible work. It is null in
  /// contexts that are not driven by an agent task.
  final ToolCancellation? cancellation;

  bool get isCancelled => cancellation?.isCancelled ?? false;

  /// Throws [ToolCancelledException] when the owning task was cancelled.
  void throwIfCancelled() => cancellation?.throwIfCancelled();

  /// Rejects a cancelled or disposed cancellation token.
  void throwIfUnavailable() => cancellation?.throwIfUnavailable();

  SandboxFileSystem requireFileSystem() {
    final fileSystem = this.fileSystem;
    if (fileSystem == null) {
      throw const ToolExecutionException(
        'No workspace filesystem is available for this task',
      );
    }
    return fileSystem;
  }

  String requireTaskId() {
    final id = taskId;
    if (id == null || id.isEmpty) {
      throw const ToolExecutionException(
        'A task id is required for this operation',
      );
    }
    return id;
  }

  FileSnapshotService requireSnapshots() {
    final service = snapshots;
    if (service == null) {
      throw const ToolExecutionException(
        'Snapshot service is required for this operation',
      );
    }
    return service;
  }

  FilesystemActionJournal requireFilesystemActions() {
    final actions = filesystemActions;
    if (actions == null) {
      throw const ToolExecutionException(
        'Filesystem action journaling is required for this operation',
      );
    }
    return actions;
  }
}

/// JSON-serializable output of a successful tool call.
class ToolResult {
  const ToolResult(this.data);

  final Map<String, Object?> data;

  Map<String, Object?> toJson() => data;
}

/// What a tool does, as far as the engine needs to know.
enum ToolOperation {
  /// Lists or searches items. Offered with every action, because a change needs
  /// to know the item first.
  find,

  /// Reads one item, a page or a summary.
  read,
  add,
  change,

  /// Marks an item as done. A change, also offered for deleting, because the
  /// model confuses the two.
  complete,
  delete,

  /// Opens a page. Nothing is read or changed.
  navigate;

  /// Whether the tool only looks something up.
  bool get isLookup => this == find || this == read;

  /// Whether the tool changes the user's data.
  bool get isChange => !isLookup && this != navigate;
}

/// What happens when the same call runs a second time.
enum RepeatEffect {
  /// Nothing, because it changes nothing.
  reads,

  /// The same state again.
  sets,

  /// The same thing a second time.
  adds,
}

/// What a tool says about itself. Nothing of this is read from its name.
class ToolBehavior {
  const ToolBehavior(
    this.area,
    this.operation,
    this.repeat, {
    this.isCommon = false,
  });

  final ApplicationAreaId area;
  final ToolOperation operation;
  final RepeatEffect repeat;

  /// A lookup that is offered before an area is opened, so most questions about
  /// the user's data need no extra step.
  final bool isCommon;
}

/// Contract implemented by every agent tool.
abstract interface class AgentTool {
  /// Stable identifier used by the model and registry (`snake_case`).
  String get name;

  String get description;

  /// One of the values in `ToolRisk`.
  String get risk;

  /// Its area, its operation and what a repeat does.
  ///
  /// There is deliberately no default: every tool must decide explicitly.
  ToolBehavior get behavior;

  /// How this tool's completed actions can be undone after cancellation.
  ///
  /// There is deliberately no default: every tool must decide explicitly.
  ToolReversibility get reversibility;

  /// JSON-schema-like description of the accepted arguments.
  ///
  /// The supported subset is validated by `ToolArgumentValidator`.
  Map<String, Object?> get parameterSchema;

  /// Environmental capabilities this tool needs to run.
  ToolAvailability get availability => const ToolAvailability();

  /// Runs the tool.
  ///
  /// Cooperative cancellation contract:
  /// - Check cancellation before each side-effect boundary.
  /// - Check between separate logical operations when stopping there is safe.
  /// - Never report an already-completed side effect as cancelled.
  /// - Return the real outcome of completed work.
  /// - Stop before starting another operation once cancellation is detected.
  ///
  /// A tool must not throw [ToolCancelledException] unless the owning task's
  /// token is actually cancelled.
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  );
}

/// A tool that can name the item it affects, so a prompt can show it.
abstract interface class NamesTarget {
  Future<String?> targetName(Map<String, Object?> arguments);
}

/// A tool that changes a time of an item. Given only a time, such as "16:00", the
/// item keeps its day. Elsewhere a time without a date is refused.
abstract interface class KeepsDay {}

/// Items that fit the words a user used. When not [isCertain], or when there
/// is more than one, the user has to choose.
typedef TargetMatches = ({
  List<({String id, String label})> items,
  bool isCertain,
});

/// A tool whose `id` the application can find from the user's own words.
///
/// The model is then asked for those words instead of an id: on a device it
/// asked the user for ids, or passed the id of another item.
abstract interface class FindsTarget {
  Future<TargetMatches> findTargets(String words);
}

/// A tool whose optional `category_id` the application finds from a name.
///
/// Asked for the id, the model took the first category in the list.
abstract interface class FindsCategory {
  /// Null when there is no such category.
  Future<String?> findCategoryId(String name, {String? kind});
}

/// Names what a service found, for [FindsTarget].
TargetMatches namedTargets<T>(
  WordMatches<T> found,
  ({String id, String label}) Function(T item) name,
) => (
  items: [for (final item in found.items) name(item)],
  isCertain: found.isCertain,
);
