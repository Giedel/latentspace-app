import 'package:material_ui/material_ui.dart';

/// Asks before closing would drop text the user typed.
///
/// [keyPrefix] names the buttons, as in `note-discard-confirm`.
Future<bool> confirmDiscard(
  BuildContext context, {
  required String keyPrefix,
}) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Discard your changes?'),
      content: const Text('What you typed has not been saved.'),
      actions: [
        TextButton(
          key: ValueKey('$keyPrefix-discard-confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Discard'),
        ),
        FilledButton(
          key: ValueKey('$keyPrefix-discard-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Keep editing'),
        ),
      ],
    ),
  );
  return discard ?? false;
}
