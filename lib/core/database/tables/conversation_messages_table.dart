import 'package:drift/drift.dart';

import 'conversations_table.dart';

/// One persisted user or assistant message within a conversation.
///
/// Assistant messages are created in the `generating` state and may end as
/// `completed`, `cancelled`, or `failed` while preserving partial content.
@DataClassName('ConversationMessage')
class ConversationMessages extends Table {
  TextColumn get id => text()();

  TextColumn get conversationId =>
      text().references(Conversations, #id, onDelete: KeyAction.cascade)();

  /// Monotonic ordering within the conversation.
  IntColumn get sequence => integer()();

  /// `user` or `assistant`.
  TextColumn get role => text()();

  TextColumn get content => text().withDefault(const Constant(''))();

  /// One of the values in `ConversationMessageStatus`.
  TextColumn get status => text()();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get completedAt => dateTime().nullable()();

  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
