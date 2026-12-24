import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'memory_errors.dart';
import 'memory_models.dart';

/// The memory rules enforced whenever a memory is written.
///
/// The policy is deterministic and has no I/O: the service applies it inside
/// its write transactions, so no caller (agent tool, adapter or UI) can bypass
/// it. It validates and normalizes values, rejects credentials and unsafe
/// content, decides the sensitivity of a memory and hashes the normalized
/// value for de-duplication.
///
/// Failures are [MemoryException]s with a stable [MemoryErrorCode]. Their
/// messages are fixed strings and never contain the rejected value.
///
/// Unicode normalization limitation: v1 does not apply NFC or other canonical
/// normalization to values or identifiers, so visually equivalent strings can
/// hash differently. Unicode bidi override/isolate controls are rejected.
class MemoryPolicy {
  const MemoryPolicy();

  /// The longest value the service accepts. The table allows 4,000; the
  /// product limit is stricter.
  static const int maxValueLength = 2000;

  /// The most tags one memory may carry.
  static const int maxTags = 20;

  /// The longest tag after normalization.
  static const int maxTagLength = 50;

  /// The most links one memory may carry.
  static const int maxLinks = 20;

  /// The longest memory key after normalization.
  static const int maxKeyLength = 100;

  /// The longest source label.
  static const int maxSourceLabelLength = 200;

  /// The longest source id.
  static const int maxSourceIdLength = 200;

  /// The longest link target type.
  static const int maxTargetTypeLength = 50;

  /// The longest link target id.
  static const int maxTargetIdLength = 200;

  /// The longest workspace id.
  static const int maxWorkspaceIdLength = 200;

  /// The longest audit event reason stored in `detail_json`.
  static const int maxEventReasonLength = 100;

  /// Normalizes [raw] and enforces every content rule.
  ///
  /// The result trims the value, unifies line endings to `\n` and removes
  /// trailing whitespace on each line. Empty values, values over
  /// [maxValueLength], credential-like values, HTML markup, control or bidi
  /// spoofing characters and binary-ish content are rejected.
  String normalizeValue(String raw) {
    if (_binaryPattern.hasMatch(raw)) {
      throw const MemoryException(
        MemoryErrorCode.binaryContent,
        'Memory value looks like binary data',
      );
    }
    if (_controlCharacterPattern.hasMatch(raw) ||
        _bidiControlPattern.hasMatch(raw)) {
      throw const MemoryException(
        MemoryErrorCode.controlCharacters,
        'Memory value contains control characters',
      );
    }
    if (_htmlPattern.hasMatch(raw)) {
      throw const MemoryException(
        MemoryErrorCode.htmlContent,
        'Memory value contains HTML markup',
      );
    }
    final normalized = _normalizeWhitespace(raw);
    if (normalized.isEmpty) {
      throw const MemoryException(
        MemoryErrorCode.emptyValue,
        'Memory value must not be empty',
      );
    }
    if (normalized.runes.length > maxValueLength) {
      throw const MemoryException(
        MemoryErrorCode.valueTooLong,
        'Memory value is too long',
      );
    }
    if (_looksLikeCredential(normalized)) {
      throw const MemoryException(
        MemoryErrorCode.credentialLikeContent,
        'Memory value looks like a credential or secret',
      );
    }
    return normalized;
  }

  /// The lowercase hex SHA-256 of an already normalized value.
  String hashOf(String normalizedValue) =>
      sha256.convert(utf8.encode(normalizedValue)).toString();

  /// The stored sensitivity for a memory.
  ///
  /// Defaults follow the kind and the content: finance rules, personal
  /// identifiers, health, relationship and location content are sensitive.
  /// A [requested] level can raise the result but never lower it, so content
  /// the user marks restricted stays restricted and sensitive content cannot
  /// be downgraded to normal.
  MemorySensitivity sensitivityFor({
    required MemoryKind kind,
    required String normalizedValue,
    MemorySensitivity? requested,
  }) {
    final computed = _computedSensitivity(kind, normalizedValue);
    if (requested == null) return computed;
    return MemorySensitivity.strictest(computed, requested);
  }

