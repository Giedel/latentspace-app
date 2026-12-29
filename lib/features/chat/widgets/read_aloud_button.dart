import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../controllers/read_aloud_controller.dart';

/// Reads one answer aloud, or stops reading it.
///
/// Takes no space on a device without an offline voice.
class ReadAloudButton extends ConsumerWidget {
  const ReadAloudButton({
    super.key,
    required this.messageId,
    required this.text,
  });

  final String messageId;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(canReadAloudProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = ref.watch(readAloudControllerProvider);
    final isReading = state.readingId == messageId;

    return Row(
      children: [
        // The icon, not its touch area, lines up with the text.
        Transform.translate(
          offset: const Offset(
            (AppSizes.iconSm - kMinInteractiveDimension) / 2,
            0,
          ),
          child: IconButton(
            tooltip: isReading ? 'Stop reading' : 'Read aloud',
            iconSize: AppSizes.iconSm,
            color: isReading ? colors.primary : colors.onSurfaceVariant,
            icon: Icon(
              isReading
                  ? Symbols.stop_circle_rounded
                  : Symbols.volume_up_rounded,
            ),
            onPressed: () => unawaited(
              ref
                  .read(readAloudControllerProvider.notifier)
                  .toggle(messageId, text),
            ),
          ),
        ),
        if (state.failedId == messageId)
          Expanded(
            child: Text(
              'This answer could not be read aloud.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
      ],
    );
  }
}
