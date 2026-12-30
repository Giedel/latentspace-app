import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/assistant_badge.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../finances/pages/finances_page.dart';
import '../../home/pages/home_page.dart';
import '../../library/pages/library_page.dart';
import '../../planner/pages/planner_page.dart';
import '../../settings/pages/settings_page.dart';
import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../controllers/assistant_overlay_controller.dart';
import '../controllers/shell_navigation_controller.dart';
import '../models/shell_destination.dart';
import '../widgets/app_navigation_rail.dart';
import '../widgets/floating_navigation_bar.dart';
import '../widgets/hide_on_scroll.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Responsive application shell.
///
/// Compact layouts use a floating bottom navigation bar; wide layouts use a
/// navigation rail. Only one navigation is ever visible. The assistant is a
/// global overlay mounted above the shell, not a navigation destination.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  /// Whether the floating navigation shows; scrolling a page changes it.
  final ValueNotifier<bool> _barVisible = ValueNotifier(true);

  @override
  void dispose() {
    _barVisible.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Also when the assistant opens a page.
    ref.listen(shellNavigationControllerProvider, (_, _) {
      _barVisible.value = true;
    });
    final current = ref.watch(shellNavigationControllerProvider);
    final controller = ref.read(shellNavigationControllerProvider.notifier);
    final overlay = ref.read(assistantOverlayControllerProvider.notifier);
    // Keeps the controller listening for the model, so it can prepare the chat
    // before the assistant is first opened.
    ref.watch(chatControllerProvider.notifier);
    final isWide = MediaQuery.sizeOf(context).width >= AppBreakpoints.medium;

    void onSelected(ShellDestination destination) {
      controller.selectTab(destination);
    }

    /// The global assistant action.
    ///
    /// Closing keeps the conversation in memory so an expanded panel is not
    /// lost by accident. A genuine opening from the navigation starts a fresh
    /// conversation; repeated opens while the panel is already visible never
    /// reset it, and an in-flight run is never discarded.
    void toggleAssistant() {
      if (ref.read(assistantOverlayControllerProvider).isOpen) {
        overlay.close();
        return;
      }
      ref
          .read(chatControllerProvider.notifier)
          .startNewConversationForAssistant();
      overlay.open();
    }

    void openSettings() {
      Navigator.of(context).push(
        AppPageRoute<void>(
          destination: ApplicationDestinationId.settings,
          builder: (_) => const SettingsPage(),
        ),
      );
    }

    final content = IndexedStack(
      index: current.embeddedIndex,
      children: [
        for (final (index, page) in const [
          _SingleColumn(child: HomePage()),
          PlannerPage(),
          LibraryPage(),
          FinancesPage(),
        ].indexed)
          PaneVisibility(
            isVisible: index == current.embeddedIndex,
            child: page,
          ),
      ],
    );

    final scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      // Pages scroll behind the see-through bar and get its height as bottom
      // padding from MediaQuery.
      extendBody: !isWide,
      appBar: _ShellAppBar(
        title: current.appBarTitle,
        isHome: current == ShellDestination.home,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: _AccountAction(onPressed: openSettings),
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                AppNavigationRail(
                  current: current,
                  onSelected: onSelected,
                  onAssistant: toggleAssistant,
                ),
                const VerticalDivider(
                  width: AppSizes.hairline,
                  indent: AppSpacing.xl,
                  endIndent: AppSpacing.xl,
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.maxTwoPaneWidth,
                      ),
                      child: content,
                    ),
                  ),
                ),
              ],
            )
          : HideOnScroll(
              onChanged: (visible) => _barVisible.value = visible,
              child: content,
            ),
      bottomNavigationBar: isWide
          ? null
          : ValueListenableBuilder(
              valueListenable: _barVisible,
              builder: (context, visible, _) => FloatingNavigationBar(
                current: current,
                onSelected: onSelected,
                onAssistant: toggleAssistant,
                // A screen reader needs the bar to stay where it was found.
                visible: visible || MediaQuery.accessibleNavigationOf(context),
                onFocused: () => _barVisible.value = true,
              ),
            ),
    );

    // Painted behind the whole shell, so the app bar has no visible edge.
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: DecoratedBox(
        decoration: _backgroundDecoration(context),
        child: scaffold,
      ),
    );
  }

  /// A very soft lavender halo behind page content. It keeps the canvas from
  /// feeling flat without introducing decorative noise.
  BoxDecoration _backgroundDecoration(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0.9, -1.1),
        radius: 1.2,
        colors: [
          colors.primary.withValues(alpha: isDark ? 0.10 : 0.055),
          colors.surface.withValues(alpha: 0),
        ],
      ),
    );
  }
}

/// Keeps a page without panes at a comfortable reading width.
class _SingleColumn extends StatelessWidget {
  const _SingleColumn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppSizes.maxContentWidth),
      child: child,
    ),
  );
}

class _ShellAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _ShellAppBar({
    required this.title,
    required this.isHome,
    required this.actions,
  });

  final String title;
  final bool isHome;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(68);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppBar(
      backgroundColor: Colors.transparent,
      title: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppMotion.base,
        switchInCurve: AppMotion.standard,
        switchOutCurve: AppMotion.exit,
        transitionBuilder: (child, animation) {
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.16),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: Row(
          key: ValueKey(title),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isHome) ...[
              AssistantBadge(
                size: 18,
                iconSize: 11,
                borderRadius: BorderRadius.circular(AppRadius.xs),
                boxShadow: [
                  BoxShadow(
                    color: colors.primary.withValues(alpha: 0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            Flexible(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
      actions: actions,
    );
  }
}

class _AccountAction extends StatelessWidget {
  const _AccountAction({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Settings',
      child: Material(
        color: colors.surfaceContainer,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: AppSizes.minTapTarget,
            height: AppSizes.minTapTarget,
            child: Icon(
              Symbols.account_circle_rounded,
              color: colors.onSurfaceVariant,
              size: 23,
            ),
          ),
        ),
      ),
    );
  }
}
