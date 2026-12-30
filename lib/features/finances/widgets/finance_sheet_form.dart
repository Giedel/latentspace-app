import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../utils/finance_display.dart';
import 'finance_form_fields.dart';

/// What the bill and goal sheets do alike: save, delete with undo, and show
/// one plain sentence when something is wrong.
mixin FinanceSheetForm<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String? error;
  bool isBusy = false;

  /// Runs [action] and closes the sheet, or stays open and says why not.
  Future<bool> submit(
    Future<void> Function() action, {
    required String fallback,
  }) async {
    if (isBusy) return false;
    setState(() {
      isBusy = true;
      error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
      return true;
    } catch (failure) {
      if (mounted) {
        setState(() {
          isBusy = false;
          error = financeErrorMessage(failure, fallback);
        });
      }
      return false;
    }
  }

  Future<void> confirmDelete({
    required String title,
    required String message,
    required String name,
    required Future<void> Function() delete,
    required Future<void> Function() restore,
  }) async {
    if (isBusy) return;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            key: const ValueKey('finance-delete-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('finance-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final isDeleted = await submit(
      delete,
      fallback: '"$name" could not be deleted. Nothing was removed.',
    );
    if (!isDeleted) return;
    unawaited(AppHaptics.deleted());
    showFinanceUndo(
      messenger,
      message: '"$name" deleted.',
      undo: restore,
      failure: '"$name" could not be restored.',
    );
  }

  Widget sheet({
    required String title,
    required List<Widget> fields,
    required VoidCallback onSave,
    String saveLabel = 'Save',
    String? deleteLabel,
    VoidCallback? onDelete,
  }) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.md,
        children: [
          FinanceSheetHeader(
            title: title,
            enabled: !isBusy,
            onClose: () => Navigator.of(context).maybePop(),
          ),
          ...fields,
          if (error case final message?) FinanceFormError(message: message),
          if (onDelete != null)
            TextButton.icon(
              key: const ValueKey('finance-form-delete'),
              onPressed: isBusy ? null : onDelete,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Symbols.delete_outline_rounded),
              label: Text(deleteLabel ?? 'Delete'),
            ),
          Row(
            spacing: AppSpacing.md,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: isBusy
                      ? null
                      : () => Navigator.of(context).maybePop(),
                  child: const Text('Cancel'),
                ),
              ),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('finance-form-save'),
                  onPressed: isBusy ? null : onSave,
                  child: Text(saveLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Says what happened and offers to take it back.
void showFinanceUndo(
  ScaffoldMessengerState messenger, {
  required String message,
  required Future<void> Function() undo,
  required String failure,
}) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await undo();
            } catch (_) {
              if (!messenger.mounted) return;
              messenger.showSnackBar(SnackBar(content: Text(failure)));
            }
          },
        ),
      ),
    );
}

/// The name of a bill or goal.
class FinanceNameInput extends StatelessWidget {
  const FinanceNameInput({
    super.key,
    required this.controller,
    required this.maxLength,
    required this.enabled,
  });

  final TextEditingController controller;
  final int maxLength;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextField(
    key: const ValueKey('finance-name-field'),
    controller: controller,
    enabled: enabled,
    maxLength: maxLength,
    textCapitalization: TextCapitalization.sentences,
    textInputAction: TextInputAction.next,
    decoration: const InputDecoration(labelText: 'Name', counterText: ''),
  );
}
