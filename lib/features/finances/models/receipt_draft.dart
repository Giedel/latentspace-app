/// Pre-filled values extracted from a scanned receipt for user review.
class ReceiptDraft {
  const ReceiptDraft({
    this.amountText,
    this.currency,
    this.date,
    this.note,
  });

  final String? amountText;
  final String? currency;
  final DateTime? date;
  final String? note;
}
