// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'model_dao.dart';

// ignore_for_file: type=lint
mixin _$ModelDaoMixin on DatabaseAccessor<AppDatabase> {
  $LocalModelsTable get localModels => attachedDatabase.localModels;
  ModelDaoManager get managers => ModelDaoManager(this);
}

class ModelDaoManager {
  final _$ModelDaoMixin _db;
  ModelDaoManager(this._db);
  $$LocalModelsTableTableManager get localModels =>
      $$LocalModelsTableTableManager(_db.attachedDatabase, _db.localModels);
}
