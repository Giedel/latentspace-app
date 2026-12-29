import 'dart:math' as math;

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../../chat/controllers/voice_conversation_controller.dart';

/// The assistant during a voice conversation: calm while it listens, turning
/// while it thinks, and moving with its voice.
///
/// It stands still when the device asks for reduced motion.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({
    super.key,
    required this.phase,
    required this.isMuted,
    this.onTap,
  });

  final VoiceConversationPhase phase;
  final bool isMuted;

  /// Interrupts the assistant. Null when there is nothing to interrupt.
  final VoidCallback? onTap;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<VoiceOrb>
    with SingleTickerProviderStateMixin {
  static const _size = 208.0;
  static const _coreSize = 132.0;

  late final _motion = AnimationController(
    vsync: this,
    duration: AppMotion.pulse * 4,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(VoiceOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    final isStill =
        MediaQuery.disableAnimationsOf(context) ||
        widget.phase == VoiceConversationPhase.ended;
    if (isStill) {
      _motion.value = 0;
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  /// How far the rings stand out, from 0 to 1.
  double _reach(double turn) {
    final wave = 2 * math.pi * turn;
    return switch (widget.phase) {
      // Two uneven waves look like a voice.
      VoiceConversationPhase.speaking =>
        0.55 + 0.25 * math.sin(wave * 5) + 0.2 * math.sin(wave * 8),
      VoiceConversationPhase.listening when !widget.isMuted =>
        0.4 + 0.25 * math.sin(wave * 2),
      VoiceConversationPhase.thinking => 0.25,
      _ => 0.1,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isQuiet =
        widget.isMuted || widget.phase == VoiceConversationPhase.ended;
    final core = isQuiet
        ? [colors.outline, colors.outlineVariant]
        : [colors.primary, colors.tertiary];

    return Semantics(
      button: widget.onTap != null,
      label: widget.onTap == null ? 'Assistant' : 'Interrupt',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: SizedBox.square(
          dimension: _size,
          child: AnimatedBuilder(
            animation: _motion,
            builder: (context, icon) {
              final reach = _reach(_motion.value).clamp(0.0, 1.0);
              return Stack(
                alignment: Alignment.center,
                children: [
                  for (final (share, alpha) in const [(1.0, 0.08), (0.5, 0.16)])
                    Container(
                      width: _coreSize + (_size - _coreSize) * reach * share,
                      height: _coreSize + (_size - _coreSize) * reach * share,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: core.first.withValues(alpha: alpha),
                      ),
                    ),
                  Container(
                    width: _coreSize,
                    height: _coreSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: core,
                        transform: GradientRotation(
                          widget.phase == VoiceConversationPhase.thinking
                              ? 4 * math.pi * _motion.value
                              : 0,
                        ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: core.first.withValues(alpha: 0.35),
                          blurRadius: AppSpacing.xxl,
                        ),
                      ],
                    ),
                    child: icon,
                  ),
                ],
              );
            },
            child: Center(
              child: AppRoundedIcon(
                widget.isMuted
                    ? Symbols.mic_off_rounded
                    : Symbols.auto_awesome_rounded,
                filled: true,
                size: AppSpacing.huge,
                color: colors.onPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
