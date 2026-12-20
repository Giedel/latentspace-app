import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/conversation_messages_table.dart';
import '../tables/conversations_table.dart';

part 'conversation_dao.g.dart';

/// Persistence access for conversations and their ordered messages.
///
/// Lifecycle validation and buffering live in the Conversation Manager; this
/// DAO only performs typed reads and writes.
@DriftAccessor(tables: [Conversations, ConversationMessages])
class ConversationDao extends DatabaseAccessor<AppDatabase>
    with _$ConversationDaoMixin {
  ConversationDao(super.db);

  Future<void> insertConversation(ConversationsCompanion conversation) {
    return into(conversations).insert(conversation);
  }

  Future<Conversation?> findById(String id) {
    return (select(
      conversations,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Stream<Conversation?> watchById(String id) {
    return (select(
      conversations,
    )..where((t) => t.id.equals(id))).watchSingleOrNull();
  }

  Future<List<Conversation>> getConversations({
    bool includeDeleted = false,
    int? limit,
  }) {
    final query = select(conversations)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (!includeDeleted) {
      query.where((t) => t.deletedAt.isNull());
    }
    if (limit != null) {
      query.limit(limit);
    }
    return query.get();
  }

  Stream<List<Conversation>> watchConversations({bool includeDeleted = false}) {
    final query = select(conversations)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (!includeDeleted) {
      query.where((t) => t.deletedAt.isNull());
    }
    return query.watch();
  }

  Future<int> updateConversation(
    String id, {
    Value<String?> title = const Value.absent(),
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
  }) {
    return (update(conversations)..where((t) => t.id.equals(id))).write(
      ConversationsCompanion(
        title: title,
        updatedAt: updatedAt == null ? const Value.absent() : Value(updatedAt),
        deletedAt: deletedAt,
      ),
    );
  }

  Future<void> insertMessage(ConversationMessagesCompanion message) {
    return into(conversationMessages).insert(message);
  }

  Future<ConversationMessage?> findMessageById(String id) {
    return (select(
      conversationMessages,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Stream<ConversationMessage?> watchMessageById(String id) {
    return (select(
      conversationMessages,
    )..where((t) => t.id.equals(id))).watchSingleOrNull();
  }

  Future<List<ConversationMessage>> getMessages(
    String conversationId, {
    bool includeDeleted = false,
    bool onlyCompleted = false,
  }) {
    final query = select(conversationMessages)
      ..where((t) => t.conversationId.equals(conversationId))
      ..orderBy([(t) => OrderingTerm.asc(t.sequence)]);
    if (!includeDeleted) {
      query.where((t) => t.deletedAt.isNull());
    }
    if (onlyCompleted) {
      query.where((t) => t.status.equals('completed'));
    }
    return query.get();
  }

  Stream<List<ConversationMessage>> watchMessages(
    String conversationId, {
    bool includeDeleted = false,
  }) {
    final query = select(conversationMessages)
      ..where((t) => t.conversationId.equals(conversationId))
      ..orderBy([(t) => OrderingTerm.asc(t.sequence)]);
    if (!includeDeleted) {
      query.where((t) => t.deletedAt.isNull());
    }
    return query.watch();
  }

  Future<int> nextSequence(String conversationId) async {
    final maxSequence = conversationMessages.sequence.max();
    final query = selectOnly(conversationMessages)
      ..addColumns([maxSequence])
      ..where(conversationMessages.conversationId.equals(conversationId));
    final row = await query.getSingle();
    return (row.read(maxSequence) ?? 0) + 1;
  }

  Future<int> updateMessage(
    String id, {
    Value<String> content = const Value.absent(),
    Value<String> status = const Value.absent(),
    Value<DateTime?> completedAt = const Value.absent(),
    Value<DateTime?> deletedAt = const Value.absent(),
  }) {
    return (update(conversationMessages)..where((t) => t.id.equals(id))).write(
      ConversationMessagesCompanion(
        content: content,
        status: status,
        completedAt: completedAt,
        deletedAt: deletedAt,
      ),
    );
  }

  /// Permanently removes one message by exact id.
  ///
  /// Ownership and lifecycle rules are the caller's responsibility; this DAO
  /// only performs the deletion.
  Future<int> deleteMessageById(String id) {
    return (delete(conversationMessages)..where((t) => t.id.equals(id))).go();
  }
}
