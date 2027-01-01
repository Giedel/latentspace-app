import '../database/app_database.dart';

export '../database/app_database.dart'
    show MemoryEvent, MemoryItem, MemoryLink, MemoryTag;

/// How a memory was classified when it was stored.
///
/// The wire values match the `kind` check constraint of `memory_items`.
enum MemoryKind {
  fact('fact'),
  preference('preference'),
  routine('routine'),
  profile('profile'),
  noteKnowledge('note_knowledge'),
  researchKnowledge('research_knowledge'),
  financeRule('finance_rule'),
  custom('custom');

  const MemoryKind(this.wire);

  /// The value stored in the database.
  final String wire;

  /// Parses a stored or incoming wire value, or returns null.
  static MemoryKind? fromWire(String value) {
    for (final kind in MemoryKind.values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// Who may see a memory.
///
/// Ordered from least to most restricted; [rank] lets the policy keep the
/// stricter of the computed and requested level.
enum MemorySensitivity {
  normal('normal', 0),
  sensitive('sensitive', 1),
  restricted('restricted', 2);

  const MemorySensitivity(this.wire, this.rank);

  final String wire;
  final int rank;

  /// The stricter of two levels.
  static MemorySensitivity strictest(
    MemorySensitivity a,
    MemorySensitivity b,
  ) => a.rank >= b.rank ? a : b;

  static MemorySensitivity? fromWire(String value) {
    for (final level in MemorySensitivity.values) {
      if (level.wire == value) return level;
    }
    return null;
  }
}

/// Whether a memory is usable, paused or detached from its source.
enum MemoryState {
  active('active'),
  suspended('suspended'),
  orphaned('orphaned');

  const MemoryState(this.wire);

  final String wire;

  static MemoryState? fromWire(String value) {
    for (final state in MemoryState.values) {
      if (state.wire == value) return state;
    }
    return null;
  }
}

/// Which capability a memory came from.
enum MemorySourceType {
  user('user'),
  notes('notes'),
  scheduling('scheduling'),
  finance('finance'),
  research('research'),
  conversation('conversation');

  const MemorySourceType(this.wire);

  final String wire;

  static MemorySourceType? fromWire(String value) {
    for (final type in MemorySourceType.values) {
      if (type.wire == value) return type;
    }
    return null;
  }
}

/// Whether the user stated a memory or the assistant inferred it.
enum MemoryOrigin {
  user('user'),
  agent('agent');

  const MemoryOrigin(this.wire);

  final String wire;

  static MemoryOrigin? fromWire(String value) {
    for (final origin in MemoryOrigin.values) {
      if (origin.wire == value) return origin;
    }
    return null;
  }
}

/// An audit action recorded in `memory_events`.
enum MemoryEventAction {
  created('created'),
  updated('updated'),
  corrected('corrected'),
  superseded('superseded'),
  deleted('deleted'),
  restored('restored'),
  suspended('suspended'),
  orphaned('orphaned'),
  purged('purged');

  const MemoryEventAction(this.wire);

  final String wire;
}

/// Who caused an audit event.
enum MemoryEventActor {
  user('user'),
  agent('agent'),
  system('system');

  const MemoryEventActor(this.wire);

  final String wire;
}

/// The typed relationship of a memory link.
enum MemoryLinkRelationship {
  derivedFrom('derived_from'),
  mentions('mentions'),
  supersedes('supersedes');

  const MemoryLinkRelationship(this.wire);

  final String wire;
}

/// Why a memory operation could not be completed.
///
/// Codes are stable for callers and never carry memory content.
enum MemoryErrorCode {
  /// The value is empty or only whitespace.
  emptyValue,

  /// The normalized value is longer than the 2,000 character limit.
  valueTooLong,

  /// The value looks like a credential or secret.
  credentialLikeContent,

  /// The value looks like binary data.
  binaryContent,

  /// The value contains HTML markup.
  htmlContent,

  /// The value contains control characters.
  controlCharacters,

  /// The kind is not one of the supported kinds.
  invalidKind,

  /// The source is missing or incomplete.
  invalidSource,

  /// The origin is not `user` or `agent`.
  invalidOrigin,

  /// The confidence is outside 0.0 to 1.0.
  invalidConfidence,

  /// A tag is empty, too long or too many tags were given.
  invalidTag,

  /// A link target is empty, too long or too many links were given.
  invalidLink,

  /// A memory key is empty or too long after normalization.
  invalidKey,

  /// A workspace id is malformed, too long or contains unsafe content.
  invalidWorkspace,

  /// A read limit or offset is outside its allowed bounds.
  invalidLimit,

  /// An expiry is in the past or otherwise unsupported.
  invalidExpiry,

  /// No memory exists with that id.
  memoryNotFound,

  /// The memory is soft-deleted and the operation needs a live one.
  memoryDeleted,

  /// An active memory with the same key already holds a different value.
  memoryConflict,

  /// The memory is not in a state the operation can move it from.
  invalidStateTransition,

  /// The database write failed for an unexpected reason.
  storageFailure,
}

/// Where a memory came from. Every contribution must carry one.
class MemorySource {
  const MemorySource({required this.type, this.id, required this.label});

  final MemorySourceType type;

  /// The id of the source record, when the source has one.
  final String? id;

  /// A short human-readable name of the source.
  final String label;
}

/// A requested typed link from a new memory to another domain record.
class MemoryLinkInput {
  const MemoryLinkInput({
    required this.targetType,
    required this.targetId,
    required this.relationship,
  });

  final String targetType;
  final String targetId;
  final MemoryLinkRelationship relationship;
}

/// One request to store a memory.
///
/// [MemoryContribution] is the input of the only creation path,
/// `MemoryService.contribute`.
class MemoryContribution {
  const MemoryContribution({
    this.id,
    required this.value,
    required this.kind,
    required this.source,
    this.origin = MemoryOrigin.user,
    this.sensitivity,
    this.confidence = 1.0,
    this.memoryKey,
    this.tags = const [],
    this.links = const [],
    this.workspaceId,
    this.expiresAt,
  });

  /// The id a new memory gets, so a caller that got an error can look up
  /// whether it was saved. Random when null.
  final String? id;

  final String value;
  final MemoryKind kind;
  final MemorySource source;
  final MemoryOrigin origin;

  /// The sensitivity the caller asks for. The policy keeps the stricter of
  /// this and the computed level, so a request can raise but never lower it.
  final MemorySensitivity? sensitivity;

  final double confidence;

  /// Stable topic key used for de-duplication.
  final String? memoryKey;

  final List<String> tags;
  final List<MemoryLinkInput> links;
  final String? workspaceId;

  /// When the memory stops being useful. Derived memories default to the
  /// configured retention window when this is null.
  final DateTime? expiresAt;
}

/// A bounded read request over stored memories.
///
/// Read contract: query results are not filtered by authorization. Callers
/// (retrieval, agent tools, UI in later work streams) must apply sensitivity
/// and permission gating before exposing or acting on them.
class MemoryQuery {
  const MemoryQuery({
    this.kind,
    this.state,
    this.sensitivity,
    this.sourceType,
    this.sourceId,
    this.workspaceId,
    this.globalOnly = false,
    this.includeDeleted = false,
    this.limit = defaultLimit,
    this.offset = 0,
  });

  /// The page size used when the caller does not choose one.
  static const int defaultLimit = 50;

  /// The largest page a caller may ask for.
  static const int maxLimit = 200;

  final MemoryKind? kind;
  final MemoryState? state;
  final MemorySensitivity? sensitivity;
  final MemorySourceType? sourceType;
  final String? sourceId;
  final String? workspaceId;

  /// When true, restricts results to global memories (`workspaceId == null`).
  /// Cannot be combined with a non-null [workspaceId].
  final bool globalOnly;
  final bool includeDeleted;
  final int limit;
  final int offset;
}

/// One memory with the records attached to it.
class MemoryHit {
  const MemoryHit({
    required this.item,
    required this.tags,
    required this.links,
  });

  final MemoryItem item;
  final List<String> tags;
  final List<MemoryLink> links;
}

/// How many active memories exist against the soft cap.
class MemoryQuotaState {
  const MemoryQuotaState({required this.activeItems, required this.softCap});

  final int activeItems;
  final int softCap;

  /// True when the store reached or passed the soft cap. This is a warning:
  /// writes are still accepted, never silently dropped.
  bool get isAtOrAboveCap => activeItems >= softCap;
}

/// What a write did.
enum MemoryWriteOutcome {
  /// A new memory row was created.
  created,

  /// An identical memory already existed; nothing was written.
  duplicate,

  /// An existing memory was corrected to a new revision.
  corrected,

  /// The requested value was already stored; nothing was written.
  unchanged,
}

/// The result of a memory write.
class MemoryWriteResult {
  const MemoryWriteResult({
    required this.item,
    required this.outcome,
    required this.quota,
  });

  final MemoryItem item;
  final MemoryWriteOutcome outcome;
  final MemoryQuotaState quota;

  bool get isDuplicate => outcome == MemoryWriteOutcome.duplicate;
}

/// Configurable retention limits, stored in `app_settings`.
class MemoryRetentionSettings {
  const MemoryRetentionSettings({
    this.derivedMemoryDays = defaultDerivedMemoryDays,
    this.deletedMemoryDays = defaultDeletedMemoryDays,
    this.revisionKeepCount = defaultRevisionKeepCount,
    this.revisionKeepDays = defaultRevisionKeepDays,
    this.activeItemSoftCap = defaultActiveItemSoftCap,
  });

  static const int defaultDerivedMemoryDays = 90;
  static const int defaultDeletedMemoryDays = 30;
  static const int defaultRevisionKeepCount = 5;
  static const int defaultRevisionKeepDays = 90;
  static const int defaultActiveItemSoftCap = 10000;

  /// Bounds for configured windows and counters.
  ///
  /// Day windows are at least one day (so a configured 0 cannot expire items
  /// immediately) and capped far below `Duration` overflow (10 years). Counts
  /// and the quota cap are non-negative. Malformed or out-of-range stored
  /// values fall back to the defaults instead of being rewritten.
  static const int minDayWindow = 1;
  static const int maxDayWindow = 3650;
  static const int minRevisionKeepCount = 0;
  static const int maxRevisionKeepCount = 1000;
  static const int minActiveItemSoftCap = 0;
  static const int maxActiveItemSoftCap = 1000000;

  /// How long an inferred or projected memory stays before it expires.
  final int derivedMemoryDays;

  /// How long a soft-deleted memory is kept before it is purged.
  final int deletedMemoryDays;

  /// How many revision events per memory are always kept.
  final int revisionKeepCount;

  /// How long revision events are always kept, even beyond the count.
  final int revisionKeepDays;

  /// The active-item count that raises the quota warning.
  final int activeItemSoftCap;
}

/// The `app_settings` keys of the retention limits.
abstract final class MemorySettingKeys {
  static const String derivedMemoryDays = 'memory.retention.derived_days';
  static const String deletedMemoryDays = 'memory.retention.deleted_days';
  static const String revisionKeepCount = 'memory.retention.revision_count';
  static const String revisionKeepDays = 'memory.retention.revision_days';
  static const String activeItemSoftCap = 'memory.quota.active_soft_cap';
}

/// What one maintenance pass changed.
class MemoryMaintenanceReport {
  const MemoryMaintenanceReport({
    required this.expiredItems,
    required this.purgedItems,
    required this.prunedRevisionEvents,
    required this.quota,
  });

  final int expiredItems;
  final int purgedItems;
  final int prunedRevisionEvents;
  final MemoryQuotaState quota;
}
