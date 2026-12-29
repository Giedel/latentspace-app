import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/memory/memory_errors.dart';
import '../../../core/memory/memory_models.dart';
import '../../../core/memory/memory_policy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../providers/memory_providers.dart';
import 'memory_tile.dart';

/// Modal sheet for inspecting, editing, and deleting a single saved memory.
class MemoryEditSheet extends ConsumerStatefulWidget {
  const MemoryEditSheet({super.key, required this.hit});

  final MemoryHit hit;

  @override
  ConsumerState<MemoryEditSheet> createState() => _MemoryEditSheetState();
}

class _MemoryEditSheetState extends ConsumerState<MemoryEditSheet> {
  late final TextEditingController _controller;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.hit.item.value);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(memoryUiControllerProvider)
          .updateMemory(id: widget.hit.item.id, value: _controller.text);
      if (mounted) Navigator.of(context).pop(true);
    } on MemoryException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not update memory. Your saved data was not changed.';
        });
      }
    }
  }

  Future<void> _confirmDelete() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete memory?'),
        content: const Text(
          'This memory will be removed from active use and kept in deleted '
          'history for recovery.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('memory-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(memoryUiControllerProvider)
          .deleteMemory(widget.hit.item.id);
      unawaited(AppHaptics.deleted());
      if (mounted) Navigator.of(context).pop(true);
    } on MemoryException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not delete memory. Your saved data was not changed.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final item = widget.hit.item;
    final sensitivity =
        MemorySensitivity.fromWire(item.sensitivity) ??
        MemorySensitivity.normal;
    final created = item.createdAt.toLocal().toIso8601String().split('T').first;
    final updated = item.updatedAt.toLocal().toIso8601String().split('T').first;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.xl,
        MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Memory details', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Category: ${memoryKindLabel(item.kind)} · '
              'Sensitivity: ${memorySensitivityLabel(sensitivity)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Source: ${item.sourceLabel ?? item.sourceType} · Revision ${item.revision}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Created $created · Updated $updated',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              key: const ValueKey('memory-edit-field'),
              controller: _controller,
              maxLines: 5,
              maxLength: MemoryPolicy.maxValueLength,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Memory value',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                TextButton.icon(
                  key: const ValueKey('memory-delete-button'),
                  onPressed: _busy ? null : _confirmDelete,
                  icon: Icon(Symbols.delete_rounded, color: colors.error),
                  label: Text('Delete', style: TextStyle(color: colors.error)),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  key: const ValueKey('memory-save-button'),
                  onPressed: _busy ? null : _save,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
