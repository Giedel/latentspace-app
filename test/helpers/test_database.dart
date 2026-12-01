import 'package:drift/native.dart';
import 'package:latentspace/core/database/app_database.dart';

/// Creates a fresh in-memory database for a single test.
AppDatabase createTestDatabase() => AppDatabase(NativeDatabase.memory());
