import '../../ai/agent/agent_status.dart';
import '../../ai/runtime/model_manager/model_catalog.dart';
import '../daos/settings_dao.dart';

/// Typed access to the key/value settings store.
class SettingsRepository {
  static const selectedModelIdKey = 'selected_model_id';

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

  /// Returns the persisted C4.1 permission prompt mode.
  ///
  /// Legacy `task_permission_mode` values are not treated as the new setting;
  /// both legacy modes safely fall back to the approved default.
  Future<String> getPermissionPromptMode() async {
    final value = await getString(PermissionPromptMode.settingKey);
    if (value != null && PermissionPromptMode.all.contains(value)) {
      return value;
    }
    return PermissionPromptMode.defaultMode;
  }

  /// Persists the C4.1 permission prompt mode.
  Future<void> setPermissionPromptMode(String mode) {
    if (!PermissionPromptMode.all.contains(mode)) {
      throw ArgumentError.value(
        mode,
        'mode',
        'Unsupported permission_prompt_mode',
      );
    }
    return setString(PermissionPromptMode.settingKey, mode);
  }

  /// Returns the persisted legacy `task_permission_mode`, defaulting to
  /// [TaskPermissionMode.requirePermission] when unset or invalid.
  Future<String> getTaskPermissionMode() async {
    final value = await getString(TaskPermissionMode.settingKey);
    if (value != null && TaskPermissionMode.all.contains(value)) {
      return value;
    }
    return TaskPermissionMode.defaultMode;
  }

  /// Persists `task_permission_mode`, validating against supported modes.
  Future<void> setTaskPermissionMode(String mode) {
    if (!TaskPermissionMode.all.contains(mode)) {
      throw ArgumentError.value(
        mode,
        'mode',
        'Unsupported task_permission_mode',
      );
    }
    return setString(TaskPermissionMode.settingKey, mode);
  }

  /// Returns the selected model ID only when it still exists in the catalog.
  Future<String?> getSelectedModelId() async {
    final id = await getString(selectedModelIdKey);
    if (id == null) return null;
    for (final model in ModelCatalog.models) {
      if (model.id == id) return id;
    }
    return null;
  }

  /// Persists a model ID after its artifact has been downloaded and verified.
  Future<void> setSelectedModelId(String modelId) {
    if (!ModelCatalog.models.any((model) => model.id == modelId)) {
      throw ArgumentError.value(modelId, 'modelId', 'Unsupported model ID');
    }
    return setString(selectedModelIdKey, modelId);
  }

  Future<int> remove(String key) => _dao.removeValue(key);
}
