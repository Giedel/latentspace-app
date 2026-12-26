import 'package:drift/drift.dart';

import '../app_database.dart';
import '../daos/model_dao.dart';

/// Provides persistent access to the local model registry.
class ModelRepository {
  ModelRepository(this._dao);

  final ModelDao _dao;

  Future<void> upsert({
    required String id,
    required String displayName,
    required String path,
    int? sizeBytes,
    String engineType = 'litert',
    DateTime? importedAt,
  }) {
    return _dao.upsert(
      LocalModelsCompanion.insert(
        id: id,
        displayName: displayName,
        path: path,
        sizeBytes: Value(sizeBytes),
        engineType: Value(engineType),
        importedAt: importedAt ?? DateTime.now(),
      ),
    );
  }

  Future<List<LocalModel>> getAll() => _dao.getAll();

  Stream<List<LocalModel>> watchAll() => _dao.watchAll();

  Future<LocalModel?> findById(String id) => _dao.findById(id);

  Future<int> delete(String id) => _dao.deleteModel(id);
}
