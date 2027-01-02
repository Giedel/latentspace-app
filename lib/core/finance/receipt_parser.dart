import 'finance_service.dart';

/// Structured draft extracted from raw OCR receipt text.
///
/// Every field is optional because receipts vary widely; the UI always lets
/// the user review and edit before saving.
class ParsedReceipt {
  const ParsedReceipt({
    this.amountText,
    this.currency,
    this.date,
    this.merchant,
  });

  /// Plain decimal string suitable for pre-filling the amount field.
  final String? amountText;

  /// Three-letter uppercase ISO 4217 currency code when detected.
  final String? currency;

  /// Date-only local calendar date when detected.
  final DateTime? date;

  /// Best-effort merchant name / note truncated to [FinanceService.maxNoteLength].
  final String? merchant;
}

/// Pure-Dart heuristic parser for receipt OCR text.
abstract final class ReceiptParser {
  static final RegExp _totalKeyword = RegExp(
    r'\b(grand\s*total|amount\s*due|balance\s*due|total\s*due|net\s*total|total)\b',
    caseSensitive: false,
  );
  static final RegExp _ignoredAmountKeyword = RegExp(
    r'\b(sub\s*-?\s*total|tax|vat|gst|change|cash|tendered|discount|tip|saving|items?|qty)\b',
    caseSensitive: false,
  );
  static final RegExp _amountPattern = RegExp(
    r'(?:₱|PHP|USD|EUR|GBP|JPY|\$|€|£|¥)?\s*(\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})|\d+(?:[.,]\d{2}))(?!\d)',
    caseSensitive: false,
  );
  static final RegExp _isoDate = RegExp(r'\b(\d{4})[/-](\d{1,2})[/-](\d{1,2})\b');
  static final RegExp _slashDate = RegExp(
    r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b',
  );
  static final RegExp _namedMonthDate = RegExp(
    r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+(\d{1,2}),?\s+(\d{4})\b',
    caseSensitive: false,
  );
  static final RegExp _merchantNoise = RegExp(
    r'\b(receipt|invoice|tax|vat|tin|tel|phone|www\.|http|date|time|cashier|order|table)\b',
    caseSensitive: false,
  );
  static final RegExp _hasLetters = RegExp(r'[A-Za-z]');

  static const Map<String, int> _months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'sept': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  /// Parses [rawText] into a [ParsedReceipt]. Never throws.
  static ParsedReceipt parse(String rawText) {
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    if (lines.isEmpty) return const ParsedReceipt();

    return ParsedReceipt(
      amountText: _extractAmount(lines),
      currency: _extractCurrency(rawText),
      date: _extractDate(lines),
      merchant: _extractMerchant(lines),
    );
  }

  static String? _extractAmount(List<String> lines) {
    final totalCandidates = <double>[];
    final fallbackCandidates = <double>[];

    for (final line in lines) {
      final matches = _amountPattern.allMatches(line).toList(growable: false);
      if (matches.isEmpty) continue;

      final isTotalLine =
          _totalKeyword.hasMatch(line) &&
          !RegExp(r'\bsub\s*-?\s*total\b', caseSensitive: false).hasMatch(line);
      final isIgnored = _ignoredAmountKeyword.hasMatch(line);

      for (final match in matches) {
        final normalized = _normalizeAmount(match.group(1));
        if (normalized == null || normalized <= 0) continue;
        if (isTotalLine) {
          totalCandidates.add(normalized);
        } else if (!isIgnored) {
          fallbackCandidates.add(normalized);
        }
      }
    }

    final best = totalCandidates.isNotEmpty
        ? totalCandidates.last
        : (fallbackCandidates.isNotEmpty
              ? fallbackCandidates.reduce((a, b) => a > b ? a : b)
              : null);
    if (best == null) return null;
    return best.toStringAsFixed(2);
  }

  static double? _normalizeAmount(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final lastDot = raw.lastIndexOf('.');
    final lastComma = raw.lastIndexOf(',');
    String clean;
    if (lastDot != -1 && lastComma != -1) {
      if (lastComma > lastDot) {
        clean = raw.replaceAll('.', '').replaceAll(',', '.');
      } else {
        clean = raw.replaceAll(',', '');
      }
    } else if (lastComma != -1) {
      final decimals = raw.length - lastComma - 1;
      clean = decimals == 2
          ? raw.replaceAll(',', '.')
          : raw.replaceAll(',', '');
    } else {
      clean = raw;
    }
    return double.tryParse(clean);
  }

  static String? _extractCurrency(String text) {
    if (text.contains('₱') || RegExp(r'\bPHP\b', caseSensitive: false).hasMatch(text)) {
      return 'PHP';
    }
    if (text.contains('€') || RegExp(r'\bEUR\b', caseSensitive: false).hasMatch(text)) {
      return 'EUR';
    }
    if (text.contains('£') || RegExp(r'\bGBP\b', caseSensitive: false).hasMatch(text)) {
      return 'GBP';
    }
    if (text.contains('¥') || RegExp(r'\bJPY\b', caseSensitive: false).hasMatch(text)) {
      return 'JPY';
    }
    if (text.contains(r'$') || RegExp(r'\bUSD\b', caseSensitive: false).hasMatch(text)) {
      return 'USD';
    }
    return null;
  }

  static DateTime? _extractDate(List<String> lines) {
    for (final line in lines) {
      final iso = _isoDate.firstMatch(line);
      if (iso != null) {
        final date = _validDate(
          int.tryParse(iso.group(1) ?? ''),
          int.tryParse(iso.group(2) ?? ''),
          int.tryParse(iso.group(3) ?? ''),
        );
        if (date != null) return date;
      }

      final named = _namedMonthDate.firstMatch(line);
      if (named != null) {
        final month = _months[(named.group(1) ?? '').toLowerCase()];
        final day = int.tryParse(named.group(2) ?? '');
        final year = int.tryParse(named.group(3) ?? '');
        final date = _validDate(year, month, day);
        if (date != null) return date;
      }

      final slash = _slashDate.firstMatch(line);
      if (slash != null) {
        final first = int.tryParse(slash.group(1) ?? '');
        final second = int.tryParse(slash.group(2) ?? '');
        var year = int.tryParse(slash.group(3) ?? '');
        if (year != null && year < 100) year += 2000;
        if (first == null || second == null || year == null) continue;
        // Prefer day-first when first > 12; otherwise assume month-first.
        final date = first > 12
            ? _validDate(year, second, first)
            : _validDate(year, first, second);
        if (date != null) return date;
      }
    }
    return null;
  }

  static DateTime? _validDate(int? year, int? month, int? day) {
    if (year == null || month == null || day == null) return null;
    if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    final candidate = DateTime(year, month, day);
    if (candidate.year != year || candidate.month != month || candidate.day != day) {
      return null;
    }
    return candidate;
  }

  static String? _extractMerchant(List<String> lines) {
    for (final line in lines.take(5)) {
      if (line.length < 2) continue;
      if (!_hasLetters.hasMatch(line)) continue;
      if (_merchantNoise.hasMatch(line)) continue;
      if (_amountPattern.hasMatch(line)) continue;
      final trimmed = line.length > FinanceService.maxNoteLength
          ? line.substring(0, FinanceService.maxNoteLength).trim()
          : line;
      return trimmed;
    }
    return null;
  }
}
