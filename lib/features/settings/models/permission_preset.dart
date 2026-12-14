import '../../../core/ai/agent/agent_status.dart';

/// User-facing permission presets mapped onto the existing runtime modes.
///
/// The labels are only the user-facing vocabulary. Each preset persists the
/// already-implemented `PermissionPromptMode` value, so choosing a preset never
/// changes how tools are executed or how safety checks are applied.
enum PermissionPreset {
  askEveryTime(
    label: 'Ask every time',
    mode: PermissionPromptMode.askEveryTime,
    description: 'Every tool action asks for your approval before it runs.',
  ),
  askBeforeSensitive(
    label: 'Ask before sensitive operations',
    mode: PermissionPromptMode.askDestructive,
    description:
        'Safe actions run automatically. Destructive, sensitive, and '
        'external actions always ask first.',
  ),
  auto(
    label: 'Auto',
    mode: PermissionPromptMode.neverAsk,
    description:
        'Safe actions run automatically and destructive actions run only '
        'within the task scope you approved. Sensitive and external actions '
        'stay blocked.',
  );

  const PermissionPreset({
    required this.label,
    required this.mode,
    required this.description,
  });

  /// The user-facing preset name.
  final String label;

  /// The persisted runtime mode this preset maps to.
  final String mode;

  /// What the preset actually does at runtime.
  final String description;

  /// Resolves a persisted runtime mode to its preset.
  ///
  /// Unknown values fall back to the runtime default (`ask_destructive`),
  /// matching `SettingsRepository.getPermissionPromptMode`.
  static PermissionPreset fromMode(String mode) {
    return switch (mode) {
      PermissionPromptMode.askEveryTime => askEveryTime,
      PermissionPromptMode.neverAsk => auto,
      _ => askBeforeSensitive,
    };
  }
}
