import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef DomainDataChangePublisher = void Function(DomainDataChange change);

enum DomainDataCategory { notes, planner, finance, memory, other }

enum DomainDataOperation { create, update, delete, restore, aggregate }

class DomainDataChange {
  const DomainDataChange({
    required this.category,
    required this.operation,
    this.targetId,
    this.sequence = 0,
  });

  final DomainDataCategory category;
  final DomainDataOperation operation;
  final String? targetId;
  final int sequence;
}

class DomainDataChangeNotifier extends Notifier<DomainDataChange?> {
  final StreamController<DomainDataChange> _controller =
      StreamController<DomainDataChange>.broadcast(sync: true);
  int _sequence = 0;

  Stream<DomainDataChange> get stream => _controller.stream;

  @override
  DomainDataChange? build() {
    ref.onDispose(dispose);
    return null;
  }

  void publish(DomainDataChange change) {
    if (!_controller.isClosed) {
      _sequence++;
      final published = DomainDataChange(
        category: change.category,
        operation: change.operation,
        targetId: change.targetId,
        sequence: _sequence,
      );
      _controller.add(published);
      state = published;
    }
  }

  void dispose() {
    unawaited(_controller.close());
  }
}
