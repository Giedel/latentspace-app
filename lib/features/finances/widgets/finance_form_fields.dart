import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/finance/money.dart';
import '../../../core/theme/app_tokens.dart';
import '../utils/finance_display.dart';

/// The shared heading of every Finances sheet.
class FinanceSheetHeader extends StatelessWidget {
  const FinanceSheetHeader({
    super.key,
    required this.title,
    this.onClose,
    this.enabled = true,
  });

  final String title;
  final VoidCallback? onClose;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
        IconButton(
          tooltip: 'Close',
          onPressed: enabled ? onClose : null,
          icon: const Icon(Symbols.close_rounded),
        ),
      ],
    );
  }
}

/// Expense/income switch shared by the transaction and category forms.
class FinanceKindSelector extends StatelessWidget {
  const FinanceKindSelector({
    super.key,
    required this.kind,
    required this.onChanged,
    this.enabled = true,
    this.keyPrefix = 'finance-kind',
  });

  /// `expense` or `income`.
  final String kind;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final option in const [
          ('expense', 'Expense'),
          ('income', 'Income'),
        ])
          ChoiceChip(
            key: ValueKey('$keyPrefix-${option.$1}'),
            label: Text(option.$2),
            selected: kind == option.$1,
            onSelected: enabled ? (_) => onChanged(option.$1) : null,
          ),
      ],
    );
  }
}

/// Amount input with the currency's symbol as a prefix.
class FinanceAmountInput extends StatelessWidget {
  const FinanceAmountInput({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.currency,
    this.enabled = true,
    this.allowZeroHint = false,
  });

  final Key fieldKey;
  final TextEditingController controller;

  /// The currency the amount is entered in; its symbol is shown as a prefix.
  final String currency;
  final bool enabled;
  final bool allowZeroHint;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.isWellFormedCurrency(currency)
        ? Money.symbolFor(currency)
        : '';
    return TextField(
      key: fieldKey,
      controller: controller,
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: 'Amount',
        hintText: allowZeroHint ? '0.00' : null,
        prefixText: symbol.isEmpty ? null : symbol,
      ),
    );
  }
}

/// Three-letter currency code input, normalized to uppercase.
class FinanceCurrencyInput extends StatelessWidget {
  const FinanceCurrencyInput({
    super.key,
    required this.fieldKey,
    required this.controller,
    this.enabled = true,
    this.onChanged,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final bool enabled;

  /// Called after the code is normalized to uppercase.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      enabled: enabled,
      maxLength: 3,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.next,
      onChanged: (value) {
        final upper = value.toUpperCase();
        if (upper != value) {
          controller.value = TextEditingValue(
            text: upper,
            selection: TextSelection.collapsed(offset: upper.length),
          );
        }
        onChanged?.call();
      },
      decoration: const InputDecoration(
        labelText: 'Currency',
        hintText: 'USD',
        counterText: '',
      ),
    );
  }
}

/// Read-only date field that opens the platform date picker.
class FinanceDateInput extends StatelessWidget {
  const FinanceDateInput({
    super.key,
    required this.fieldKey,
    required this.date,
    required this.onChanged,
    this.label = 'Date',
    this.enabled = true,
  });

  final Key fieldKey;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final String label;
  final bool enabled;

  Future<void> _pick(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      key: fieldKey,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: enabled ? () => _pick(context) : null,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: Icon(
            Symbols.calendar_today_rounded,
            size: AppSizes.iconSm,
            color: colors.onSurfaceVariant,
          ),
        ),
        child: Text(financeDateLabel(date)),
      ),
    );
  }
}

/// Inline form error: one safe sentence on an error-toned surface.
class FinanceFormError extends StatelessWidget {
  const FinanceFormError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const ValueKey('finance-form-error'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Symbols.error_rounded,
            size: AppSizes.iconSm,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
