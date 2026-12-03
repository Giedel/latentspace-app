import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/local_models_table.dart';

part 'model_dao.g.dart';

@DriftAccessor(tables: [LocalModels])
class ModelDao extends DatabaseAccessor<AppDatabase> with _$ModelDaoMixin {
  ModelDao(super.db);

  Future<void> upsert(LocalModelsCompanion model) {
    return into(localModels).insertOnConflictUpdate(model);
  }

  Future<List<LocalModel>> getAll() {
    return (select(localModels)
          ..orderBy([(t) => OrderingTerm.asc(t.displayName)]))
        .get();
  }

  Stream<List<LocalModel>> watchAll() {
    return (select(localModels)
          ..orderBy([(t) => OrderingTerm.asc(t.displayName)]))
        .watch();
  }

  Future<LocalModel?> findById(String id) {
    return (select(localModels)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<int> deleteModel(String id) {
    return (delete(localModels)..where((t) => t.id.equals(id))).go();
  }
}