  /// Parses a stored kind, rejecting unknown values.
  MemoryKind requireKind(String wire) {
    final kind = MemoryKind.fromWire(wire);
    if (kind == null) {
      throw const MemoryException(
        MemoryErrorCode.invalidKind,
        'Unsupported memory kind',
      );
    }
    return kind;
  }

  /// Parses a stored origin, rejecting unknown values.
  MemoryOrigin requireOrigin(String wire) {
    final origin = MemoryOrigin.fromWire(wire);
    if (origin == null) {
      throw const MemoryException(
        MemoryErrorCode.invalidOrigin,
        'Unsupported memory origin',
      );
    }
    return origin;
  }

  /// Validates a contribution source and returns its trimmed form.
  MemorySource validateSource(MemorySource source) {
    final rawLabel = source.label;
    final label = rawLabel.trim();
    if (label.isEmpty || label.length > maxSourceLabelLength) {
      throw const MemoryException(
        MemoryErrorCode.invalidSource,
        'Memory source needs a short label',
      );
    }
    if (_hasUnsafeFieldContent(rawLabel) || _hasUnsafeFieldContent(label)) {
      throw const MemoryException(
        MemoryErrorCode.invalidSource,
        'Memory source label contains unsupported content',
      );
    }
    final rawId = source.id;
    String? id;
    if (rawId != null) {
      id = rawId.trim();
      if (id.isEmpty || id.length > maxSourceIdLength) {
        throw const MemoryException(
          MemoryErrorCode.invalidSource,
          'Memory source id must be 1-$maxSourceIdLength characters',
        );
      }
      if (_hasUnsafeFieldContent(rawId) || _hasUnsafeFieldContent(id)) {
        throw const MemoryException(
          MemoryErrorCode.invalidSource,
          'Memory source id contains unsupported content',
        );
      }
    }
    return MemorySource(type: source.type, id: id, label: label);
  }

  /// Validates an optional source id filter and returns its trimmed form.
  ///
  /// Mirrors the source.id rules: null passes through, non-null values are
  /// trimmed, must be 1-[maxSourceIdLength] characters and must not contain
  /// unsupported content.
  String? validateSourceIdFilter(String? raw) {
    if (raw == null) return null;
    final id = raw.trim();
    if (id.isEmpty || id.length > maxSourceIdLength) {
      throw const MemoryException(
        MemoryErrorCode.invalidSource,
        'Memory source id must be 1-$maxSourceIdLength characters',
      );
    }
    if (_hasUnsafeFieldContent(raw) || _hasUnsafeFieldContent(id)) {
      throw const MemoryException(
        MemoryErrorCode.invalidSource,
        'Memory source id contains unsupported content',
      );
    }
    return id;
  }

  /// Normalizes a topic key, or returns null when none was given.
  String? normalizeMemoryKey(String? raw) {
    if (raw == null) return null;
    if (_hasUnsafeFieldContent(raw)) {
      throw const MemoryException(
        MemoryErrorCode.invalidKey,
        'Memory key contains unsupported content',
      );
    }
    final key = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9._:-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (key.isEmpty || key.length > maxKeyLength) {
      throw const MemoryException(
        MemoryErrorCode.invalidKey,
        'Memory key must be 1-$maxKeyLength characters',
      );
    }
    if (_hasUnsafeFieldContent(key)) {
      throw const MemoryException(
        MemoryErrorCode.invalidKey,
        'Memory key contains unsupported content',
      );
    }
    return key;
  }

