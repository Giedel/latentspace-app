import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../models/shell_destination.dart';

/// Holds the currently selected primary navigation destination.
///
/// The assistant opens as a global overlay and is not stored here as a bar
/// item.
class ShellNavigationController extends Notifier<ShellDestination> {
  @override
  ShellDestination build() => ShellDestination.home;

  void selectTab(ShellDestination destination) {
    state = destination;
    final applicationDestination = switch (destination) {
      ShellDestination.home => ApplicationDestinationId.home,
      ShellDestination.planner => ApplicationDestinationId.planner,
      ShellDestination.library => ApplicationDestinationId.library,
      ShellDestination.finances => ApplicationDestinationId.finances,
    };
    ref
        .read(appNavigationGatewayProvider)
        .setPrimaryDestination(applicationDestination);
  }
}

final shellNavigationControllerProvider =
    NotifierProvider<ShellNavigationController, ShellDestination>(
      ShellNavigationController.new,
    );
