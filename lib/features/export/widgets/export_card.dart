import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../providers/export_providers.dart';

/// Exports everything as one JSON file, after asking what to include.
class ExportCard extends ConsumerWidget {
  const ExportCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isRunning =
        ref.watch(exportControllerProvider) == ExportStatus.running;
    ref.listen(exportControllerProvider, (_, next) {
      final message = switch (next) {
        ExportStatus.saved => 'Export saved',
        ExportStatus.failed =>
          'The export could not be saved. Your data was not changed.',
        _ => null,
      };
      if (message == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    });

    return AppSurface(
      key: const ValueKey('export-data'),
      tone: AppSurfaceTone.plain,
      border: true,
      onTap: isRunning ? null : () => _start(context, ref),
      child: Row(
        children: [
          const AppIconBadge(icon: Symbols.ios_share_rounded),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Export', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  isRunning
                      ? 'Exporting…'
                      : 'Save your data as a JSON file for other apps',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (isRunning)
            const SizedBox.square(
              dimension: AppSizes.iconMd,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(
              Symbols.chevron_right_rounded,
              size: AppSizes.iconMd,
              color: theme.colorScheme.onSurfaceVariant,
            ),
        ],
      ),
    );
  }

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final includePrivate = await showDialog<bool>(
      context: context,
      builder: (_) => const _ExportDialog(),
    );
    if (includePrivate == null) return;
    await ref
        .read(exportControllerProvider.notifier)
        .run(includePrivateMemories: includePrivate);
  }
}

/// Returns whether to include private memories, or null when cancelled.
class _ExportDialog extends StatefulWidget {
  const _ExportDialog();

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  bool _includePrivate = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Export your data?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'The file holds your notes, plans, finances and memories. It is '
            'not encrypted: anyone who can open it can read it. It cannot be '
            'imported again; use a backup for that.',
          ),
          const SizedBox(height: AppSpacing.md),
          SwitchListTile(
            key: const ValueKey('export-private'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Include private memories'),
            value: _includePrivate,
            onChanged: (value) => setState(() => _includePrivate = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('export-confirm'),
          onPressed: () => Navigator.of(context).pop(_includePrivate),
          child: const Text('Choose where to save'),
        ),
      ],
    );
  }
}
