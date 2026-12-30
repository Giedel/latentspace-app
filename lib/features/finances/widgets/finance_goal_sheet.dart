import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_service.dart';
import '../../../core/finance/money.dart';
import '../models/finance_drafts.dart';
import '../providers/finance_providers.dart';
import '../utils/finance_display.dart';
import 'finance_form_fields.dart';
import 'finance_sheet_form.dart';

/// Creates or edits one savings goal.
class FinanceGoalSheet extends ConsumerStatefulWidget {
  const FinanceGoalSheet({
    super.key,
    this.existing,
    required this.defaultCurrency,
    required this.now,
  });

  final FinanceGoal? existing;
  final String defaultCurrency;
  final DateTime now;

  @override
  ConsumerState<FinanceGoalSheet> createState() => _FinanceGoalSheetState();
}

class _FinanceGoalSheetState extends ConsumerState<FinanceGoalSheet>
    with FinanceSheetForm {
  late final FinanceGoal? _goal = widget.existing;
  late final _name = TextEditingController(text: _goal?.name);
  late final _amount = TextEditingController(
    text: switch (_goal) {
      final goal? => financePlainAmount(goal.targetMinor, goal.currency),
      null => '',
    },
  );
  late final _currency = TextEditingController(
    text: _goal?.currency ?? widget.defaultCurrency,
  );
  late DateTime? _targetDate = switch (_goal?.targetDate) {
    final date? => financeDayOf(date),
    null => null,
  };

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
        ? 'Give the goal a name.'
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
          .saveGoal(
            FinanceGoalDraft(
              id: _goal?.id,
              name: _name.text.trim(),
              targetMinor: amount.money.minorUnits,
              currency: currency,
              targetDate: _targetDate,
            ),
          ),
      fallback: 'The goal could not be saved. Nothing was changed.',
    );
  }

  void _delete(FinanceGoal goal) {
    final controller = ref.read(financeControllerProvider);
    confirmDelete(
      title: 'Delete goal?',
      message: '"${goal.name}" and what it says you saved will be removed.',
      name: goal.name,
      delete: () => controller.deleteGoal(goal.id),
      restore: () => controller.restoreGoal(goal.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final goal = _goal;
    return sheet(
      title: goal == null ? 'New savings goal' : 'Edit savings goal',
      onSave: _save,
      deleteLabel: 'Delete goal',
      onDelete: goal == null ? null : () => _delete(goal),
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
        // What is saved would mean something else in another currency.
        if (goal == null)
          FinanceCurrencyInput(
            fieldKey: const ValueKey('finance-currency-field'),
            controller: _currency,
            enabled: !isBusy,
            onChanged: () => setState(() {}),
          ),
        if (_targetDate case final date?)
          Row(
            children: [
              Expanded(
                child: FinanceDateInput(
                  fieldKey: const ValueKey('finance-date-field'),
                  label: 'Reach it by',
                  date: date,
                  enabled: !isBusy,
                  onChanged: (date) => setState(() => _targetDate = date),
                ),
              ),
              IconButton(
                key: const ValueKey('finance-date-clear'),
                tooltip: 'Remove the date',
                onPressed: isBusy
                    ? null
                    : () => setState(() => _targetDate = null),
                icon: const Icon(Symbols.close_rounded),
              ),
            ],
          )
        else
          TextButton.icon(
            key: const ValueKey('finance-date-add'),
            onPressed: isBusy
                ? null
                : () => setState(
                    () => _targetDate = DateTime(
                      widget.now.year,
                      widget.now.month + 6,
                      widget.now.day,
                    ),
                  ),
            icon: const Icon(Symbols.event_rounded),
            label: const Text('Set a target date'),
          ),
      ],
    );
  }
}

/// Changes how much of a goal is saved.
class FinanceGoalAmountSheet extends ConsumerStatefulWidget {
  const FinanceGoalAmountSheet({super.key, required this.goal});

  final FinanceGoal goal;

  @override
  ConsumerState<FinanceGoalAmountSheet> createState() =>
      _FinanceGoalAmountSheetState();
}

class _FinanceGoalAmountSheetState extends ConsumerState<FinanceGoalAmountSheet>
    with FinanceSheetForm {
  final _amount = TextEditingController();
  bool _isTakingOut = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final goal = widget.goal;
    final amount = Money.parse(_amount.text, currency: goal.currency);
    final problem = financeAmountError(_amount.text, currency: goal.currency);
    if (problem != null || amount is! MoneyParsed) {
      setState(() => error = problem ?? 'Enter a valid amount.');
      return;
    }
    final minor = amount.money.minorUnits;
    if (_isTakingOut && minor > goal.savedMinor) {
      setState(() => error = 'You cannot take out more than is saved.');
      return;
    }
    submit(
      () => ref
          .read(financeControllerProvider)
          .addToGoal(goal.id, _isTakingOut ? -minor : minor),
      fallback: 'The amount could not be saved. Nothing was changed.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    return sheet(
      title: goal.name,
      onSave: _save,
      fields: [
        Text(
          '${financeMoneyLabel(goal.savedMinor, goal.currency)} saved so far. '
          'This does not change your income or expenses.',
        ),
        SegmentedButton<bool>(
          key: const ValueKey('finance-goal-direction'),
          segments: const [
            ButtonSegment(value: false, label: Text('Add')),
            ButtonSegment(value: true, label: Text('Take out')),
          ],
          selected: {_isTakingOut},
          onSelectionChanged: isBusy
              ? null
              : (value) => setState(() => _isTakingOut = value.single),
        ),
        FinanceAmountInput(
          fieldKey: const ValueKey('finance-amount-field'),
          controller: _amount,
          currency: goal.currency,
          enabled: !isBusy,
        ),
      ],
    );
  }
}
