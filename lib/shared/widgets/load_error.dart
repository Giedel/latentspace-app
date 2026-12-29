import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'empty_state.dart';

/// Tells the user that something could not be loaded and offers another try.
///
/// It never shows the exception: [message] says what happened in plain words
/// and whether data changed.
class LoadError extends StatelessWidget {
  const LoadError({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: EmptyState(
          icon: Symbols.error_rounded,
          title: title,
          message: message,
          action: TextButton(
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ),
      ),
    );
  }
}
