import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/shell_destination.dart';

/// Holds the currently selected embedded shell tab.
///
/// Only Home and Settings are stored here because History and Assistant open as
/// pushed routes. Selecting a non-embedded destination is ignored.
class ShellNavigationController extends Notifier<ShellDestination> {
  @override
  ShellDestination build() => ShellDestination.home;

  void selectTab(ShellDestination destination) {
    if (!destination.isEmbeddedTab) return;
    if (destination == state) return;
    state = destination;
  }
}

final shellNavigationControllerProvider =
    NotifierProvider<ShellNavigationController, ShellDestination>(
  ShellNavigationController.new,
);
