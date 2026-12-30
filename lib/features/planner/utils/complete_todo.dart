import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../shared/app_haptics.dart';
import '../providers/planner_providers.dart';

/// Marks a to-do done and offers to undo it. Returns whether it is done.
///
/// Takes the controller and messenger instead of a context, because the undo
/// may be used after the page has closed.
Future<bool> completeTodoWithUndo({
  required PlannerController controller,
  required ScaffoldMessengerState messenger,
  required String id,
  required String title,
}) async {
  void show(String message, {SnackBarAction? action}) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> undo() async {
    try {
      await controller.reopenTodo(id);
      unawaited(AppHaptics.success());
      show('"$title" reopened; its reminders stay disabled.');
    } catch (_) {
      show('The item could not be reopened.');
    }
  }

  try {
    await controller.completeTodo(id);
  } catch (_) {
    show('The item could not be completed. Nothing changed.');
    return false;
  }
  unawaited(AppHaptics.success());
  show(
    '"$title" marked done.',
    action: SnackBarAction(label: 'Undo', onPressed: undo),
  );
  return true;
}
