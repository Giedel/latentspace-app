import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/memory/memory_models.dart';
import '../../../core/memory/memory_retriever.dart';

/// Formats bounded completed conversation turns for follow-up Agent Tasks.
List<String> formatConversationContext(
  List<ConversationMessage> messages, {
  required String excludeUserMessageId,
}) {
  const maxTurns = 6;
  const maxCharsPerLine = 300;
  final lines = <String>[];
  for (final message in messages) {
    if (message.id == excludeUserMessageId) continue;
    if (message.status != ConversationMessageStatus.completed) continue;
    final content = message.content.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (content.isEmpty) continue;
    final label = message.role == ConversationRole.user ? 'User' : 'Assistant';
    final clipped = content.length > maxCharsPerLine
        ? '${content.substring(0, maxCharsPerLine - 3)}...'
        : content;
    lines.add('$label: $clipped');
  }
  if (lines.length <= maxTurns) return lines;
  return lines.sublist(lines.length - maxTurns);
}

/// Retrieves relevant memories for a chat turn.
///
/// Degrades to empty memories on transient failures so the user can keep
/// chatting, logs the failure in debug builds, and rethrows serious SQLite
/// corruption or integrity errors instead of hiding them.
Future<List<MemoryHit>> retrieveMemoriesSafely(
  MemoryRetriever retriever,
  String query,
) async {
  try {
    final retrieved = await retriever.retrieve(query: query);
    return retrieved.memories;
  } on SqliteException catch (error) {
    const integrityCodes = <int>{11, 19, 26}; // CORRUPT, CONSTRAINT, NOTADB
    if (integrityCodes.contains(error.resultCode)) rethrow;
    if (kDebugMode) {
      debugPrint('Memory retrieval degraded in chat: $error');
    }
    return const [];
  } catch (error) {
    if (kDebugMode) {
      debugPrint('Memory retrieval degraded in chat: $error');
    }
    return const [];
  }
}

/// A copy that later changes to the memories cannot reach.
List<MemoryHit> freezeMemorySnapshot(List<MemoryHit> memories) =>
    List<MemoryHit>.unmodifiable(
      memories.map(
        (memory) => MemoryHit(
          item: memory.item,
          tags: List<String>.unmodifiable(memory.tags),
          links: List<MemoryLink>.unmodifiable(memory.links),
        ),
      ),
    );
