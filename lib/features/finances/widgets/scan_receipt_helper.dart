import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/finance/receipt_ocr_service.dart';
import '../../../core/finance/receipt_parser.dart';
import '../../../core/services/service_providers.dart';
import '../models/finance_month_data.dart';
import '../models/receipt_draft.dart';
import '../providers/finance_providers.dart';
import '../../settings/controllers/currency_controller.dart';
import 'finance_transaction_sheet.dart';

/// Lets the user capture or pick a receipt image, runs on-device OCR, and opens
/// [FinanceTransactionSheet] pre-filled for review.
Future<void> scanReceiptToTransaction({
  required BuildContext context,
  required WidgetRef ref,
  required FinanceMonthData data,
}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('receipt-source-camera'),
            leading: const Icon(Symbols.photo_camera_rounded),
            title: const Text('Take photo'),
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
          ),
          ListTile(
            key: const ValueKey('receipt-source-gallery'),
            leading: const Icon(Symbols.photo_library_rounded),
            title: const Text('Choose from photos'),
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final picker = ImagePicker();

  XFile? file;
  try {
    file = await picker.pickImage(source: source, imageQuality: 85);
  } catch (_) {
    if (!messenger.mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open the camera or photos.')),
    );
    return;
  }
  if (file == null || !context.mounted) return;

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Reading receipt on device…')),
          ],
        ),
      ),
    ),
  );

  ReceiptDraft? draft;
  String? errorMessage;
  try {
    final text = await ref.read(receiptOcrServiceProvider).recognizeText(file.path);
    final parsed = ReceiptParser.parse(text);
    draft = ReceiptDraft(
      amountText: parsed.amountText,
      currency: parsed.currency,
      date: parsed.date,
      note: parsed.merchant,
    );
  } on ReceiptOcrException catch (error) {
    errorMessage = error.message;
  } catch (_) {
    errorMessage = 'Could not read that receipt. You can enter it manually.';
  }

  if (navigator.mounted) {
    navigator.pop();
  }
  if (errorMessage != null) {
    if (!messenger.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(errorMessage)));
    return;
  }
  if (!context.mounted || draft == null) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => FinanceTransactionSheet(
      categories: data.categories,
      defaultCurrency: ref.read(defaultCurrencyProvider),
      now: ref.read(financeClockProvider)(),
      initialDraft: draft,
    ),
  );
}
