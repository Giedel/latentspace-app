import 'package:drift/drift.dart';

/// Persistent registry of local model files and their management metadata.
///
/// The canonical file path is the primary key, matching `ModelDescriptor.id`.
@DataClassName('LocalModel')
class LocalModels extends Table {
  TextColumn get id => text()();

  TextColumn get displayName => text()();

  TextColumn get path => text()();

  IntColumn get sizeBytes => integer().nullable()();

  /// Inference engine key, e.g. `litert`.
  TextColumn get engineType => text().withDefault(const Constant('litert'))();

  DateTimeColumn get importedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
