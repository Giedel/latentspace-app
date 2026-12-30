import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/trash/trash_models.dart';

/// The name of one item of [kind].
String trashKindLabel(TrashKind kind) => switch (kind) {
  TrashKind.note => 'Note',
  TrashKind.event => 'Event',
  TrashKind.reminder => 'Reminder',
  TrashKind.todo => 'To-do',
  TrashKind.todoList => 'To-do list',
  TrashKind.transaction => 'Transaction',
  TrashKind.budget => 'Budget',
  TrashKind.bill => 'Bill',
  TrashKind.goal => 'Savings goal',
  TrashKind.category => 'Category',
  TrashKind.memory => 'Memory',
};

/// The name of the filter for [kind].
String trashFilterLabel(TrashKind kind) => switch (kind) {
  TrashKind.category => 'Categories',
  TrashKind.memory => 'Memories',
  _ => '${trashKindLabel(kind)}s',
};

IconData trashKindIcon(TrashKind kind) => switch (kind) {
  TrashKind.note => Symbols.note_stack_rounded,
  TrashKind.event => Symbols.event_rounded,
  TrashKind.reminder => Symbols.notifications_rounded,
  TrashKind.todo => Symbols.checklist_rounded,
  TrashKind.todoList => Symbols.list_alt_rounded,
  TrashKind.transaction => Symbols.receipt_long_rounded,
  TrashKind.budget => Symbols.savings_rounded,
  TrashKind.bill => Symbols.event_repeat_rounded,
  TrashKind.goal => Symbols.flag_rounded,
  TrashKind.category => Symbols.category_rounded,
  TrashKind.memory => Symbols.psychology_rounded,
};

/// How long an item stays, such as "Erased in 12 days".
String trashTimeLeftLabel(DateTime erasedAt, {required DateTime now}) {
  final hours = erasedAt.difference(now).inHours;
  if (hours < 24) return 'Erased soon';
  final days = hours ~/ 24;
  return days == 1 ? 'Erased in 1 day' : 'Erased in $days days';
}

/// Why restoring [item] did not work, in plain words.
String trashRestoreError(TrashItem item, TrashProblem problem) =>
    switch (problem) {
      TrashProblem.notInTrash => 'That item is no longer in the trash.',
      TrashProblem.conflict => switch (item.kind) {
        TrashKind.budget =>
          'This category already has a budget. Delete that one first.',
        TrashKind.todoList =>
          'You already have a list with this name. Rename that one first.',
        _ => 'You already have an item like this, so it was not restored.',
      },
      TrashProblem.expired =>
        'This memory has passed its expiry date and cannot be restored.',
      TrashProblem.parentDeleted => switch (item.kind) {
        TrashKind.budget => 'Restore its category first.',
        _ => 'Restore the event or to-do it belongs to first.',
      },
      TrashProblem.failed =>
        'The item could not be restored. It is still in the trash.',
    };
