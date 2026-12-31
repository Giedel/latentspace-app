import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/finance/exchange_rate_service.dart';
import '../../../core/finance/money.dart';
import '../../../core/theme/app_tokens.dart';
import '../controllers/currency_controller.dart';
import 'settings_row.dart';

/// Displays and changes the preferred currency used across Finances summaries.
class CurrencySetting extends ConsumerStatefulWidget {
  const CurrencySetting({super.key});

  @override
  ConsumerState<CurrencySetting> createState() => _CurrencySettingState();
}

class _CurrencySettingState extends ConsumerState<CurrencySetting> {
  bool _refreshing = false;

  Future<void> _pickCurrency(String current) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _CurrencyPickerSheet(selected: current),
    );
    if (chosen == null || !mounted) return;
    await ref.read(defaultCurrencyProvider.notifier).setCurrency(chosen);
  }

  Future<void> _refreshRates() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await refreshExchangeRates(ref);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Exchange rates updated.')),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not refresh exchange rates. Using saved rates if available.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  String _subtitle(String currency, AsyncValue<ExchangeRatesSnapshot?> rates) {
    final snapshot = rates.value;
    if (snapshot == null) {
      return rates.isLoading
          ? '$currency · Loading live rates…'
          : '$currency · Live rates unavailable offline';
    }
    final local = snapshot.updatedAtUtc.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$currency · Live rates updated ${local.month}/${local.day} $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(defaultCurrencyProvider);
    final rates = ref.watch(exchangeRatesProvider);
    return SettingsRow(
      key: const ValueKey('settings-currency-row'),
      icon: Symbols.currency_exchange_rounded,
      title: 'Currency',
      subtitle: _subtitle(currency, rates),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('settings-currency-refresh'),
            tooltip: 'Refresh exchange rates',
            onPressed: _refreshing ? null : () => unawaited(_refreshRates()),
            icon: _refreshing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.refresh_rounded, size: AppSizes.iconMd),
          ),
          Text(
            Money.symbolFor(currency).trim(),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      onTap: () => unawaited(_pickCurrency(currency)),
    );
  }
}

class _CurrencyPickerSheet extends StatefulWidget {
  const _CurrencyPickerSheet({required this.selected});

  final String selected;

  @override
  State<_CurrencyPickerSheet> createState() => _CurrencyPickerSheetState();
}

class _CurrencyPickerSheetState extends State<_CurrencyPickerSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _query.trim().toLowerCase();
    final filtered = [
      for (final item in commonCurrencies)
        if (query.isEmpty ||
            item.$1.toLowerCase().contains(query) ||
            item.$2.toLowerCase().contains(query))
          item,
    ];
    final customCode = query.length == 3 &&
            Money.isWellFormedCurrency(query.toUpperCase()) &&
            !filtered.any((item) => item.$1 == query.toUpperCase())
        ? query.toUpperCase()
        : null;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.xl,
              0,
              AppSpacing.xl,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Display currency', style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _search,
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Search currency code or name…',
                    prefixIcon: Icon(
                      Symbols.search_rounded,
                      size: AppSizes.iconSm,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppSpacing.md,
              ),
              children: [
                if (customCode != null)
                  ListTile(
                    key: ValueKey('currency-option-$customCode'),
                    leading: const Icon(Symbols.public_rounded),
                    title: Text(customCode),
                    subtitle: const Text('Use ISO 4217 currency code'),
                    onTap: () => Navigator.of(context).pop(customCode),
                  ),
                for (final (code, name) in filtered)
                  ListTile(
                    key: ValueKey('currency-option-$code'),
                    leading: SizedBox(
                      width: 36,
                      child: Center(
                        child: Text(
                          Money.symbolFor(code).trim(),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    title: Text('$code · $name'),
                    trailing: code == widget.selected
                        ? Icon(
                            Symbols.check_rounded,
                            color: theme.colorScheme.primary,
                          )
                        : null,
                    onTap: () => Navigator.of(context).pop(code),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
