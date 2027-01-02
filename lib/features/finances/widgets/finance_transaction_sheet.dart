import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/finance/money.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../models/finance_drafts.dart';
import '../models/receipt_draft.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';
import 'finance_form_fields.dart';

/// Creates or edits one transaction.
///
/// All writes go through [FinanceController]; failures become one safe
/// sentence, never a raw exception.
class FinanceTransactionSheet extends ConsumerStatefulWidget {
  const FinanceTransactionSheet({
    super.key,
    this.existing,
    this.initialDraft,
    required this.categories,
    required this.defaultCurrency,
    required this.now,
  });

  /// Null creates a transaction; otherwise the transaction to edit.
  final FinanceTransaction? existing;

  /// Optional pre-fill values (for example from a scanned receipt).
  final ReceiptDraft? initialDraft;

  /// Active categories offered in the form.
  final List<FinanceCategory> categories;

  /// Currency a new transaction starts with.
  final String defaultCurrency;

  /// The current time, used as the default date.
  final DateTime now;

  @override
  ConsumerState<FinanceTransactionSheet> createState() =>
      _FinanceTransactionSheetState();
}

class _FinanceTransactionSheetState
    extends ConsumerState<FinanceTransactionSheet> {
  late String _kind;
  late final TextEditingController _amount;
  late final TextEditingController _currency;
  late final TextEditingController _note;
  String? _categoryId;
  late DateTime _date;
  String? _error;
  bool _saving = false;
  bool _deleting = false;

  bool get _isEditing => widget.existing != null;

  bool get _busy => _saving || _deleting;

  /// The selected category when it still exists, else null.
  ///
  /// A category removed since the transaction was written cannot be set
  /// again, so the form treats it as uncategorized and says nothing false.
  String? get _selectedCategoryId {
    final id = _categoryId;
    if (id == null) return null;
    for (final category in widget.categories) {
      if (category.id == id) return id;
    }
    return null;
  }

  List<FinanceCategory> get _visibleCategories => [
    for (final category in widget.categories)
      if (category.kind == _kind || category.id == _selectedCategoryId)
        category,
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final draft = widget.initialDraft;
    _kind = existing?.kind ?? 'expense';
    _amount = TextEditingController(
      text: existing != null
          ? financePlainAmount(existing.amountMinor, existing.currency)
          : (draft?.amountText ?? ''),
    );
    _currency = TextEditingController(
      text: existing?.currency ?? draft?.currency ?? widget.defaultCurrency,
    );
    _note = TextEditingController(text: existing?.note ?? draft?.note ?? '');
    _categoryId = existing?.categoryId;
    _date = existing != null
        ? financeDayOf(existing.occurredAt)
        : financeDayOf(draft?.date ?? widget.now);
  }

  @override
  void dispose() {
    _amount.dispose();
    _currency.dispose();
    _note.dispose();
    super.dispose();
  }

  void _setKind(String kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      _error = null;
      final selected = _selectedCategoryId;
      if (selected != null) {
        final category = widget.categories.firstWhere((c) => c.id == selected);
        if (category.kind != kind) _categoryId = null;
      }
    });
  }

  Future<void> _save() async {
    if (_busy) return;

    final currency = _currency.text.trim().toUpperCase();
    final currencyError = financeCurrencyError(currency);
    if (currencyError != null) {
      setState(() => _error = currencyError);
      return;
    }
    final amountError = financeAmountError(_amount.text, currency: currency);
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
      await ref
          .read(financeControllerProvider)
          .saveTransaction(
            FinanceTransactionDraft(
              id: widget.existing?.id,
              kind: _kind,
              amountMinor: parsed.money.minorUnits,
              currency: currency,
              categoryId: _selectedCategoryId,
              note: _note.text.trim(),
              occurredAt: _date,
            ),
          );
      unawaited(AppHaptics.success());
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = financeErrorMessage(
          error,
          'The transaction could not be saved. Nothing was changed.',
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
        title: const Text('Delete transaction?'),
        content: const Text(
          'This transaction will be removed from your finances.',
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
      await ref.read(financeControllerProvider).deleteTransaction(existing.id);
      unawaited(AppHaptics.deleted());
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = financeErrorMessage(
          error,
          'The transaction could not be deleted. Nothing was removed.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
              title: _isEditing ? 'Edit transaction' : 'New transaction',
              enabled: !_busy,
              onClose: () => Navigator.of(context).maybePop(),
            ),
            if (!_isEditing && widget.initialDraft != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Scanned from receipt — please check details before saving.',
                key: const ValueKey('finance-receipt-banner'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            FinanceKindSelector(
              kind: _kind,
              enabled: !_busy,
              onChanged: _setKind,
            ),
            const SizedBox(height: AppSpacing.md),
            FinanceAmountInput(
              fieldKey: const ValueKey('finance-amount-field'),
              controller: _amount,
              currency: _currency.text,
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.md),
            FinanceCurrencyInput(
              fieldKey: const ValueKey('finance-currency-field'),
              controller: _currency,
              enabled: !_busy,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            KeyedSubtree(
              key: const ValueKey('finance-category-field'),
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                key: ValueKey(
                  'finance-category-dropdown-$_kind-$_selectedCategoryId',
                ),
                initialValue: _selectedCategoryId,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('No category'),
                  ),
                  for (final category in _visibleCategories)
                    DropdownMenuItem<String?>(
                      value: category.id,
                      child: Text(category.name),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _categoryId = value),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FinanceDateInput(
              fieldKey: const ValueKey('finance-date-field'),
              date: _date,
              enabled: !_busy,
              onChanged: (value) => setState(() => _date = financeDayOf(value)),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('finance-note-field'),
              controller: _note,
              enabled: !_busy,
              maxLength: FinanceService.maxNoteLength,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FinanceFormError(message: _error!),
            ],
            if (_isEditing) ...[
              const SizedBox(height: AppSpacing.sm),
              TextButton.icon(
                key: const ValueKey('finance-delete'),
                onPressed: _busy ? null : _confirmDelete,
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Symbols.delete_outline_rounded),
                label: const Text('Delete transaction'),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('finance-cancel'),
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('finance-save'),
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
            ),
          ],
        ),
      ),
    );
  }
}
