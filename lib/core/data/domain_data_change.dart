import 'dart:async';

typedef DomainDataChangePublisher = void Function(DomainDataChange change);

enum DomainDataCategory { notes, planner, finance, memory, other }

enum DomainDataOperation { create, update, delete, restore, aggregate }

class DomainDataChange {
  const DomainDataChange({
    required this.category,
    required this.operation,
    this.targetId,
  });

  final DomainDataCategory category;
  final DomainDataOperation operation;
  final String? targetId;
}

class DomainDataChangeNotifier {
  final StreamController<DomainDataChange> _controller =
      StreamController<DomainDataChange>.broadcast(sync: true);

  Stream<DomainDataChange> get stream => _controller.stream;

  void publish(DomainDataChange change) {
    if (!_controller.isClosed) {
      _controller.add(change);
    }
  }

  void dispose() {
    unawaited(_controller.close());
  }
}
