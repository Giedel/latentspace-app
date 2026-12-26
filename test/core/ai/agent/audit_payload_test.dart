import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/audit_payload.dart';

void main() {
  test('redacts sensitive personal and credential argument values', () {
    final audit = redactAuditPayload({
      'id': 'note-1',
      'title': 'Private title',
      'content': 'Private note body',
      'password': 'hunter2',
      'path': '/private/file.txt',
      'amountMinor': 1250,
    });

    expect(audit['id'], 'note-1');
    expect(audit['amountMinor'], 1250);
    expect(audit['title'], '[redacted]');
    expect(audit['content'], '[redacted]');
    expect(audit['password'], '[redacted]');
    expect(audit['path'], '[redacted]');
  });

  test('redacts nested result values but preserves operation ids', () {
    final audit = redactAuditPayload({
      'stored': {'id': 'note-2', 'content': 'Secret body'},
      'status': 'success',
    });

    expect(audit['status'], 'success');
    expect((audit['stored'] as Map)['id'], 'note-2');
    expect((audit['stored'] as Map)['content'], '[redacted]');
  });
}
