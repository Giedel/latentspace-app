/// Central user-facing strings for the shell, dashboard, and settings UI.
///
/// Keeping these in one place prevents navigation labels and common actions
/// from drifting apart across files.
abstract final class AppStrings {
  // Navigation destinations.
  static const String navHome = 'Home';
  static const String navHistory = 'History';
  static const String navAssistant = 'Assistant';
  static const String navSettings = 'Settings';

  // Dashboard.
  static const String greetingMorning = 'Good morning';
  static const String greetingAfternoon = 'Good afternoon';
  static const String greetingEvening = 'Good evening';
  static const String dashboardWelcome = 'Your on-device agent is ready to help.';
  static const String startAgentTask = 'Start Agent Task';
  static const String aiRuntimeTitle = 'Local AI runtime';
  static const String aiRuntimeDescription =
      'Manage local models and test on-device inference.';
  static const String openAiRuntimeTest = 'AI Runtime Test';
  static const String recentTasksTitle = 'Recent tasks';
  static const String recentTasksEmptyTitle = 'No finished tasks yet';
  static const String recentTasksEmptyMessage =
      'Start an agent task to see it here.';
  static const String recentTasksUnavailable =
      'Recent tasks are unavailable right now.';
  static const String viewAllHistory = 'View all history';

  // Settings.
  static const String appearanceSection = 'Appearance';
  static const String toolsSection = 'Tools';
  static const String aboutSection = 'About';
  static const String themeModeLabel = 'Theme mode';
  static const String themeSystem = 'System';
  static const String themeLight = 'Light';
  static const String themeDark = 'Dark';
  static const String textSizeLabel = 'Text size';
  static const String taskHistory = 'Task History';
  static const String aiRuntimeTest = 'AI Runtime Test';
  static const String aboutDescription =
      'LatentSpace runs its AI models locally on your device. Core features are '
      'designed to work offline, with your data under your control.';

  // Assistant action.
  static const String assistantTooltip = 'Open assistant';
}
