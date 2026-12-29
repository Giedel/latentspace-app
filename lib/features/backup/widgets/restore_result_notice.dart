import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/database_restore.dart';
import '../providers/restore_providers.dart';
import 'backup_tile.dart';

/// Says once, over [child], how the restore at this start ended.
class RestoreResultNotice extends ConsumerStatefulWidget {
  const RestoreResultNotice({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RestoreResultNotice> createState() =>
      _RestoreResultNoticeState();
}

class _RestoreResultNoticeState extends ConsumerState<RestoreResultNotice> {
  @override
  void initState() {
    super.initState();
    unawaited(_show());
  }

  Future<void> _show() async {
    final result = await ref.read(restoreResultProvider.future);
    if (result == null || !mounted) return;
    // Forgotten only once it was read, in case the app is closed before that.
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          result.succeeded ? 'Backup restored' : 'The backup was not restored',
        ),
        content: Text(_message(context, result)),
        actions: [
          FilledButton(
            key: const ValueKey('restore-result-ok'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    try {
      await ref.read(databaseRestoreProvider).clearResult();
    } catch (error) {
      debugPrint('Restore result not cleared: $error');
    }
  }

  static String _message(BuildContext context, RestoreResult result) {
    if (!result.succeeded) {
      return 'Something went wrong, so LatentSpace kept your current data. '
          'Check that there is free space, then try again.';
    }
    final savedAt = result.safetyBackupAt;
    if (savedAt == null) return 'Your data is back to how it was then.';
    return 'What you had before is saved as the backup from '
        '${backupTimeText(context, savedAt)}. You find it in Settings, under '
        'Your data.';
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
