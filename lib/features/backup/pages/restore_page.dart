import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/backup_library.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../providers/restore_providers.dart';
import '../widgets/backup_tile.dart';

/// Explains what restoring [backup] replaces, prepares it, and then holds the
/// user here until they close the app or cancel.
class RestorePage extends ConsumerStatefulWidget {
  const RestorePage({super.key, required this.backup});

  final BackupFile backup;

  @override
  ConsumerState<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends ConsumerState<RestorePage> {
  /// Only Android lets an app close itself.
  bool get _canCloseApp => defaultTargetPlatform == TargetPlatform.android;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(restoreControllerProvider);
    final controller = ref.read(restoreControllerProvider.notifier);
    ref.listen(restoreControllerProvider, (_, next) {
      if (next is! RestoreCancelled) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Restore cancelled. Your data was not changed.'),
          ),
        );
      Navigator.of(context).pop();
    });

    return PopScope(
      canPop: !state.locksApp,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !state.locksApp,
          title: const Text('Restore backup'),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.assistantSheetMaxWidth,
              ),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.sm,
                  AppSpacing.xl,
                  AppSpacing.xxxl,
                ),
                children: switch (state) {
                  RestorePreparing() => _preparing(),
                  RestoreReady(:final cancelFailed) => _ready(
                    controller,
                    cancelFailed: cancelFailed,
                  ),
                  _ => _explain(
                    controller,
                    failure: state is RestoreFailed ? state.failure : null,
                  ),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _explain(
    RestoreController controller, {
    required RestoreFailure? failure,
  }) => [
    _Heading(
      icon: Symbols.settings_backup_restore_rounded,
      title: 'Go back to ${backupTimeLabel(context, widget.backup)}?',
      message:
          'This replaces what is in LatentSpace now with what this backup '
          'holds.',
    ),
    const AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      padding: EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          _Point(
            icon: Symbols.swap_horiz_rounded,
            text:
                'Notes, plans, finances, memories, chats and settings go back '
                'to how they were. Anything newer is no longer in the app.',
          ),
          _Point(
            icon: Symbols.inventory_2_rounded,
            text:
                'What you have now is saved as a backup first, so you can '
                'return to it.',
          ),
          _Point(
            icon: Symbols.folder_rounded,
            text:
                'Files in your workspaces are not part of a backup and stay as '
                'they are. Some older changes to them can no longer be undone.',
          ),
          _Point(
            icon: Symbols.shield_rounded,
            text:
                'The assistant asks before sensitive changes again, even if '
                'you had turned that off.',
            isLast: true,
          ),
        ],
      ),
    ),
    if (failure != null) ...[
      const SizedBox(height: AppSpacing.lg),
      _Problem(message: _failureMessage(failure)),
    ],
    const SizedBox(height: AppSpacing.xl),
    FilledButton(
      key: const ValueKey('restore-confirm'),
      onPressed: () => controller.prepare(widget.backup),
      child: Text(failure == null ? 'Restore this backup' : 'Try again'),
    ),
    const SizedBox(height: AppSpacing.sm),
    TextButton(
      key: const ValueKey('restore-leave'),
      onPressed: () => Navigator.of(context).pop(),
      child: const Text('Keep my current data'),
    ),
  ];

  List<Widget> _preparing() => const [
    _Heading(
      icon: Symbols.hourglass_top_rounded,
      title: 'Checking the backup…',
      message: 'Keep LatentSpace open. Nothing has changed yet.',
    ),
    LinearProgressIndicator(semanticsLabel: 'Checking the backup'),
  ];

  List<Widget> _ready(
    RestoreController controller, {
    required bool cancelFailed,
  }) => [
    _Heading(
      icon: Symbols.check_circle_rounded,
      title: 'Ready to restore',
      message: _canCloseApp
          ? 'Close LatentSpace and open it again. Your data is replaced while '
                'it starts.'
          : 'Quit LatentSpace completely and open it again. Your data is '
                'replaced while it starts.',
    ),
    if (cancelFailed) ...[
      const _Problem(
        message:
            'The restore could not be cancelled. It still happens at the next '
            'start. Try again.',
      ),
      const SizedBox(height: AppSpacing.xl),
    ],
    if (_canCloseApp) ...[
      FilledButton(
        key: const ValueKey('restore-close-app'),
        onPressed: SystemNavigator.pop,
        child: const Text('Close LatentSpace'),
      ),
      const SizedBox(height: AppSpacing.sm),
    ],
    TextButton(
      key: const ValueKey('restore-cancel'),
      onPressed: controller.cancel,
      child: const Text('Cancel restore'),
    ),
  ];

  static String _failureMessage(RestoreFailure failure) => switch (failure) {
    RestoreFailure.assistantBusy =>
      'The assistant is still working. Wait until it is done or stop it, then '
          'try again.',
    RestoreFailure.unusable =>
      'This backup is damaged and cannot be restored. Your data was not '
          'changed.',
    RestoreFailure.newerVersion =>
      'A newer version of LatentSpace made this backup. Update the app first. '
          'Your data was not changed.',
    RestoreFailure.failed =>
      'The backup could not be prepared. Check that there is free space, then '
          'try again. Your data was not changed.',
  };
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIconBadge(icon: icon),
            const SizedBox(height: AppSpacing.lg),
            Text(title, style: theme.textTheme.headlineSmall),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text, this.isLast = false});

  final IconData icon;
  final String text;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppSizes.iconMd, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = AppStatusColors.of(context).danger;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.error_rounded, size: AppSizes.iconMd, color: color),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