  /// Normalizes tags and removes duplicates while keeping order.
  List<String> normalizeTags(Iterable<String> raw) {
    final result = <String>[];
    for (final tag in raw) {
      if (_hasUnsafeFieldContent(tag)) {
        throw const MemoryException(
          MemoryErrorCode.invalidTag,
          'Tag contains unsupported content',
        );
      }
      var normalized = tag.trim().toLowerCase();
      if (normalized.startsWith('#')) normalized = normalized.substring(1);
      normalized = normalized
          .replaceAll(RegExp(r'\s+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      if (normalized.isEmpty ||
          normalized.length > maxTagLength ||
          _hasUnsafeFieldContent(normalized)) {
        throw const MemoryException(
          MemoryErrorCode.invalidTag,
          'Tag must be 1-$maxTagLength printable characters',
        );
      }
      if (!result.contains(normalized)) result.add(normalized);
    }
    if (result.length > maxTags) {
      throw const MemoryException(
        MemoryErrorCode.invalidTag,
        'At most $maxTags tags are allowed',
      );
    }
    return result;
  }

  /// Validates link targets and returns their trimmed form.
  List<MemoryLinkInput> validateLinks(Iterable<MemoryLinkInput> raw) {
    final result = <MemoryLinkInput>[];
    for (final link in raw) {
      final targetType = link.targetType.trim();
      final targetId = link.targetId.trim();
      if (targetType.isEmpty ||
          targetType.length > maxTargetTypeLength ||
          targetId.isEmpty ||
          targetId.length > maxTargetIdLength) {
        throw const MemoryException(
          MemoryErrorCode.invalidLink,
          'Link needs a target type and target id',
        );
      }
      if (_hasUnsafeFieldContent(link.targetType) ||
          _hasUnsafeFieldContent(link.targetId) ||
          _hasUnsafeFieldContent(targetType) ||
          _hasUnsafeFieldContent(targetId)) {
        throw const MemoryException(
          MemoryErrorCode.invalidLink,
          'Link target contains unsupported content',
        );
      }
      final duplicate = result.any(
        (existing) =>
            existing.targetType == targetType &&
            existing.targetId == targetId &&
            existing.relationship == link.relationship,
      );
      if (!duplicate) {
        result.add(
          MemoryLinkInput(
            targetType: targetType,
            targetId: targetId,
            relationship: link.relationship,
          ),
        );
      }
    }
    if (result.length > maxLinks) {
      throw const MemoryException(
        MemoryErrorCode.invalidLink,
        'At most $maxLinks links are allowed',
      );
    }
    return result;
  }

  /// Validates an optional workspace id.
  ///
  /// Null and blank values mean the global scope and return null. A non-blank
  /// id is trimmed and must be 1-[maxWorkspaceIdLength] safe identifier
  /// characters (letters, digits, `.`, `_`, `:`, `-`) with no control
  /// characters or credential-like content.
  String? validateWorkspaceId(String? raw) {
    if (raw == null) return null;
    if (_binaryPattern.hasMatch(raw) || _strictControlPattern.hasMatch(raw)) {
      throw const MemoryException(
        MemoryErrorCode.invalidWorkspace,
        'Workspace id contains unsupported content',
      );
    }
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > maxWorkspaceIdLength ||
        !_workspaceIdPattern.hasMatch(trimmed) ||
        _looksLikeCredential(trimmed)) {
      throw const MemoryException(
        MemoryErrorCode.invalidWorkspace,
        'Workspace id must be 1-$maxWorkspaceIdLength safe characters',
      );
    }
    return trimmed;
  }

