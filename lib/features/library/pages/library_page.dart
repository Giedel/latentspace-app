import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Library page: notes, saved information, documents, and personal knowledge.
///
/// This is a stub implementation. Full library/domain knowledge functionality
/// will be added in a later phase. The page is an embedded shell tab, so the
/// shell owns the surrounding [Scaffold] and app bar.
class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: const EmptyState(
          icon: Symbols.folder_rounded,
          title: 'Library',
          message:
              'Notes, saved information, documents, and personal knowledge '
              'will appear here.',
        ),
      ),
    );
  }
}
