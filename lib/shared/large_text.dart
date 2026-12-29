import 'package:material_ui/material_ui.dart';

/// Whether the user's text size leaves too little width for a row of texts.
///
/// Such rows then stack their content or drop a label.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.3;
