import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/application_knowledge/application_knowledge_models.dart';
import '../theme/app_tokens.dart';

/// Result of a validated application navigation request.
enum AppNavigationOutcome { opened, invalidTaskId, unavailable }

class AppNavigationResult {
  const AppNavigationResult(this.outcome, this.message);

  final AppNavigationOutcome outcome;

  /// Safe, user-facing explanation; never contains raw errors or arguments.
  final String message;

  bool get isOpened => outcome == AppNavigationOutcome.opened;
}

/// Route tagged with the application destination it shows.
///
/// The navigation observer uses this metadata for bounded current-page
/// awareness. Unknown routes remain unknown rather than being guessed.
abstract interface class AppDestinationRoute {
  ApplicationDestinationId get destination;
  String? get taskId;
}

class AppPageRoute<T> extends MaterialPageRoute<T>
    implements AppDestinationRoute {
  AppPageRoute({
    required this.destination,
    this.taskId,
    required super.builder,
  });

  @override
  final ApplicationDestinationId destination;
  @override
  final String? taskId;
}

/// A destination that opens as a dialog over the current page.
class AppDialogRoute<T> extends RawDialogRoute<T>
    implements AppDestinationRoute {
  AppDialogRoute({required this.destination, required WidgetBuilder builder})
    : super(
        pageBuilder: (context, _, _) => SafeArea(child: builder(context)),
        barrierLabel: 'Close',
        barrierColor: Colors.black54,
        transitionDuration: AppMotion.fast,
        transitionBuilder: (context, animation, _, child) =>
            MediaQuery.disableAnimationsOf(context)
            ? child
            : FadeTransition(opacity: animation, child: child),
      );

  @override
  final ApplicationDestinationId destination;

  @override
  String? get taskId => null;
}

/// Shared navigation bridge between the agent runtime and the UI.
///
/// The gateway owns the navigator key and observer but knows nothing about
/// feature pages: [configure] supplies the destination routing and primary-tab
/// selection callbacks from the app composition root.
class AppNavigationGateway {
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  late final AppNavigationObserver observer = AppNavigationObserver(this);

  Route<void> Function(ApplicationDestinationId destination, String? taskId)?
  _routeBuilder;
  void Function(ApplicationDestinationId destination)? _onPrimarySelected;

  ApplicationDestinationId _primaryDestination = ApplicationDestinationId.home;
  ApplicationViewContext _currentView = const ApplicationViewContext(
    destination: ApplicationDestinationId.home,
  );

  ApplicationViewContext get currentView => _currentView;

  void configure({
    required void Function(ApplicationDestinationId destination)
    onPrimarySelected,
    required Route<void> Function(
      ApplicationDestinationId destination,
      String? taskId,
    )
    routeBuilder,
  }) {
    _onPrimarySelected = onPrimarySelected;
    _routeBuilder = routeBuilder;
  }

  static bool isPrimaryDestination(ApplicationDestinationId destination) {
    return switch (destination) {
      ApplicationDestinationId.home ||
      ApplicationDestinationId.calendar ||
      ApplicationDestinationId.notes ||
      ApplicationDestinationId.finances => true,
      _ => false,
    };
  }

  /// Updates the current primary tab when the user taps the shell navigation.
  void setPrimaryDestination(ApplicationDestinationId destination) {
    if (!isPrimaryDestination(destination)) return;
    _primaryDestination = destination;
    _currentView = ApplicationViewContext(destination: destination);
  }

  /// Records which task Task History shows in its detail pane, or null when
  /// the pane is empty. Ignored while another page is on top.
  void setHistoryTask(String? taskId) {
    final destination = _currentView.destination;
    if (destination != ApplicationDestinationId.taskHistory &&
        destination != ApplicationDestinationId.taskDetail) {
      return;
    }
    _currentView = taskId == null
        ? const ApplicationViewContext(
            destination: ApplicationDestinationId.taskHistory,
          )
        : ApplicationViewContext(
            destination: ApplicationDestinationId.taskDetail,
            taskId: taskId,
          );
  }

