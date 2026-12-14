/// Central user-facing strings for the shell, dashboard, and settings UI.
///
/// Keeping these in one place prevents navigation labels and common actions
/// from drifting apart across files.
abstract final class AppStrings {
  // Navigation destinations.
  static const String navHome = 'Home';
  static const String navPlanner = 'Planner';
  static const String navLibrary = 'Library';
  static const String navFinances = 'Finances';
  static const String navAssistant = 'Assistant';
  static const String navSettings = 'Settings';

  // Dashboard.
  static const String greetingMorning = 'Good morning';
  static const String greetingAfternoon = 'Good afternoon';
  static const String greetingEvening = 'Good evening';
  static const String dashboardWelcome =
      'Your on-device agent is ready to help.';
  static const String todaysFocusTitle = 'Today\'s Focus';
  static const String workspaceOverviewTitle = 'Workspace overview';
  static const String startAgentTask = 'Start Agent Task';
  static const String newChat = 'New chat';
  static const String openChat = 'Open chat';
  static const String recentChatsTitle = 'Recent chats';
  static const String recentChatsEmptyTitle = 'No chats yet';
  static const String recentChatsEmptyMessage = 'Start a chat to see it here.';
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
  static const String permissionsSection = 'Permissions';
  static const String permissionPromptModeLabel = 'Tool permission prompts';
  static const String permissionAskEveryTime = 'Ask every time';
  static const String permissionAskDestructive =
      'Ask only for destructive actions';
  static const String permissionNeverAsk = 'Never ask';
  static const String permissionAskEveryTimeDescription =
      'Every tool action asks for approval.';
  static const String permissionAskDestructiveDescription =
      'Safe actions run automatically; destructive actions ask first.';
  static const String permissionNeverAskDescription =
      'Safe actions run automatically. Sensitive or external actions are '
      'blocked, not prompted.';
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
  static const String assistantTooltip = 'Open chat';
  static const String assistantEntryHint = 'Ask LatentSpace anything…';
}
