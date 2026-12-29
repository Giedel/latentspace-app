import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/speech/voice_pack.dart';
import '../../../core/speech/voice_pack_service.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/load_error.dart';
import '../providers/voice_providers.dart';
import '../widgets/voice_pack_card.dart';
import '../widgets/voice_speed_note.dart';

/// Lets the user hear, download and choose the voice of the assistant.
class AssistantVoicePage extends ConsumerWidget {
  const AssistantVoicePage({super.key});

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    VoiceChoice? choice,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(assistantVoiceProvider.notifier).choose(choice);
    } catch (error) {
      debugPrint('The voice could not be saved: $error');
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
    final theme = Theme.of(context);
    final packs = ref.watch(voicePackStatesProvider);
    final voice = ref.watch(assistantVoiceProvider);
    final chosen = ref.watch(activeVoiceProvider);
    final page = switch ((packs, voice)) {
      (AsyncValue(hasError: true), _) ||
      (_, AsyncValue(hasError: true)) => LoadError(
        title: 'The voices are unavailable',
        message:
            'Something went wrong while looking for your voices. Nothing '
            'was changed.',
        onRetry: () {
          ref.invalidate(voicePackStatesProvider);
          ref.invalidate(assistantVoiceProvider);
        },
      ),
      (AsyncValue(value: final states?), AsyncValue(hasValue: true)) => _voices(
        context,
        ref,
        theme,
        states,
        chosen,
      ),
      _ => const Padding(
        padding: EdgeInsets.all(AppSpacing.xl),
        child: AppSkeleton(
          label: 'Loading voices',
          child: Column(
            children: [
              SkeletonTile(leading: true),
              SizedBox(height: AppSpacing.md),
              SkeletonTile(leading: true),
            ],
          ),
        ),
      ),
    };
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.assistantVoiceTitle)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSizes.maxContentWidth),
          child: page,
        ),
      ),
    );
  }

  Widget _voices(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    Map<String, VoicePackState> states,
    VoiceChoice? chosen,
  ) {
    final colors = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxxl,
      ),
      children: [
        Text(
          'Listen first, then download the voices you like. They speak '
          'English, and work without the internet.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (chosen != null) VoiceSpeedNote(name: chosen.voice.name),
        AppSurface(
          onTap: () => _choose(context, ref, null),
          selected: chosen == null,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your phone’s voice',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      'No download. Speaks your phone’s language.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              AppRoundedIcon(
                chosen == null
                    ? Symbols.check_circle_rounded
                    : Symbols.radio_button_unchecked_rounded,
                filled: chosen == null,
                color: chosen == null
                    ? colors.primary
                    : colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
        for (final pack in voicePacks) ...[
          const SizedBox(height: AppSpacing.md),
          VoicePackCard(
            key: ValueKey(pack.file),
            pack: pack,
            state: states[pack.file] ?? VoicePackState.absent,
            chosen: chosen,
            onChoose: (choice) => _choose(context, ref, choice),
          ),
        ],
      ],
    );
  }
}
