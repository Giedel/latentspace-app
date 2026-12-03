import 'package:drift/drift.dart';

/// Registry of local model files available to the inference layer.
///
/// The canonical file path is the primary key, matching `ModelDescriptor.id`.
/// This table is additive: the existing file-based discovery remains the source
/// of truth for the runtime test screen until model management is promoted.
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
