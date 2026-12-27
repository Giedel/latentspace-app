import 'package:drift/drift.dart';

/// Legacy local model metadata retained for existing database compatibility.
///
/// The application lifecycle now uses one fixed model artifact and does not
/// expose model registry or selection UI.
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
