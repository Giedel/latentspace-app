import 'package:material_ui/material_ui.dart';

/// Reusable overlay manager that supports system-wide popups and toast prompts.
class OverlayManager {
  OverlayManager._();

  /// Shows a tool permission prompt overlay toast.
  static void showToolPermissionPrompt(
    BuildContext context, {
    required String actionDescription,
    required VoidCallback onAllow,
    required VoidCallback onDeny,
  }) {
    final overlay = Overlay.of(context);
    late OverlayEntry entry;

    entry = OverlayEntry(
      builder: (context) => Positioned(
        bottom: 90,
        left: 20,
        right: 20,
        child: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Permission Request',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(actionDescription),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () {
                        entry.remove();
                        onDeny();
                      },
                      child: const Text('Deny'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        entry.remove();
                        onAllow();
                      },
                      child: const Text('Allow'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
  }
}
