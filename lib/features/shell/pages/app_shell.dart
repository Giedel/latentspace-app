import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../agent/pages/agent_task_page.dart';
import '../../history/pages/task_history_page.dart';
import '../../home/pages/home_page.dart';
import '../../settings/pages/settings_page.dart';
import '../controllers/shell_navigation_controller.dart';
import '../models/shell_destination.dart';
import '../widgets/app_navigation_bar.dart';
import '../widgets/app_navigation_rail.dart';
import '../widgets/assistant_action_button.dart';

/// Responsive application shell: bottom bar on phones, rail on tablets.
///
/// Home and Settings are embedded tabs preserved by an [IndexedStack]. History
/// and the Assistant open their existing full-screen pages as pushed routes so
/// their Scaffolds and the Phase C3 session lifecycle stay unchanged.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(shellNavigationControllerProvider);
    final controller = ref.read(shellNavigationControllerProvider.notifier);
    final isWide = MediaQuery.sizeOf(context).width >= AppBreakpoints.medium;

    void openAssistant() {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AgentTaskPage()),
      );
    }

    void openHistory() {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const TaskHistoryPage()),
      );
    }

    void onSelected(ShellDestination destination) {
      switch (destination) {
        case ShellDestination.history:
          openHistory();
        case ShellDestination.assistant:
          openAssistant();
        case ShellDestination.home:
        case ShellDestination.settings:
          controller.selectTab(destination);
      }
    }

    final content = IndexedStack(
      index: current.embeddedIndex,
      children: const [HomePage(), SettingsPage()],
    );

    if (isWide) {
      return Scaffold(
        appBar: AppBar(title: Text(current.appBarTitle)),
        body: Row(
          children: [
            AppNavigationRail(
              current: current,
              onSelected: onSelected,
              onAssistant: openAssistant,
            ),
            const VerticalDivider(width: AppSizes.hairline),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.maxContentWidth,
                  ),
                  child: content,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(current.appBarTitle)),
      body: content,
      floatingActionButton: AssistantActionButton(onPressed: openAssistant),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: AppNavigationBar(
        current: current,
        onSelected: onSelected,
      ),
    );
  }
}
