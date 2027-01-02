import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/ai/application_knowledge/application_knowledge_models.dart';
import 'core/constants/app_constants.dart';
import 'core/navigation/app_navigation_gateway.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/multiplier_text_scaler.dart';
import 'features/backup/providers/restore_providers.dart';
import 'features/history/pages/task_detail_page.dart';
import 'features/history/pages/task_history_page.dart';
import 'features/legal/providers/terms_providers.dart';
import 'features/todos/pages/todos_page.dart';
import 'shared/widgets/two_pane_layout.dart';
import 'features/memory/pages/memory_page.dart';
import 'features/model_installation/pages/model_installation_gate.dart';
import 'features/settings/controllers/text_scale_controller.dart';
import 'features/settings/controllers/theme_controller.dart';
import 'features/settings/pages/settings_page.dart';
import 'features/shell/controllers/shell_navigation_controller.dart';
import 'features/shell/models/shell_destination.dart';
import 'features/shell/pages/app_shell.dart';
import 'features/shell/widgets/assistant_back_handler.dart';
import 'features/shell/widgets/draggable_chat_sheet.dart';
import 'core/services/service_providers.dart';

/// Root widget for the LatentSpace application.
class LatentSpaceApp extends ConsumerWidget {
  const LatentSpaceApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeControllerProvider);
    final textScale = ref.watch(textScaleControllerProvider);
    final startupReady = ref.watch(startupPrerequisitesProvider).hasValue;
    final restoreLocksApp = ref.watch(
      restoreControllerProvider.select((state) => state.locksApp),
    );
    final termsAccepted =
        ref.watch(termsAcceptanceControllerProvider).value ?? false;
    final navigation = ref.watch(appNavigationGatewayProvider);

    // Wire the shared navigation bridge to the real shell and page entry
    // points. The bridge itself stays feature-agnostic.
    navigation.configure(
      onPrimarySelected: (destination) {
        final tab = switch (destination) {
          ApplicationDestinationId.home => ShellDestination.home,
          ApplicationDestinationId.calendar => ShellDestination.calendar,
          ApplicationDestinationId.notes => ShellDestination.notes,
          ApplicationDestinationId.finances => ShellDestination.finances,
          _ => null,
        };
        if (tab != null) {
          ref.read(shellNavigationControllerProvider.notifier).selectTab(tab);
        }
      },
      routeBuilder: (destination, taskId) {
        return switch (destination) {
          ApplicationDestinationId.settings => AppPageRoute<void>(
            destination: destination,
            builder: (_) => const SettingsPage(),
          ),
          ApplicationDestinationId.memory => AppPageRoute<void>(
            destination: destination,
            builder: (_) => const MemoryPage(),
          ),
          ApplicationDestinationId.todos => todosRoute(
            isWide: switch (navigation.navigatorKey.currentContext) {
              final context? => TwoPaneLayout.isWide(context),
              null => false,
            },
          ),
          ApplicationDestinationId.taskHistory => AppPageRoute<void>(
            destination: destination,
            builder: (_) => const TaskHistoryPage(),
          ),
          ApplicationDestinationId.taskDetail => AppPageRoute<void>(
            destination: destination,
            taskId: taskId,
            builder: (_) => TaskDetailPage(taskId: taskId ?? ''),
          ),
          _ => AppPageRoute<void>(
            destination: ApplicationDestinationId.home,
            builder: (_) => const AppShell(),
          ),
        };
      },
    );

    return AssistantBackHandler(
      child: MaterialApp(
        title: AppConstants.appTitle,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        navigatorKey: navigation.navigatorKey,
        navigatorObservers: [navigation.observer],
        builder: (context, child) {
          final media = MediaQuery.of(context);
          final direction =
              Directionality.maybeOf(context) ?? TextDirection.ltr;
          return MediaQuery(
            data: media.copyWith(
              textScaler: applyUserTextScale(media.textScaler, textScale),
            ),
            child: Directionality(
              textDirection: direction,
              child: Stack(
                children: [
                  child ?? const SizedBox.shrink(),
                  // The assistant stays above every page, including pushed
                  // destinations, so pending approvals and task state remain
                  // visible during navigation. It gets its own Overlay because
                  // it is a sibling above the root Navigator's Overlay.
                  // A pending restore takes it away, because what it changed
                  // now would be replaced at the next start.
                  if (startupReady && !restoreLocksApp && termsAccepted)
                    Positioned.fill(
                      child: Overlay(
                        initialEntries: [
                          OverlayEntry(
                            builder: (_) => const DraggableAssistantSheet(),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
        onNavigationNotification: ref
            .read(assistantBackControllerProvider)
            .onNavigationNotification,
        home: const ModelInstallationGate(),
      ),
    );
  }
}
