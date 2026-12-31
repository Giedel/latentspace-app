import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_summary.dart';
import '../../../core/finance/money.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_segmented_tabs.dart';
import '../models/finance_drafts.dart';
import '../providers/budget_period_provider.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';
import 'finance_form_fields.dart';

/// Creates or edits one monthly budget.
class FinanceBudgetSheet extends ConsumerStatefulWidget {
  const FinanceBudgetSheet({
    super.key,
    this.existing,
    required this.categories,
    required this.budgetedCategoryIds,
    required this.defaultCurrency,
  });

  /// Null creates a budget; otherwise the progress row to edit.
  final BudgetProgress? existing;

  /// Active categories, in name order.
  final List<FinanceCategory> categories;

  /// Categories that already have an active budget.
  final Set<String> budgetedCategoryIds;

  /// Currency a new budget starts with.
  final String defaultCurrency;

  @override
  ConsumerState<FinanceBudgetSheet> createState() => _FinanceBudgetSheetState();
}

class _FinanceBudgetSheetState extends ConsumerState<FinanceBudgetSheet> {
  late final TextEditingController _amount;
  late final TextEditingController _currency;
  String? _categoryId;
  BudgetPeriod _period = BudgetPeriod.monthly;
  String? _error;
  bool _saving = false;
  bool _deleting = false;

  bool get _isEditing => widget.existing != null;

  bool get _busy => _saving || _deleting;

  List<FinanceCategory> get _availableCategories => [
    for (final category in widget.categories)
      if (!widget.budgetedCategoryIds.contains(category.id)) category,
  ];

  bool get _hasCategoryChoice => _isEditing || _availableCategories.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _categoryId = existing?.categoryId;
    if (existing != null) {
      _period =
          ref.read(budgetPeriodsProvider)[existing.categoryId] ??
          BudgetPeriod.monthly;
    }
    _amount = TextEditingController(
      text: existing == null
          ? ''
          : financePlainAmount(existing.limitMinor, existing.currency),
    );
    _currency = TextEditingController(
      text: existing?.currency ?? widget.defaultCurrency,
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _currency.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;

    final categoryId = _categoryId;
    if (!_isEditing && categoryId == null) {
      setState(() => _error = 'Choose a category.');
      return;
    }
    final currency = _currency.text.trim().toUpperCase();
    final currencyError = financeCurrencyError(currency);
    if (currencyError != null) {
      setState(() => _error = currencyError);
      return;
    }
    final amountError = financeAmountError(
      _amount.text,
      currency: currency,
      allowZero: true,
    );
    if (amountError != null) {
      setState(() => _error = amountError);
      return;
    }
    final parsed = Money.parse(_amount.text, currency: currency);
    if (parsed is! MoneyParsed) {
      setState(() => _error = 'Enter a valid amount.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final resolvedCategoryId = categoryId ?? widget.existing!.categoryId;
      await ref
          .read(financeControllerProvider)
          .saveBudget(
            FinanceBudgetDraft(
              id: widget.existing?.budgetId,
              categoryId: resolvedCategoryId,
              amountMinor: parsed.money.minorUnits,
              currency: currency,
            ),
          );
      await ref
          .read(budgetPeriodsProvider.notifier)
          .setPeriod(resolvedCategoryId, _period);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = financeErrorMessage(
          error,
          'The budget could not be saved. Nothing was changed.',
        );
      });
    }
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existing;
    if (existing == null || _busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete budget?'),
        content: const Text(
          'Its category will no longer have a monthly limit.',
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

    setState(() {
      _deleting = true;
      _error = null;
    });

    try {
      await ref.read(financeControllerProvider).deleteBudget(existing.budgetId);
      unawaited(AppHaptics.deleted());
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = financeErrorMessage(
          error,
          'The budget could not be deleted. Nothing was removed.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final existing = widget.existing;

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
              title: _isEditing ? 'Edit budget' : 'New budget',
              enabled: !_busy,
              onClose: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppSegmentedTabs<BudgetPeriod>(
              expanded: true,
              segments: const [
                AppTabSegment(
                  value: BudgetPeriod.weekly,
                  label: 'Weekly',
                  key: ValueKey('finance-budget-period-weekly'),
                ),
                AppTabSegment(
                  value: BudgetPeriod.monthly,
                  label: 'Monthly',
                  key: ValueKey('finance-budget-period-monthly'),
                ),
              ],
              selected: _period,
              onSelected: (next) => setState(() => _period = next),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!_hasCategoryChoice)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Text(
                  'Every category already has a budget. Edit an existing '
                  'budget or add a category first.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else ...[
              if (_isEditing)
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Category'),
                  child: Text(existing!.categoryName ?? 'Category unavailable'),
                )
              else
                KeyedSubtree(
                  key: const ValueKey('finance-budget-category-field'),
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _categoryId,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: [
                      for (final category in _availableCategories)
                        DropdownMenuItem<String>(
                          value: category.id,
                          child: Text(
                            category.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _categoryId = value),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              FinanceAmountInput(
                fieldKey: const ValueKey('finance-budget-amount-field'),
                controller: _amount,
                currency: _currency.text,
                enabled: !_busy,
                allowZeroHint: true,
              ),
              const SizedBox(height: AppSpacing.md),
              FinanceCurrencyInput(
                fieldKey: const ValueKey('finance-budget-currency-field'),
                controller: _currency,
                enabled: !_busy,
                onChanged: () => setState(() {}),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FinanceFormError(message: _error!),
            ],
            if (_isEditing) ...[
              const SizedBox(height: AppSpacing.sm),
              TextButton.icon(
                key: const ValueKey('finance-budget-delete'),
                onPressed: _busy ? null : _confirmDelete,
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Symbols.delete_outline_rounded),
                label: const Text('Delete budget'),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    child: const Text('Cancel'),
                  ),
                ),
                if (_hasCategoryChoice) ...[
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('finance-budget-save'),
                      onPressed: _busy ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: AppSizes.iconSm,
                              height: AppSizes.iconSm,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
