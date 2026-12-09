import 'package:latentspace/core/database/repositories/settings_repository.dart';

/// A [SettingsRepository] that records how many values were written.
///
/// Lets tests assert that intermediate slider updates do not hit storage.
class CountingSettingsRepository extends SettingsRepository {
  CountingSettingsRepository(super.dao);

  int writes = 0;
  final List<MapEntry<String, String>> written = [];

  @override
  Future<void> setString(String key, String value) {
    writes++;
    written.add(MapEntry(key, value));
    return super.setString(key, value);
  }
}
