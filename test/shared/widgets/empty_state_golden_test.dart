import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/shared/widgets/empty_state.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_app.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('EmptyState in ${brightness.name}', (tester) async {
      await pumpGolden(
        tester,
        EmptyState(
          icon: Symbols.note_stack_rounded,
          title: 'No notes yet',
          message: 'Notes you write or ask the assistant to save appear here.',
          action: FilledButton(onPressed: () {}, child: const Text('New note')),
        ),
        size: const Size(420, 420),
        brightness: brightness,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/empty_state_${brightness.name}.png'),
      );
    });
  }
}
