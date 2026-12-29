import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/speech/voice_pack.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../providers/voice_providers.dart';

/// One voice with its recording. [onChoose] is null until it is installed.
class VoiceTile extends ConsumerWidget {
  const VoiceTile({
    super.key,
    required this.voice,
    required this.isChosen,
    required this.onChoose,
  });

  final NaturalVoice voice;
  final bool isChosen;
  final VoidCallback? onChoose;

  Future<void> _play(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final isPlayed = await ref.read(voiceSampleProvider.notifier).toggle(voice);
    if (isPlayed || !context.mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('The sample could not be played.')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isPlaying = ref.watch(voiceSampleProvider) == voice.sample;
    return Row(
      children: [
        IconButton.filledTonal(
          tooltip: isPlaying ? 'Stop ${voice.name}' : 'Listen to ${voice.name}',
          onPressed: () => _play(context, ref),
          icon: AppRoundedIcon(
            isPlaying ? Symbols.stop_rounded : Symbols.play_arrow_rounded,
            filled: true,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Semantics(
            button: onChoose != null,
            selected: isChosen,
            child: InkWell(
              onTap: onChoose,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: Row(
                  children: [
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      flex: 2,
                      child: Text(
                        voice.name,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: _Waveform(voice: voice, isPlaying: isPlaying),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    SizedBox.square(
                      dimension: AppSizes.iconMd,
                      child: onChoose == null
                          ? null
                          : AppRoundedIcon(
                              isChosen
                                  ? Symbols.check_circle_rounded
                                  : Symbols.radio_button_unchecked_rounded,
                              size: AppSizes.iconMd,
                              filled: isChosen,
                              color: isChosen
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The course of the recording. Fills while it plays.
class _Waveform extends StatelessWidget {
  const _Waveform({required this.voice, required this.isPlaying});

  final NaturalVoice voice;
  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isStill = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: AppSpacing.xxl,
        child: TweenAnimationBuilder<double>(
          // A new key starts it again from the left.
          key: ValueKey(isPlaying),
          tween: Tween(begin: 0, end: isPlaying ? 1 : 0),
          duration: isPlaying && !isStill ? voice.sampleLength : Duration.zero,
          builder: (context, played, _) => CustomPaint(
            size: Size.infinite,
            painter: _WaveformPainter(
              loudness: voice.loudness,
              played: played,
              color: colors.outlineVariant,
              playedColor: colors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter({
    required this.loudness,
    required this.played,
    required this.color,
    required this.playedColor,
  });

  final List<int> loudness;
  final double played;
  final Color color;
  final Color playedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / loudness.length;
    final paint = Paint()
      ..strokeWidth = step * 0.6
      ..strokeCap = StrokeCap.round;
    for (final (index, value) in loudness.indexed) {
      final x = step * (index + 0.5);
      final half = (size.height - step) * value / 200;
      paint.color = index < played * loudness.length ? playedColor : color;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.played != played ||
      old.color != color ||
      old.playedColor != playedColor;
}
