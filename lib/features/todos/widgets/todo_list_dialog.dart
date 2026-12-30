import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/scheduling/scheduling_errors.dart';
import '../../../core/scheduling/scheduling_service.dart';

/// Asks for the name of a new list, or of [list]. Returns the saved list, or
/// null when it was cancelled.
Future<TodoList?> showTodoListDialog(BuildContext context, {TodoList? list}) =>
    showDialog<TodoList>(
      context: context,
      builder: (_) => _TodoListDialog(list: list),
    );

class _TodoListDialog extends ConsumerStatefulWidget {
  const _TodoListDialog({this.list});

  final TodoList? list;

  @override
  ConsumerState<_TodoListDialog> createState() => _TodoListDialogState();
}

class _TodoListDialogState extends ConsumerState<_TodoListDialog> {
  late final _name = TextEditingController(text: widget.list?.name);
  String? _error;
  bool _isSaving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Give the list a name.');
    setState(() {
      _isSaving = true;
      _error = null;
    });
    final service = ref.read(schedulingServiceProvider);
    final list = widget.list;
    try {
      final saved = list == null
          ? await service.createList(name)
          : await service.renameList(list.id, name);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error is ListNameTakenException
            ? 'Another list has this name.'
            : 'The list could not be saved. Nothing was changed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.list == null ? 'New list' : 'Rename list'),
    content: TextField(
      key: const ValueKey('todo-list-name'),
      controller: _name,
      autofocus: true,
      enabled: !_isSaving,
      maxLength: SchedulingService.maxListNameLength,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => _save(),
      decoration: InputDecoration(
        labelText: 'Name',
        counterText: '',
        errorText: _error,
        errorMaxLines: 3,
      ),
    ),
    actions: [
      TextButton(
        onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('todo-list-save'),
        onPressed: _isSaving ? null : _save,
        child: const Text('Save'),
      ),
    ],
  );
}
