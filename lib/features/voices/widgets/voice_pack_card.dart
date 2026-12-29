import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/services/service_providers.dart';
import '../../../core/speech/voice_pack.dart';
import '../../../core/speech/voice_pack_service.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../../../shared/widgets/app_surface.dart';
import 'voice_tile.dart';

String _megabytes(int bytes) => '${(bytes / 1000000).round()} MB';

/// A pack with its download and its voices.
class VoicePackCard extends ConsumerWidget {
  const VoicePackCard({
    super.key,
    required this.pack,
    required this.state,
    required this.chosen,
    required this.onChoose,
  });

  final VoicePack pack;
  final VoicePackState state;
  final VoiceChoice? chosen;
  final ValueChanged<VoiceChoice?> onChoose;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } on VoicePackException catch (error) {
      debugPrint('$error');
      if (!context.mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('That did not work. Nothing was changed.'),
        ),
      );
    }
  }

  Future<void> _confirmRemoval(BuildContext context, WidgetRef ref) async {
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${pack.name}?'),
        content: Text(
          'This frees ${_megabytes(pack.sizeBytes)}. You can download it '
          'again at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (isConfirmed != true || !context.mounted) return;
    await _run(context, () async {
      await ref.read(voicePackServiceProvider).remove(pack);
      if (chosen?.pack == pack) onChoose(null);
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final service = ref.read(voicePackServiceProvider);
    final isInstalled = state.status == VoicePackStatus.installed;
    final isLoading =
        state.status == VoicePackStatus.waiting ||
        state.status == VoicePackStatus.downloading;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(pack.name, style: theme.textTheme.titleMedium),
              ),
              if (isInstalled)
                IconButton(
                  tooltip: 'Delete ${pack.name}',
                  onPressed: () => _confirmRemoval(context, ref),
                  icon: const AppRoundedIcon(
                    Symbols.delete_rounded,
                    filled: true,
                  ),
                )
              else if (isLoading)
                IconButton(
                  tooltip: 'Cancel the download',
                  onPressed: () => _run(context, () => service.remove(pack)),
                  icon: const Icon(Symbols.close_rounded),
                ),
            ],
          ),
          Text(pack.description, style: muted),
          if (isLoading) ...[
            const SizedBox(height: AppSpacing.sm),
            LinearProgressIndicator(
              value: state.downloadedBytes == 0
                  ? null
                  : state.downloadedBytes / pack.sizeBytes,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              semanticsLabel: 'Downloading ${pack.name}',
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              state.status == VoicePackStatus.waiting
                  ? 'Waiting for the connection'
                  : state.downloadedBytes >= pack.sizeBytes
                  ? 'Checking the download'
                  : '${_megabytes(state.downloadedBytes)} of '
                        '${_megabytes(pack.sizeBytes)}',
              style: muted,
            ),
          ] else if (!isInstalled) ...[
            if (state.problem case final problem?) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                switch (problem) {
                  VoicePackProblem.storage =>
                    'There is not enough free space on this device.',
                  VoicePackProblem.damaged =>
                    'The download was damaged, so it was deleted.',
                  VoicePackProblem.download => 'The download did not work.',
                },
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            FilledButton.tonalIcon(
              onPressed: () => _run(context, () => service.download(pack)),
              icon: const Icon(Symbols.download_rounded),
              label: Text(
                state.problem == null
                    ? 'Download, ${_megabytes(pack.sizeBytes)}'
                    : 'Try again',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          for (final voice in pack.voices)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: VoiceTile(
                voice: voice,
                isChosen:
                    isInstalled &&
                    chosen?.pack == pack &&
                    chosen?.voice == voice,
                onChoose: isInstalled
                    ? () => onChoose((pack: pack, voice: voice))
                    : null,
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Text(pack.credit, style: muted),
        ],
      ),
    );
  }
}