  /// Returns a bounded, content-free audit reason.
  ///
  /// Caller-supplied reasons that are empty, over [maxEventReasonLength],
  /// contain control characters, HTML markup or credentials are replaced by
  /// [fallback], so `detail_json` never stores unbounded or unsafe values.
  String sanitizeEventReason(String raw, {required String fallback}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxEventReasonLength) {
      return fallback;
    }
    if (_hasUnsafeFieldContent(raw) || _hasUnsafeFieldContent(trimmed)) {
      return fallback;
    }
    return trimmed;
  }

  /// Validates a confidence in the closed 0.0-1.0 range.
  double validateConfidence(double value) {
    if (value.isNaN || value < 0 || value > 1) {
      throw const MemoryException(
        MemoryErrorCode.invalidConfidence,
        'Confidence must be between 0.0 and 1.0',
      );
    }
    return value;
  }

  /// Validates an optional expiry against [now].
  DateTime? validateExpiry(DateTime? expiresAt, DateTime now) {
    if (expiresAt == null) return null;
    if (expiresAt.isBefore(now)) {
      throw const MemoryException(
        MemoryErrorCode.invalidExpiry,
        'Expiry must not be in the past',
      );
    }
    return expiresAt;
  }

  /// Validates a read limit and offset.
  void validatePage(int limit, int offset) {
    if (limit < 1 || limit > MemoryQuery.maxLimit) {
      throw const MemoryException(
        MemoryErrorCode.invalidLimit,
        'Limit must be between 1 and ${MemoryQuery.maxLimit}',
      );
    }
    if (offset < 0) {
      throw const MemoryException(
        MemoryErrorCode.invalidLimit,
        'Offset must not be negative',
      );
    }
  }

  String _normalizeWhitespace(String raw) => raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t]+$'), ''))
      .join('\n')
      .trim();

  MemorySensitivity _computedSensitivity(
    MemoryKind kind,
    String normalizedValue,
  ) {
    if (kind == MemoryKind.financeRule) return MemorySensitivity.sensitive;
    if (_healthPattern.hasMatch(normalizedValue) ||
        _relationshipPattern.hasMatch(normalizedValue) ||
        _locationPattern.hasMatch(normalizedValue) ||
        _personalIdentifierPatterns.any(
          (pattern) => pattern.hasMatch(normalizedValue),
        )) {
      return MemorySensitivity.sensitive;
    }
    return MemorySensitivity.normal;
  }

  bool _hasUnsafeFieldContent(String value) =>
      _binaryPattern.hasMatch(value) ||
      _strictControlPattern.hasMatch(value) ||
      _htmlPattern.hasMatch(value) ||
      _looksLikeCredential(value);

  bool _looksLikeCredential(String value) {
    for (final pattern in _credentialPatterns) {
      if (pattern.hasMatch(value)) return true;
    }
    return _looksLikeCardNumber(value);
  }

  bool _looksLikeCardNumber(String value) {
    for (final match in _cardCandidatePattern.allMatches(value)) {
      final digits = match.group(0)!.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 13 && digits.length <= 19 && _passesLuhn(digits)) {
        return true;
      }
    }
    return false;
  }

  static bool _passesLuhn(String digits) {
    var sum = 0;
    var doubled = false;
    for (var index = digits.length - 1; index >= 0; index--) {
      var digit = digits.codeUnitAt(index) - 0x30;
      if (doubled) {
        digit *= 2;
        if (digit > 9) digit -= 9;
      }
      sum += digit;
      doubled = !doubled;
    }
    return sum % 10 == 0;
  }

  static final RegExp _binaryPattern = RegExp('[\u0000\uFFFD]');

  static final RegExp _controlCharacterPattern = RegExp(
    r'[\x01-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F]',
  );

  /// All C0/C1 controls, including NUL, tab, LF and CR, for single-line
  /// fields such as keys, tags, links, source metadata and workspace ids.
  static final RegExp _strictControlPattern = RegExp(r'[\x00-\x1F\x7F-\x9F]');

  /// Unicode bidi override, isolate and mark controls that can spoof text.
  static final RegExp _bidiControlPattern = RegExp(
    r'[\u200E\u200F\u202A-\u202E\u2066-\u2069]',
  );

  static final RegExp _workspaceIdPattern = RegExp(r'^[A-Za-z0-9._:-]+$');

  static final RegExp _htmlPattern = RegExp(r'</?[a-zA-Z][^>]*>|<!--');

  static final RegExp _cardCandidatePattern = RegExp(
    r'(?<!\d)\d(?:[ \t-]?\d){12,18}(?!\d)',
  );

  static RegExp _ci(String pattern) => RegExp(pattern, caseSensitive: false);

  static final List<RegExp> _credentialPatterns = [
    _ci(r'\b(?:password|passwd|pwd|passphrase)\b\s*[:=]\s*\S+'),
    _ci(
      r'\b(?:api[\s_-]?key|apikey|secret|client[\s_-]?secret)\b\s*[:=]\s*\S+',
    ),
    _ci(
      r'\b(?:token|auth[\s_-]?token|access[\s_-]?token|refresh[\s_-]?token|session[\s_-]?id)\b\s*[:=]\s*\S+',
    ),
    _ci(
      r'\b(?:card[\s_-]?number|credit[\s_-]?card|cvv|cvc|pin)\b\s*[:=]\s*\S+',
    ),
    // Quoted or JSON-style assignments where a secret field name is mapped
    // to a value.
    _ci(
      r'''["'](?:password|passwd|pwd|passphrase|api[\s_-]?key|apikey|secret|client[\s_-]?secret|token|auth[\s_-]?token|access[\s_-]?token|refresh[\s_-]?token|session[\s_-]?id|card[\s_-]?number|credit[\s_-]?card|cvv|cvc|pin)["']\s*[:=]\s*["']?[^\s"',}]+''',
    ),
    _ci(
      r'\b(?:recovery|backup)[\s_-]?codes?\b[^\n]{0,20}?\b[A-Za-z0-9]{4,}(?:[-\s][A-Za-z0-9]{4,})+',
    ),
    _ci(r'\bbearer\s+[A-Za-z0-9\-._~+/]{8,}=*'),
    _ci(r'\bauthorization\s*[:=]\s*basic\s+[A-Za-z0-9+/=]{8,}'),
    // URL with embedded credentials in the authority userinfo segment.
    _ci(r'\b[a-z][a-z0-9+.-]*://[^\s/@:]+:[^\s/@]+@[^\s/]+'),
    RegExp(r'\bsk-[A-Za-z0-9_-]{16,}'),
    _ci(r'\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9_-]{8,}'),
    RegExp(r'\bgh[pousr]_[A-Za-z0-9]{20,}'),
    RegExp(r'\bgithub_pat_[A-Za-z0-9_]{20,}'),
    RegExp(r'\bAKIA[0-9A-Z]{16}\b'),
    RegExp(r'\bAIza[0-9A-Za-z_-]{30,}'),
    RegExp(r'\bxox[baprs]-[A-Za-z0-9-]{10,}'),
    RegExp(r'eyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}'),
    RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----'),
  ];

  static final List<RegExp> _personalIdentifierPatterns = [
    RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+'),
    RegExp(r'\+?\d(?:[\d\s().-]*\d){8,}'),
    RegExp(r'\b\d{3}-\d{2}-\d{4}\b'),
    _ci(
      r'\b(?:passport|ssn|social security|national id|driver.?s? licen[cs]e)\b',
    ),
  ];

  static final RegExp _healthPattern = _ci(
    r'\b(?:health|medical|diagnos\w*|medication|allerg\w*|asthma|diabetes|therapy|therapist|doctor|hospital|illness|disease|surgery|pregnan\w*|depression|anxiety)\b',
  );

  static final RegExp _relationshipPattern = _ci(
    r'\b(?:relationship|married|marriage|divorc\w*|girlfriend|boyfriend|partner|wife|husband|spouse|family|children|kids|dating)\b',
  );

  static final RegExp _locationPattern = _ci(
    r'\b(?:address|street|avenue|road|boulevard|lives? (?:at|in)|home is|location|postal code|zip code|city of|neighbou?rhood)\b',
  );
}
