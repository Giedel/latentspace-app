import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/backup/cloud_backup_gateway.dart';
import 'package:latentspace/core/backup/google_drive_backup_gateway.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/backup/providers/cloud_backup_providers.dart';
import 'package:latentspace/features/backup/widgets/cloud_backup_section.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

class _FakeCloudBackupGateway implements CloudBackupGateway {
  CloudAccount? account;
  List<CloudBackupEntry> entries = [];
  CloudBackupException? signInError;
  int deleteCalls = 0;

  @override
  Future<CloudAccount?> currentAccount() async => account;

  @override
  Future<CloudAccount?> signIn() async {
    if (signInError != null) throw signInError!;
    account = const CloudAccount(email: 'user@example.com');
    return account;
  }

  @override
  Future<void> signOut() async {
    account = null;
  }

  @override
  Future<List<CloudBackupEntry>> listBackups() async => List.of(entries);

  @override
  Future<CloudBackupEntry> uploadBackup({
    required File file,
    required String fileName,
  }) async {
    final entry = CloudBackupEntry(
      id: 'id-1',
      name: fileName,
      createdAt: DateTime.utc(2027, 1, 2, 12, 0),
      sizeInBytes: await file.length(),
    );
    entries = [entry, ...entries];
    return entry;
  }

  @override
  Future<Stream<List<int>>> downloadBackup(CloudBackupEntry entry) async =>
      const Stream.empty();

  @override
  Future<void> deleteBackup(CloudBackupEntry entry) async {
    deleteCalls++;
    entries = entries.where((e) => e.id != entry.id).toList(growable: false);
  }
}

void main() {
  test('parseDriveEntry parses valid Drive file metadata', () {
    final entry = GoogleDriveBackupGateway.parseDriveEntry({
      'id': 'abc123',
      'name': 'latentspace-20270102-060000000Z.sqlite',
      'createdTime': '2027-01-02T06:00:00.000Z',
      'size': '4096',
    });
    expect(entry, isNotNull);
    expect(entry!.id, 'abc123');
    expect(entry.sizeInBytes, 4096);
    expect(entry.createdAt, DateTime.utc(2027, 1, 2, 6, 0));
  });

  test('parseDriveEntry returns null when id or name is missing', () {
    expect(GoogleDriveBackupGateway.parseDriveEntry({'id': ''}), isNull);
    expect(GoogleDriveBackupGateway.parseDriveEntry({'name': 'a'}), isNull);
  });

  testWidgets('CloudBackupSection connects and shows remote entries', (
    tester,
  ) async {
    final db = createTestDatabase();
    addTearDown(db.close);

    final gateway = _FakeCloudBackupGateway()
      ..entries = [
        CloudBackupEntry(
          id: 'remote-1',
          name: 'latentspace-20270102-060000000Z.sqlite',
          createdAt: DateTime.utc(2027, 1, 2, 6, 0),
          sizeInBytes: 2048,
        ),
      ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          cloudBackupGatewayProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: CloudBackupSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cloud-backup-signin')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cloud-backup-signin')));
    await tester.pumpAndSettle();

    expect(find.text('user@example.com'), findsOneWidget);
    expect(find.byKey(const ValueKey('cloud-backup-upload')), findsOneWidget);
    expect(find.byKey(const ValueKey('cloud-entry-remote-1')), findsOneWidget);
  });

  testWidgets('CloudBackupSection shows friendly error on sign-in failure', (
    tester,
  ) async {
    final db = createTestDatabase();
    addTearDown(db.close);

    final gateway = _FakeCloudBackupGateway()
      ..signInError = const CloudBackupException(
        CloudBackupErrorCode.authFailed,
        'Google sign-in failed. Check your connection and try again.',
      );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          cloudBackupGatewayProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: CloudBackupSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('cloud-backup-signin')));
    await tester.pumpAndSettle();

    expect(
      find.text('Google sign-in failed. Check your connection and try again.'),
      findsOneWidget,
    );
  });
}
