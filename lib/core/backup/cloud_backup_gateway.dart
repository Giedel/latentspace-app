import 'dart:io';

/// Signed-in cloud account summary displayed to the user.
class CloudAccount {
  const CloudAccount({required this.email, this.displayName});

  final String email;
  final String? displayName;
}

/// Metadata for one backup file stored in the user's cloud app-data space.
class CloudBackupEntry {
  const CloudBackupEntry({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.sizeInBytes,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final int sizeInBytes;
}

/// Typed, content-free failure categories for cloud backup operations.
enum CloudBackupErrorCode {
  notSignedIn,
  cancelled,
  offline,
  timeout,
  authFailed,
  quotaExceeded,
  notFound,
  failed,
}

/// Exception raised by [CloudBackupGateway] without leaking tokens or raw HTTP.
class CloudBackupException implements Exception {
  const CloudBackupException(this.code, this.message);

  final CloudBackupErrorCode code;
  final String message;

  @override
  String toString() => 'CloudBackupException(${code.name}): $message';
}

/// Abstraction for optional, user-owned cloud backup storage.
///
/// Implementations never send data unless the user explicitly signs in and
/// triggers an action.
abstract interface class CloudBackupGateway {
  /// Returns the currently signed-in account, or null if signed out.
  Future<CloudAccount?> currentAccount();

  /// Prompts the user to sign in and authorize backup storage access.
  ///
  /// Returns null when the user cancels sign-in.
  Future<CloudAccount?> signIn();

  /// Signs out from the current cloud account.
  Future<void> signOut();

  /// Lists available backup snapshots, newest first.
  Future<List<CloudBackupEntry>> listBackups();

  /// Uploads [file] as [fileName] and returns the created remote entry.
  Future<CloudBackupEntry> uploadBackup({
    required File file,
    required String fileName,
  });

  /// Streams the contents of [entry] so callers can validate it via
  /// `BackupLibrary.addFile`.
  Future<Stream<List<int>>> downloadBackup(CloudBackupEntry entry);

  /// Deletes [entry] from cloud storage.
  Future<void> deleteBackup(CloudBackupEntry entry);
}
