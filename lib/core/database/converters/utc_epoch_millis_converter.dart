import 'package:drift/drift.dart';

/// Converts [value] to the UTC epoch milliseconds stored by the database.
int toUtcEpochMillis(DateTime value) => value.toUtc().millisecondsSinceEpoch;

/// Stores [DateTime] values as UTC epoch milliseconds in an `INTEGER` column.
///
/// The database only ever stores an instant in UTC. Converting an instant to a
/// local time zone for display belongs to the UI or service layer, never to a
/// table or DAO.
class UtcEpochMillisConverter extends TypeConverter<DateTime, int> {
  const UtcEpochMillisConverter();

  @override
  DateTime fromSql(int fromDb) =>
      DateTime.fromMillisecondsSinceEpoch(fromDb, isUtc: true);

  @override
  int toSql(DateTime value) => toUtcEpochMillis(value);
}