  /// Opens one validated destination using the existing navigation stack.
  Future<AppNavigationResult> openDestination(
    ApplicationDestinationId destination, {
    String? taskId,
  }) async {
    final normalizedTaskId = taskId?.trim();
    if (destination == ApplicationDestinationId.taskDetail) {
      if (normalizedTaskId == null || normalizedTaskId.isEmpty) {
        return const AppNavigationResult(
          AppNavigationOutcome.invalidTaskId,
          'Task Detail needs an existing task id.',
        );
      }
    } else if (normalizedTaskId != null && normalizedTaskId.isNotEmpty) {
      return const AppNavigationResult(
        AppNavigationOutcome.invalidTaskId,
        'A task id is only accepted for Task Detail.',
      );
    }

    if (isPrimaryDestination(destination)) {
      final select = _onPrimarySelected;
      if (select == null) {
        return const AppNavigationResult(
          AppNavigationOutcome.unavailable,
          'App navigation is not available right now.',
        );
      }
      navigatorKey.currentState?.popUntil((route) => route.isFirst);
      _primaryDestination = destination;
      _currentView = ApplicationViewContext(destination: destination);
      select(destination);
      return AppNavigationResult(
        AppNavigationOutcome.opened,
        'Opened ${_labelFor(destination)}.',
      );
    }

    final navigator = navigatorKey.currentState;
    final builder = _routeBuilder;
    if (navigator == null || builder == null) {
      return const AppNavigationResult(
        AppNavigationOutcome.unavailable,
        'That page cannot be opened while the app view is unavailable.',
      );
    }
    navigator.push(builder(destination, normalizedTaskId));
    return AppNavigationResult(
      AppNavigationOutcome.opened,
      'Opened ${_labelFor(destination)}.',
    );
  }

  void _handlePush(Route<dynamic> route) {
    if (_isPlainPopup(route)) return;
    _currentView = _viewFor(route);
  }

  void _handlePop(Route<dynamic>? previousRoute) {
    if (previousRoute == null || previousRoute.isFirst) {
      _currentView = ApplicationViewContext(destination: _primaryDestination);
      return;
    }
    _currentView = _viewFor(previousRoute);
  }

  /// A menu, sheet or question, which leaves the page as it is.
  static bool _isPlainPopup(Route<dynamic> route) =>
      route is PopupRoute && route is! AppDestinationRoute;

  void _handleRemove(Route<dynamic> route) {
    if (_isPlainPopup(route)) return;
    final current = _currentView.destination;
    if (route is AppDestinationRoute &&
        (route as AppDestinationRoute).destination == current) {
      _currentView = ApplicationViewContext(destination: _primaryDestination);
    }
  }

  ApplicationViewContext _viewFor(Route<dynamic> route) {
    if (route case final AppDestinationRoute tagged) {
      return ApplicationViewContext(
        destination: tagged.destination,
        taskId: tagged.taskId,
      );
    }
    if (route.isFirst) {
      return ApplicationViewContext(destination: _primaryDestination);
    }
    return const ApplicationViewContext(destination: null);
  }

  static String _labelFor(ApplicationDestinationId destination) {
    return switch (destination) {
      ApplicationDestinationId.home => 'Home',
      ApplicationDestinationId.calendar => 'Calendar',
      ApplicationDestinationId.notes => 'Notes',
      ApplicationDestinationId.todos => 'To-dos',
      ApplicationDestinationId.finances => 'Finances',
      ApplicationDestinationId.settings => 'Settings',
      ApplicationDestinationId.memory => 'Memory',
      ApplicationDestinationId.taskHistory => 'Assistant activity',
      ApplicationDestinationId.taskDetail => 'Task Detail',
    };
  }
}

/// Keeps the gateway's current view aligned with pushed application pages.
class AppNavigationObserver extends NavigatorObserver {
  AppNavigationObserver(this._gateway);

  final AppNavigationGateway _gateway;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _gateway._handlePush(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _gateway._handlePop(previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _gateway._handleRemove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) _gateway._handlePush(newRoute);
  }
}

final appNavigationGatewayProvider = Provider<AppNavigationGateway>(
  (ref) => AppNavigationGateway(),
);
