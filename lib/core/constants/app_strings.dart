/// Central user-facing strings for the shell, dashboard, and settings UI.
///
/// Keeping these in one place prevents navigation labels and common actions
/// from drifting apart across files.
abstract final class AppStrings {
  // Navigation destinations.
  static const String navHome = 'Home';
  static const String navCalendar = 'Calendar';
  static const String navNotes = 'Notes';
  static const String navFinances = 'Finances';
  static const String navAssistant = 'Assistant';
  static const String navSettings = 'Settings';

  // Dashboard.
  static const String greetingMorning = 'Good morning';
  static const String greetingAfternoon = 'Good afternoon';
  static const String greetingEvening = 'Good evening';
  static const String attentionTitle = 'Needs attention';
  static const String attentionEmpty = 'All clear';
  static const String newChat = 'New chat';
  static const String openChat = 'Open chat';
  static const String recentChatsTitle = 'Chats';
  static const String recentChatsEmptyTitle = 'No chats yet';
  static const String recentChatsEmptyMessage = 'Start a chat to see it here.';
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
  static const String voiceCommandsTitle = 'Send spoken messages at once';
  static const String voiceCommandsSubtitle =
      'Without checking the text first. The assistant still asks for '
      'permission as set below.';
  static const String manualInputTitle = 'Show manual input buttons';
  static const String manualInputSubtitle =
      'Show quick-add and + buttons on Home, Calendar, Notes, and Finances.';
  static const String permissionsSection = 'Permissions';
  static const String permissionPresetLabel = 'Permission preset';
  static const String dataSection = 'Data';
  static const String yourDataTitle = 'Your data';
  static const String yourDataSubtitle =
      'Back up what you keep here, or restore deleted items';
  static const String trashTitle = 'Trash';
  static const String aboutSection = 'About';
  static const String aboutRowTitle = 'About LatentSpace';
  static const String termsRowTitle = 'Terms and Conditions';
  static const String termsAcceptCheckbox =
      'I have read and agree to the Terms and Conditions.';
  static const String termsAcceptButton = 'Accept and continue';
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
  static const String taskHistory = 'Assistant activity';
  static const String aboutDescription =
      'LatentSpace runs its AI models locally on your device. Core features are '
      'designed to work offline, with your data under your control.';

  // Assistant action.
  static const String assistantTooltip = 'Open chat';
  static const String assistantEntryHint = 'Ask LatentSpace anything…';
}
