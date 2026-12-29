import '../core/ai/agent/agent_runner_models.dart';
import 'agent_status_display.dart';

/// Longest detail shown, so model-written text cannot fill the screen.
const _maxDetailChars = 200;

/// A permission request in plain words: what is asked, and what it affects.
///
/// Internet prompts always show the query or address, because that is what
/// leaves the device.
({String question, String? detail}) describePermissionRequest(
  ToolPermissionRequest request,
) {
  String? argument(String key) => _clean(request.arguments[key]);

  ({String question, String? detail}) delete(String kind) {
    final target = _clean(request.target);
    return (
      question: target == null ? 'Delete this $kind?' : 'Delete "$target"?',
      detail: target == null ? null : 'This $kind will be deleted.',
    );
  }

  ({String question, String? detail}) file(String action, String key) =>
      (question: 'Allow LatentSpace to $action?', detail: argument(key));

  return switch (request.toolName) {
    'web_search' => (
      question: 'Allow LatentSpace to search the internet?',
      detail: 'Searching for: ${argument('query') ?? 'unknown'}',
    ),
    'read_webpage' => (
      question: 'Allow LatentSpace to open this website?',
      detail: argument('url'),
    ),
    'delete_event' => delete('event'),
    'delete_todo' => delete('to-do'),
    'delete_reminder' => delete('reminder'),
    'delete_note' => delete('note'),
    'delete_memory' => delete('memory'),
    'delete_transaction' => delete('transaction'),
    'delete_category' => delete('category'),
    'delete_budget' => delete('budget'),
    'create_file' when request.arguments['overwrite'] == true => file(
      'replace a file on your phone',
      'path',
    ),
    'create_file' => file('create a file on your phone', 'path'),
    'edit_file' => file('change a file on your phone', 'path'),
    'organize_files' => switch (request.arguments['operation']) {
      'delete' => file('delete from your phone', 'path'),
      'create_directory' => file('create a folder on your phone', 'path'),
      'rename' => (
        question: 'Allow LatentSpace to rename a file on your phone?',
        detail: '${argument('path')} → ${argument('new_name')}',
      ),
      final operation => (
        question:
            'Allow LatentSpace to ${operation == 'copy' ? 'copy' : 'move'} '
            'files on your phone?',
        detail: '${argument('source')} → ${argument('destination')}',
      ),
    },
    final other => (
      question: 'Allow LatentSpace to continue?',
      detail: 'It is ${toolActivityLabel(other)}.',
    ),
  };
}

String? _clean(Object? value) {
  if (value is! String) return null;
  final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return null;
  return text.length <= _maxDetailChars
      ? text
      : '${text.substring(0, _maxDetailChars - 1)}…';
}
