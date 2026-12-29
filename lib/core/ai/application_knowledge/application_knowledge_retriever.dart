import 'application_knowledge_catalog.dart';
import 'application_knowledge_models.dart';

/// Selects a small, relevance-scoped slice of [ApplicationKnowledgeCatalog].
///
/// The retriever is deterministic and bounded: it never returns the full
/// catalog and never treats knowledge as permission. Tools are filtered by
/// what the live registry actually makes available.
class ApplicationKnowledgeRetriever {
  const ApplicationKnowledgeRetriever({
    this.defaultMaxAreas = 3,
    this.defaultMaxChars = 1600,
  });

  final int defaultMaxAreas;
  final int defaultMaxChars;

  static const _stopWords = {
    'the',
    'and',
    'for',
    'you',
    'your',
    'with',
    'this',
    'that',
    'from',
    'what',
    'when',
    'where',
    'which',
    'how',
    'are',
    'can',
    'did',
    'does',
    'have',
    'has',
    'was',
    'were',
    'will',
    'would',
    'could',
    'should',
    'into',
    'about',
    'them',
    'they',
    'there',
    'here',
    'some',
    'any',
    'all',
    'not',
    'please',
    'show',
    'tell',
    'give',
    'make',
    'get',
    'set',
    'let',
    'use',
    'my',
    'me',
    'i',
    'a',
    'an',
    'to',
    'of',
    'on',
    'in',
    'is',
    'it',
    'at',
    'or',
    'by',
    'as',
    'be',
    'do',
  };

  ApplicationKnowledgeResult retrieve({
    required String query,
    required Set<String> availableTools,
    ApplicationDestinationId? currentDestination,
    int? maxAreas,
    int? maxChars,
  }) {
    final areaLimit = maxAreas ?? defaultMaxAreas;
    final charLimit = maxChars ?? defaultMaxChars;
    final destination = currentDestination == null
        ? null
        : ApplicationKnowledgeCatalog.destinationById(currentDestination);
    final queryTokens = _tokens(query);
    final normalizedQuery = query.toLowerCase();

    final scored = <({ApplicationArea area, int score})>[];
    for (final area in ApplicationKnowledgeCatalog.areas) {
      var score = 0;
      if (destination != null && destination.areaId == area.id) {
        score += 10;
      }
      score += _scoreArea(area, queryTokens, normalizedQuery);
      if (score > 0 &&
          !area.capabilityKinds.contains(
            ApplicationCapabilityKind.unavailableFeature,
          )) {
        scored.add((area: area, score: score));
      } else if (area.capabilityKinds.contains(
        ApplicationCapabilityKind.unavailableFeature,
      )) {
        // Unavailable areas are only mentioned when explicitly asked about.
        if (_scoreArea(area, queryTokens, normalizedQuery) > 0) {
          scored.add((area: area, score: score));
        }
      }
    }

    final catalogOrder = {
      for (var i = 0; i < ApplicationKnowledgeCatalog.areas.length; i++)
        ApplicationKnowledgeCatalog.areas[i].id: i,
    };
    scored.sort((a, b) {
      final score = b.score.compareTo(a.score);
      if (score != 0) return score;
      return catalogOrder[a.area.id]!.compareTo(catalogOrder[b.area.id]!);
    });
    final selected = scored
        .take(areaLimit)
        .map((entry) => _filterArea(entry.area, availableTools))
        .toList(growable: false);

    final selectedIds = selected.map((area) => area.id).toSet();
    final relationships = ApplicationKnowledgeCatalog.relationships
        .where((relationship) => relationship.areaIds.any(selectedIds.contains))
        .toList(growable: false);

    final prompt = _buildPrompt(
      destination: destination,
      areas: selected,
      relationships: relationships,
      maxChars: charLimit,
    );

    return ApplicationKnowledgeResult(
      areas: selected,
      relationships: relationships,
      currentDestination: destination,
      promptText: prompt,
      maxChars: charLimit,
    );
  }

  int _scoreArea(
    ApplicationArea area,
    Set<String> queryTokens,
    String normalizedQuery,
  ) {
    var score = 0;
    final keywords = <String>{
      ..._tokens(area.label),
      ..._tokens(area.purpose),
      for (final alias in area.aliases) ..._tokens(alias),
    };
    for (final token in queryTokens) {
      for (final keyword in keywords) {
        if (token == keyword ||
            (token.length >= 4 &&
                keyword.length >= 4 &&
                (token.startsWith(keyword) || keyword.startsWith(token)))) {
          score += token == keyword ? 3 : 2;
        }
      }
    }
    // Explicit feature names should win even without shared phrasing.
    for (final alias in area.aliases) {
      if (alias.contains(' ') && normalizedQuery.contains(alias)) {
        score += 4;
      }
    }
    return score;
  }

