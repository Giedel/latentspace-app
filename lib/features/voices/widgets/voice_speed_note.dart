import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../../../shared/widgets/app_surface.dart';
import '../providers/voice_providers.dart';

/// Tells the user when the chosen voice is too slow for conversations here.
///
/// Takes no space when it is fast enough.
class VoiceSpeedNote extends ConsumerWidget {
  const VoiceSpeedNote({super.key, required this.name});

  /// The name of the chosen voice.
  final String name;

  Future<void> _useAnyway(
    BuildContext context,
    WidgetRef ref,
    bool isEnabled,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(slowVoiceControllerProvider.notifier)
          .setEnabled(isEnabled);
    } catch (error) {
      debugPrint('The choice could not be saved: $error');
      if (!context.mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Your choice could not be saved. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usesAnyway = ref.watch(slowVoiceControllerProvider).value ?? false;
    return switch (ref.watch(voiceKeepsUpProvider)) {
      AsyncValue(isLoading: true) => _Note(
        title: 'Checking how fast $name is here',
        message: 'This takes a few seconds, and only once.',
      ),
      AsyncValue(hasError: true) => _Note(
        title: 'The speed could not be checked',
        message: 'Conversations will use $name.',
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => ref.invalidate(voiceKeepsUpProvider),
            child: const Text('Try again'),
          ),
        ),
      ),
      AsyncValue(value: false) => _Note(
        title: '$name is slow on this device',
        message: usesAnyway
            ? 'Expect a pause before each sentence.'
            : 'Conversations use your phone’s voice, so that answers start '
                  'sooner.',
        child: MergeSemantics(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Use $name anyway',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Switch(
                value: usesAnyway,
                onChanged: (isEnabled) => _useAnyway(context, ref, isEnabled),
              ),
            ],
          ),
        ),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.title, required this.message, this.child});

  final String title;
  final String message;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppSurface(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppRoundedIcon(Symbols.speed_rounded, color: colors.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  ?child,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
