import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../home/pages/home_page.dart';
import '../../planner/pages/planner_page.dart';
import '../../library/pages/library_page.dart';
import '../../finances/pages/finances_page.dart';
import '../../settings/pages/settings_page.dart';
import '../../agent/pages/agent_task_page.dart';
import '../controllers/shell_navigation_controller.dart';
import '../models/shell_destination.dart';
import '../widgets/floating_navigation_bar.dart';
import '../widgets/app_navigation_rail.dart';
import '../widgets/assistant_trigger.dart';

/// Responsive application shell: bottom navigation bar with floating assistant.
///
/// Home, Planner, Library, and Finances are embedded tabs preserved by an
/// [IndexedStack]. The Assistant opens as a global floating overlay above the
/// current page. Settings is accessible through the app bar menu.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(shellNavigationControllerProvider);
    final controller = ref.read(shellNavigationControllerProvider.notifier);
    final isWide = MediaQuery.sizeOf(context).width >= AppBreakpoints.medium;

    void onSelected(ShellDestination destination) {
      controller.selectTab(destination);
    }

    void openSettings() {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
      );
    }

    final content = IndexedStack(
      index: current.embeddedIndex,
      children: const [
        HomePage(),
        PlannerPage(),
        LibraryPage(),
        FinancesPage(),
      ],
    );

    return Scaffold(
      appBar: _AppBar(
        title: current.appBarTitle,
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: openSettings,
            icon: const Icon(Icons.settings),
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                AppNavigationRail(
                  current: current,
                  onSelected: onSelected,
                  onAssistant: () => onSelected(ShellDestination.assistant),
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
            )
          : content,
      floatingActionButton: AssistantTrigger(
        onTap: () => onSelected(ShellDestination.assistant),
        collapsed: true, // TODO: bind to overlay state
        onExpanded: () {},
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: FloatingNavigationBar(
        current: current,
        onSelected: onSelected,
        onAssistant: () => onSelected(ShellDestination.assistant),
      ),
    );
  }
}

class _AppBar extends StatelessWidget implements PreferredSizeWidget {
  _AppBar({
    required this.title,
    required this.actions,
    super.key,
  });

  final String title;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: Text(title),
      actions: actions,
    );
  }
}
