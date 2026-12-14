import 'package:drift/drift.dart';

/// A user-facing assistant conversation.
///
/// Conversations are soft-deleted so they remain recoverable during the
/// approved retention period. Hard deletion is intentionally not implemented
/// until retention rules are decided.
@DataClassName('Conversation')
class Conversations extends Table {
  TextColumn get id => text()();

  TextColumn get title => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get updatedAt => dateTime()();

  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
