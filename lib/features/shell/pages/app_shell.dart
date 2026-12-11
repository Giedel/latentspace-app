import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../finances/pages/finances_page.dart';
import '../../home/pages/home_page.dart';
import '../../library/pages/library_page.dart';
import '../../planner/pages/planner_page.dart';
import '../../settings/pages/settings_page.dart';
import '../controllers/assistant_overlay_controller.dart';
import '../controllers/shell_navigation_controller.dart';
import '../models/shell_destination.dart';
import '../widgets/app_navigation_rail.dart';
import '../widgets/draggable_chat_sheet.dart';
import '../widgets/floating_navigation_bar.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Responsive application shell.
///
/// Compact layouts use a floating bottom navigation bar; wide layouts use a
/// navigation rail. Only one navigation is ever visible. The assistant is a
/// global overlay mounted above the shell, not a navigation destination.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(shellNavigationControllerProvider);
    final controller = ref.read(shellNavigationControllerProvider.notifier);
    final overlay = ref.read(assistantOverlayControllerProvider.notifier);
    final isWide = MediaQuery.sizeOf(context).width >= AppBreakpoints.medium;

    void onSelected(ShellDestination destination) {
      controller.selectTab(destination);
    }

    void openSettings() {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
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

    return Stack(
      children: [
        Scaffold(
          appBar: _AppBar(
            title: current.appBarTitle,
            actions: [
              IconButton(
                tooltip: 'Settings',
                onPressed: openSettings,
                icon: const Icon(Symbols.account_circle_rounded),
              ),
            ],
          ),
          body: isWide
              ? Row(
                  children: [
                    AppNavigationRail(
                      current: current,
                      onSelected: onSelected,
                      onAssistant: overlay.toggle,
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
          bottomNavigationBar: isWide
              ? null
              : FloatingNavigationBar(
                  current: current,
                  onSelected: onSelected,
                  onAssistant: overlay.toggle,
                ),
        ),
        const Positioned.fill(child: DraggableAssistantSheet()),
      ],
    );
  }
}

class _AppBar extends StatelessWidget implements PreferredSizeWidget {
  const _AppBar({required this.title, required this.actions});

  final String title;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: AnimatedSwitcher(
        duration: AppMotion.base,
        switchInCurve: AppMotion.standard,
        switchOutCurve: AppMotion.exit,
        child: Text(title, key: ValueKey(title)),
      ),
      actions: actions,
    );
  }
}
