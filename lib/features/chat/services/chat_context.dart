import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../../core/memory/memory_models.dart';
import '../../../core/memory/memory_retriever.dart';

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
