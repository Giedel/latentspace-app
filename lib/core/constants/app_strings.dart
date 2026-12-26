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
      'A personal assistant for everyday life.';
  static const String todaysFocusTitle = 'Today\'s Focus';
  static const String todaysFocusEmptyTitle = 'Nothing needs your attention';
  static const String todaysFocusEmptyMessage =
      'Failed or interrupted agent tasks appear here. Scheduled tasks and '
      'reminders will join them once Planner is available.';
  static const String todaysFocusUnavailable =
      'Today\'s Focus is unavailable right now.';
  static const String startAgentTask = 'Start Agent Task';
  static const String newChat = 'New chat';
  static const String openChat = 'Open chat';
  static const String recentChatsTitle = 'Recent chats';
  static const String recentChatsEmptyTitle = 'No chats yet';
  static const String recentChatsEmptyMessage = 'Start a chat to see it here.';
  static const String assistantModelTitle = 'Your assistant';
  static const String assistantModelChecking = 'Getting your assistant ready';
  static const String assistantModelNeedsSetup = 'Set up your assistant';
  static const String assistantModelDownloading = 'Downloading your assistant';
  static const String assistantModelLoading = 'Loading your assistant';
  static const String assistantModelReady = 'Your assistant is ready';
  static const String assistantModelFailed = 'Assistant setup needs attention';
  static const String assistantModelCheckingDescription =
      'Checking your device…';
  static const String assistantModelNeedsSetupDescription =
      'Choose a model to start chatting.';
  static const String assistantModelDownloadingDescription =
      'Your on-device model is downloading.';
  static const String assistantModelLoadingDescription =
      'Your assistant is loading in the background.';
  static const String assistantModelReadyDescription =
      'Ready for a conversation.';
  static const String assistantModelFailedDescription =
      'Tap to retry setup or open troubleshooting.';
  static const String assistantModelSettingsTitle = 'Assistant model';
  static const String troubleshootingSection = 'Troubleshooting';
  static const String advancedAiDiagnostics = 'Advanced AI diagnostics';
  static const String modelSetupTitle = 'Set up your assistant';
  static const String modelSetupIntro =
      'Choose an on-device model. Your conversations stay on this device.';
  static const String modelSetupStorageNote =
      'This download is about 2.5 GB and needs additional free space to verify safely.';
  static const String downloadModel = 'Download model';
  static const String retryDownload = 'Retry download';
  static const String cancelDownload = 'Cancel download';
  static const String openTroubleshooting = 'Open troubleshooting';
  static const String aiRuntimeTitle = 'Advanced AI diagnostics';
  static const String aiRuntimeDescription =
      'Import models and inspect local inference for troubleshooting.';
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
  static const String permissionPresetLabel = 'Permission preset';
  static const String aboutSection = 'About';
  static const String aboutRowTitle = 'About LatentSpace';
  static const String settingsSearchHint = 'Search settings';
  static const String settingsSearchClear = 'Clear search';
  static const String settingsSearchEmptyTitle = 'No settings found';
  static const String settingsSearchEmptyMessage =
      'Try a different word, or clear the search to see every setting.';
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
