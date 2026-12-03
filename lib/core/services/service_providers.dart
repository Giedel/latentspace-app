import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_providers.dart';
import 'recovery_service.dart';

/// Startup/recovery service for interrupted tasks.
final recoveryServiceProvider = Provider<RecoveryService>(
  (ref) => RecoveryService(ref.watch(appDatabaseProvider)),
);