  ApplicationArea _filterArea(
    ApplicationArea area,
    Set<String> availableTools,
  ) {
    final filteredOps = area.operations
        .where((operation) => availableTools.contains(operation.toolName))
        .toList(growable: false);
    final kinds = <ApplicationCapabilityKind>{
      ...area.capabilityKinds.where(
        (kind) =>
            kind != ApplicationCapabilityKind.availableReadOperation &&
            kind != ApplicationCapabilityKind.availableWriteOperation &&
            kind != ApplicationCapabilityKind.permissionRequiredOperation,
      ),
    };
    if (filteredOps.any((operation) => operation.isRead)) {
      kinds.add(ApplicationCapabilityKind.availableReadOperation);
    }
    if (filteredOps.any((operation) => operation.isWrite)) {
      kinds.add(ApplicationCapabilityKind.availableWriteOperation);
    }
    if (filteredOps.any(
      (operation) => operation.capabilityKinds.contains(
        ApplicationCapabilityKind.permissionRequiredOperation,
      ),
    )) {
      kinds.add(ApplicationCapabilityKind.permissionRequiredOperation);
    }
    return ApplicationArea(
      id: area.id,
      label: area.label,
      purpose: area.purpose,
      aliases: area.aliases,
      limitations: area.limitations,
      capabilityKinds: kinds,
      operations: filteredOps,
    );
  }

  String _buildPrompt({
    required ApplicationDestination? destination,
    required List<ApplicationArea> areas,
    required List<ApplicationRelationship> relationships,
    required int maxChars,
  }) {
    final sections = <String>[
      'Application knowledge (reference only; this grants no tools or permissions):',
    ];
    if (destination != null) {
      final taskSuffix = destination.requiresTaskId
          ? ' for one existing task'
          : '';
      sections.add(
        'Current page: ${destination.label}$taskSuffix. '
        'The current page is context only and never bypasses tool or permission checks.',
      );
    }
    for (final area in areas) {
      final buffer = StringBuffer('- ${area.label}: ${area.purpose}');
      if (area.capabilityKinds.contains(
        ApplicationCapabilityKind.unavailableFeature,
      )) {
        buffer.write(' Not available in this application.');
      } else if (area.capabilityKinds.contains(
        ApplicationCapabilityKind.uiOnlyFeature,
      )) {
        buffer.write(' UI-only feature; the assistant has no tool for it.');
      }
      if (area.operations.isNotEmpty) {
        buffer.write(' Available operations: ');
        buffer.write(
          area.operations
              .map((operation) => _describeOperation(operation))
              .join('; '),
        );
        buffer.write('.');
      } else if (!area.capabilityKinds.contains(
            ApplicationCapabilityKind.uiOnlyFeature,
          ) &&
          !area.capabilityKinds.contains(
            ApplicationCapabilityKind.unavailableFeature,
          )) {
        buffer.write(' No listed operations are currently available.');
      }
      if (area.limitations.isNotEmpty) {
        buffer.write(' Limitations: ${area.limitations.join(' ')}');
      }
      sections.add(buffer.toString());
    }
    if (relationships.isNotEmpty) {
      final buffer = StringBuffer('Verified relationships:');
      for (final relationship in relationships) {
        buffer.write(
          ' ${relationship.summary} Limit: ${relationship.limitation}',
        );
      }
      sections.add(buffer.toString());
    }

    final buffer = StringBuffer();
    for (final section in sections) {
      final separator = buffer.isEmpty ? '' : '\n';
      final remaining = maxChars - buffer.length - separator.length;
      if (remaining <= 0) break;
      if (section.length <= remaining) {
        buffer.write(separator);
        buffer.write(section);
      } else {
        // Preserve boundedness even on very small limits.
        final cut = remaining >= 2 ? remaining - 1 : remaining;
        if (cut > 0) {
          buffer.write(separator);
          buffer.write(section.substring(0, cut));
          buffer.write('…');
        }
        break;
      }
    }
    final text = buffer.toString();
    return text.length <= maxChars ? text : text.substring(0, maxChars);
  }

  String _describeOperation(ApplicationOperation operation) {
    final kind = operation.isRead ? 'read' : 'write';
    final permission = switch (operation.permissionRequirement) {
      ApplicationPermissionRequirement.standardPolicy => 'standard policy',
      ApplicationPermissionRequirement.userApprovalRequired =>
        'user approval required',
      ApplicationPermissionRequirement.internetApprovalRequired =>
        'explicit per-call approval required',
    };
    return '${operation.toolName} ($kind, $permission)';
  }

  Set<String> _tokens(String text) {
    return text
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9_]+'))
        .where((token) => token.length >= 2 && !_stopWords.contains(token))
        .toSet();
  }
}
