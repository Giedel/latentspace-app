import '../../../core/ai/agent/agent_status.dart';

/// User-facing permission presets mapped onto the existing runtime modes.
///
/// The labels are only the user-facing vocabulary. Each preset persists the
/// already-implemented `PermissionPromptMode` value, so choosing a preset never
/// changes how tools are executed or how safety checks are applied.
enum PermissionPreset {
  askEveryTime(
    label: 'Ask every time',
    shortLabel: 'Every time',
    mode: PermissionPromptMode.askEveryTime,
    description: 'Always ask',
  ),
  askBeforeSensitive(
    label: 'Ask before sensitive operations',
    shortLabel: 'Sensitive only',
    mode: PermissionPromptMode.askDestructive,
    description: 'Risky actions only',
  ),
  auto(
    label: 'Auto',
    shortLabel: 'Auto',
    mode: PermissionPromptMode.neverAsk,
    description: 'Safe run automatically',
  );

  const PermissionPreset({
    required this.label,
    required this.shortLabel,
    required this.mode,
    required this.description,
  });

  /// The user-facing preset name shown in the picker.
  final String label;

  /// A shortened name for the fixed-width trigger.
  final String shortLabel;

  /// The persisted runtime mode this preset maps to.
  final String mode;

  /// What the preset does, kept short for the popover subtext.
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
