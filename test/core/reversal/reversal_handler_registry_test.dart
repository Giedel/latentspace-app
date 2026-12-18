import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';

class _FakeHandler implements ReversalHandler {
  _FakeHandler(this.domain);

  @override
  final String domain;

  @override
  bool supports(DomainActionJournalEntry entry) => true;

  @override
  Future<ReversalResult> reverse(DomainActionJournalEntry entry) async {
    return const ReversalResult.reversed();
  }
}

DomainActionJournalEntry _entry({String domain = 'notes'}) {
  return DomainActionJournalEntry(
    id: 'journal-1',
    taskId: 'task-1',
    domain: domain,
    action: 'update',
    targetId: 'target-1',
    expectedStateJson: '{}',
    status: 'pending',
    attempts: 0,
    creationOrder: 1,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  test('resolves a handler by domain', () {
    final notes = _FakeHandler('notes');
    final registry = ReversalHandlerRegistry([notes, _FakeHandler('calendar')]);

    expect(registry.handlerFor(_entry().domain), same(notes));
  });

  test('returns null for a domain without a handler', () {
    final registry = ReversalHandlerRegistry([_FakeHandler('notes')]);

    expect(registry.handlerFor('calendar'), isNull);
  });

  test('rejects two handlers for the same domain', () {
    expect(
      () => ReversalHandlerRegistry([
        _FakeHandler('notes'),
        _FakeHandler('notes'),
      ]),
      throwsArgumentError,
    );
  });

  test('an empty registry resolves nothing', () {
    final registry = ReversalHandlerRegistry(const []);

    expect(registry.handlerFor('notes'), isNull);
  });
}
