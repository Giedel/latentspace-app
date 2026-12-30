import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/bill_schedule.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/finance/money.dart';
import '../models/finance_drafts.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';
import 'finance_form_fields.dart';
import 'finance_sheet_form.dart';

/// Creates or edits one recurring bill.
class FinanceBillSheet extends ConsumerStatefulWidget {
  const FinanceBillSheet({
    super.key,
    this.existing,
    required this.categories,
    required this.defaultCurrency,
    required this.now,
  });

  final FinanceBill? existing;
  final List<FinanceCategory> categories;
  final String defaultCurrency;
  final DateTime now;

  @override
  ConsumerState<FinanceBillSheet> createState() => _FinanceBillSheetState();
}

class _FinanceBillSheetState extends ConsumerState<FinanceBillSheet>
    with FinanceSheetForm {
  late final FinanceBill? _bill = widget.existing;
  late final _name = TextEditingController(text: _bill?.name);
  late final _amount = TextEditingController(
    text: switch (_bill) {
      final bill? => financePlainAmount(bill.amountMinor, bill.currency),
      null => '',
    },
  );
  late final _currency = TextEditingController(
    text: _bill?.currency ?? widget.defaultCurrency,
  );
  late final BillFrequency _storedFrequency =
      BillFrequency.tryParse(_bill?.frequency ?? '') ?? BillFrequency.monthly;
  late BillFrequency _frequency = _storedFrequency;
  late final DateTime _storedDueOn = financeDayOf(
    _bill?.nextDueOn ?? widget.now,
  );
  late DateTime _dueOn = _storedDueOn;
  late bool _showOnCalendar = _bill?.showOnCalendar ?? true;

  late final List<FinanceCategory> _categories = [
    for (final category in widget.categories)
      if (category.kind == 'expense') category,
  ];
  late String? _categoryId =
      _categories.any((category) => category.id == _bill?.categoryId)
      ? _bill?.categoryId
      : null;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _currency.dispose();
    super.dispose();
  }

  void _save() {
    final currency = _currency.text.trim().toUpperCase();
    final problem = _name.text.trim().isEmpty
        ? 'Give the bill a name.'
        : financeCurrencyError(currency) ??
              financeAmountError(_amount.text, currency: currency);
    final amount = Money.parse(_amount.text, currency: currency);
    if (problem != null || amount is! MoneyParsed) {
      setState(() => error = problem ?? 'Enter a valid amount.');
      return;
    }
    submit(
      () => ref
          .read(financeControllerProvider)
          .saveBill(
            FinanceBillDraft(
              id: _bill?.id,
              name: _name.text.trim(),
              amountMinor: amount.money.minorUnits,
              currency: currency,
              frequency: _frequency,
              dueOn: _dueOn,
              isScheduleChanged:
                  _frequency != _storedFrequency || _dueOn != _storedDueOn,
              categoryId: _categoryId,
              showOnCalendar: _showOnCalendar,
            ),
          ),
      fallback: 'The bill could not be saved. Nothing was changed.',
    );
  }

  void _delete(FinanceBill bill) {
    final controller = ref.read(financeControllerProvider);
    confirmDelete(
      title: 'Delete bill?',
      message:
          '"${bill.name}" will no longer be listed. Payments you already '
          'recorded stay.',
      name: bill.name,
      delete: () => controller.deleteBill(bill.id),
      restore: () => controller.restoreBill(bill.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bill = _bill;
    return sheet(
      title: bill == null ? 'New bill' : 'Edit bill',
      onSave: _save,
      deleteLabel: 'Delete bill',
      onDelete: bill == null ? null : () => _delete(bill),
      fields: [
        FinanceNameInput(
          controller: _name,
          maxLength: FinanceService.maxNameLength,
          enabled: !isBusy,
        ),
        FinanceAmountInput(
          fieldKey: const ValueKey('finance-amount-field'),
          controller: _amount,
          currency: _currency.text,
          enabled: !isBusy,
        ),
        FinanceCurrencyInput(
          fieldKey: const ValueKey('finance-currency-field'),
          controller: _currency,
          enabled: !isBusy,
          onChanged: () => setState(() {}),
        ),
        DropdownButtonFormField<BillFrequency>(
          key: const ValueKey('finance-frequency-field'),
          isExpanded: true,
          initialValue: _frequency,
          decoration: const InputDecoration(labelText: 'Repeats'),
          items: [
            for (final frequency in BillFrequency.values)
              DropdownMenuItem(
                value: frequency,
                child: Text(financeFrequencyLabel(frequency)),
              ),
          ],
          onChanged: isBusy
              ? null
              : (value) => setState(() => _frequency = value ?? _frequency),
        ),
        FinanceDateInput(
          fieldKey: const ValueKey('finance-date-field'),
          label: 'Next due on',
          date: _dueOn,
          enabled: !isBusy,
          onChanged: (date) => setState(() => _dueOn = date),
        ),
        DropdownButtonFormField<String?>(
          key: const ValueKey('finance-category-field'),
          isExpanded: true,
          initialValue: _categoryId,
          decoration: const InputDecoration(labelText: 'Category'),
          items: [
            const DropdownMenuItem(child: Text('Uncategorized')),
            for (final category in _categories)
              DropdownMenuItem(value: category.id, child: Text(category.name)),
          ],
          onChanged: isBusy
              ? null
              : (value) => setState(() => _categoryId = value),
        ),
        SwitchListTile(
          key: const ValueKey('finance-bill-calendar'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Show in Calendar'),
          value: _showOnCalendar,
          onChanged: isBusy
              ? null
              : (value) => setState(() => _showOnCalendar = value),
        ),
      ],
    );
  }
}
