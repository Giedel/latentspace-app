import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/data/domain_data_change.dart';

void main() {
  test('publishes typed domain changes to subscribers', () async {
    final changes = DomainDataChangeNotifier();
    final received = <DomainDataChange>[];
    final subscription = changes.stream.listen(received.add);
    addTearDown(subscription.cancel);
    addTearDown(changes.dispose);

    changes.publish(
      const DomainDataChange(
        category: DomainDataCategory.notes,
        operation: DomainDataOperation.create,
        targetId: 'note-1',
      ),
    );

    await pumpEventQueue();
    expect(received, hasLength(1));
    expect(received.single.category, DomainDataCategory.notes);
    expect(received.single.operation, DomainDataOperation.create);
    expect(received.single.targetId, 'note-1');
  });

  test('a single publication is delivered once', () async {
    final changes = DomainDataChangeNotifier();
    final received = <DomainDataChange>[];
    final subscription = changes.stream.listen(received.add);
    addTearDown(subscription.cancel);
    addTearDown(changes.dispose);

    changes.publish(
      const DomainDataChange(
        category: DomainDataCategory.finance,
        operation: DomainDataOperation.update,
      ),
    );

    await pumpEventQueue();
    expect(received, hasLength(1));
  });

  test('publishers may publish aggregate changes without a target id', () {
    const change = DomainDataChange(
      category: DomainDataCategory.memory,
      operation: DomainDataOperation.restore,
    );

    expect(change.targetId, isNull);
  });
}
