import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

bool _fontsLoaded = false;

/// Loads Roboto and every bundled icon font, so golden images show readable
/// text and icons instead of the test font's empty boxes.
Future<void> loadGoldenFonts() async {
  if (_fontsLoaded) return;
  final sdk = Platform.environment['FLUTTER_ROOT'];
  if (sdk == null) {
    throw StateError('FLUTTER_ROOT is not set. Run goldens with flutter test.');
  }
  final roboto = FontLoader('Roboto');
  for (final weight in ['Light', 'Regular', 'Medium', 'Bold', 'Black']) {
    final file = File(
      '$sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
    );
    roboto.addFont(file.readAsBytes().then(ByteData.sublistView));
  }
  await roboto.load();

  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  _fontsLoaded = true;
}

/// Sets the logical window size for one test.
void useGoldenSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Pumps [child] in the app theme, ready for `matchesGoldenFile`.
///
/// Animations are off so an image never depends on timing.
Future<void> pumpGolden(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(420, 900),
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  await tester.runAsync(loadGoldenFonts);
  useGoldenSurface(tester, size);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: page!,
      ),
      home: Scaffold(body: Center(child: child)),
    ),
  );
  await tester.pump();
}
