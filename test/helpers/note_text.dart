import 'package:flutter/widgets.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';

/// The controller of the note text on screen.
QuillController noteBody(WidgetTester tester) =>
    tester.widget<QuillEditor>(find.byType(QuillEditor)).controller;

/// Replaces the note text, as typing would.
Future<void> enterNoteText(WidgetTester tester, String text) async {
  final controller = noteBody(tester);
  controller.replaceText(
    0,
    controller.document.length - 1,
    text,
    TextSelection.collapsed(offset: text.length),
  );
  await tester.pump();
}

/// Text inside the note, which is not in `Text` widgets.
Finder findNoteText(String text) => find.descendant(
  of: find.byType(QuillEditor),
  matching: find.textContaining(text, findRichText: true),
);
