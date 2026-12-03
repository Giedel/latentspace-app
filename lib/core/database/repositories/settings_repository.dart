import '../daos/settings_dao.dart';

/// Typed access to the key/value settings store.
class SettingsRepository {
  SettingsRepository(this._dao);

  final SettingsDao _dao;

  Future<String?> getString(String key) => _dao.getValue(key);

  Future<Map<String, String>> getAll() => _dao.getAll();

  Stream<Map<String, String>> watchAll() => _dao.watchAll();

  Future<void> setString(String key, String value) => _dao.setValue(key, value);

  Future<void> setBool(String key, bool value) =>
      _dao.setValue(key, value ? 'true' : 'false');

  Future<bool?> getBool(String key) async {
    final value = await _dao.getValue(key);
    if (value == null) return null;
    return value == 'true';
  }

  Future<int> remove(String key) => _dao.removeValue(key);
}
