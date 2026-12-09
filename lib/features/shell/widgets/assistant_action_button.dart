import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';

/// The center assistant action. Opens the existing text-based agent task page.
class AssistantActionButton extends StatelessWidget {
  const AssistantActionButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      key: const Key('assistant-action'),
      onPressed: onPressed,
      tooltip: AppStrings.assistantTooltip,
      child: const Icon(Icons.auto_awesome),
    );
  }
}
