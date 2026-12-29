import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';
import 'finance_form_fields.dart';

/// Lists active categories and lets the user add, rename and delete them.
///
/// Deleting a category is a confirmed soft delete: its transactions stay and
/// become uncategorized, and its budget is deleted with it.
class FinanceCategoriesSheet extends ConsumerStatefulWidget {
  const FinanceCategoriesSheet({super.key});

  @override
  ConsumerState<FinanceCategoriesSheet> createState() =>
      _FinanceCategoriesSheetState();
}

class _FinanceCategoriesSheetState
    extends ConsumerState<FinanceCategoriesSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _renameController = TextEditingController();
  String _kind = 'expense';
  String? _error;
  bool _adding = false;

  @override
  void dispose() {
    _name.dispose();
    _renameController.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_adding) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Give the category a name.');
      return;
    }
    setState(() {
      _adding = true;
      _error = null;
    });
    try {
      await ref
          .read(financeControllerProvider)
          .createCategory(name: _name.text, kind: _kind);
      _name.clear();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = financeErrorMessage(
          error,
          'The category could not be saved. Nothing was changed.',
        );
      });
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _rename(FinanceCategory category) async {
    _renameController.text = category.name;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename category'),
        content: TextField(
          key: const ValueKey('finance-category-rename-field'),
          controller: _renameController,
          autofocus: true,
          maxLength: FinanceService.maxCategoryNameLength,
          decoration: const InputDecoration(labelText: 'Name', counterText: ''),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('finance-category-rename-save'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(_renameController.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;

    try {
      await ref
          .read(financeControllerProvider)
          .renameCategory(category.id, name);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = financeErrorMessage(
          error,
          'The category could not be renamed. Nothing was changed.',
        );
      });
    }
  }

  Future<void> _delete(FinanceCategory category) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete category?'),
        content: const Text(
          'Its transactions stay, but they become uncategorized. Its budget '
          'is deleted too.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('finance-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('finance-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(financeControllerProvider).deleteCategory(category.id);
      unawaited(AppHaptics.deleted());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = financeErrorMessage(
          error,
          'The category could not be deleted. Nothing was removed.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = ref.watch(financeCategoriesProvider);

    return Padding(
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
          children: [
            FinanceSheetHeader(
              title: 'Categories',
              onClose: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const ValueKey('finance-category-name-field'),
              controller: _name,
              enabled: !_adding,
              maxLength: FinanceService.maxCategoryNameLength,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'Groceries',
                counterText: '',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: FinanceKindSelector(
                    keyPrefix: 'finance-category-kind',
                    kind: _kind,
                    enabled: !_adding,
                    onChanged: (kind) => setState(() => _kind = kind),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton.tonal(
                  key: const ValueKey('finance-category-add'),
                  onPressed: _adding ? null : _add,
                  child: _adding
                      ? const SizedBox(
                          width: AppSizes.iconSm,
                          height: AppSizes.iconSm,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Add'),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FinanceFormError(message: _error!),
            ],
            const SizedBox(height: AppSpacing.md),
            categories.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, _) => Text(
                'Your categories could not be loaded.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              data: (items) => items.isEmpty
                  ? Text(
                      'No categories yet. Add one above to name your spending.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : AppSurface(
                      tone: AppSurfaceTone.tonal,
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      child: Column(
                        children: [
                          for (
                            var index = 0;
                            index < items.length;
                            index++
                          ) ...[
                            if (index > 0)
                              Divider(
                                height: AppSizes.hairline,
                                thickness: AppSizes.hairline,
                                indent: AppSpacing.xl + AppSpacing.md,
                                color: theme.colorScheme.outlineVariant
                                    .withValues(alpha: 0.4),
                              ),
                            _CategoryRow(
                              category: items[index],
                              onRename: () => _rename(items[index]),
                              onDelete: () => _delete(items[index]),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.onRename,
    required this.onDelete,
  });

  final FinanceCategory category;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isIncome = category.kind == 'income';
    return Padding(
      key: ValueKey('finance-category-${category.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xxs,
      ),
      child: Row(
        children: [
          AppIconBadge(
            icon: isIncome
                ? Symbols.arrow_upward_rounded
                : Symbols.arrow_downward_rounded,
            size: 32,
            iconSize: AppSizes.iconSm,
            color: isIncome
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  isIncome ? 'Income' : 'Expense',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('finance-category-edit-${category.id}'),
            tooltip: 'Rename',
            onPressed: onRename,
            icon: const Icon(Symbols.edit_rounded, size: AppSizes.iconMd),
          ),
          IconButton(
            key: ValueKey('finance-category-delete-${category.id}'),
            tooltip: 'Delete',
            onPressed: onDelete,
            icon: const Icon(
              Symbols.delete_outline_rounded,
              size: AppSizes.iconMd,
            ),
          ),
        ],
      ),
    );
  }
}
