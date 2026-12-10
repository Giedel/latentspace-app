import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/shell_destination.dart';

/// Holds the currently selected primary navigation destination.
///
/// The assistant opens as a global overlay and is not stored here as a bar item.
/// History keeps its full-screen page and is not an embedded tab.
class ShellNavigationController extends Notifier<ShellDestination> {
  @override
  ShellDestination build() => ShellDestination.home;

  void selectTab(ShellDestination destination) {
    if (destination.isEmbeddedTab) {
      state = destination;
    }
  }
}

final shellNavigationControllerProvider =
    NotifierProvider<ShellNavigationController, ShellDestination>(
  ShellNavigationController.new,
);