import 'package:material_ui/material_ui.dart';

import '../core/scheduling/event_details.dart';
import '../core/theme/app_category_colors.dart';

/// How [color] looks in the current theme. Events without one are lavender.
Color eventColorOf(BuildContext context, EventColor? color) {
  final colors = AppCategoryColors.of(context);
  return switch (color) {
    EventColor.lavender || null => colors.lavender,
    EventColor.teal => colors.teal,
    EventColor.amber => colors.amber,
    EventColor.rose => colors.rose,
    EventColor.blue => colors.blue,
    EventColor.slate => colors.slate,
  };
}

String eventColorLabel(EventColor color) => switch (color) {
  EventColor.lavender => 'Lavender',
  EventColor.teal => 'Teal',
  EventColor.amber => 'Amber',
  EventColor.rose => 'Rose',
  EventColor.blue => 'Blue',
  EventColor.slate => 'Slate',
};
