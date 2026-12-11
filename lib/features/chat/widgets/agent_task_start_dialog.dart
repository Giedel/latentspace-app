import 'package:material_ui/material_ui.dart';

/// Confirms starting an Agent Task for [text].
///
/// Returns the selected filesystem access value, or `null` when cancelled.
/// The agent still follows the existing permission mode for every tool call.
Future<bool?> showAgentTaskStartDialog(BuildContext context, String text) {
  var enableFilesystem = false;

  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Start Agent Task'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Allow workspace file access'),
              subtitle: const Text(
                'Lets this task read and change files in the development '
                'workspace. Destructive actions still follow your permission '
                'mode.',
              ),
              value: enableFilesystem,
              onChanged: (value) =>
                  setDialogState(() => enableFilesystem = value),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(enableFilesystem),
            child: const Text('Start'),
          ),
        ],
      ),
    ),
  );
}
