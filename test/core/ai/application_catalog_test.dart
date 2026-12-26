import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/application_catalog.dart';

void main() {
  test('catalog contains every primary and known secondary page', () {
    final catalog = ApplicationCatalog();

    expect(catalog.byId('home'), isNotNull);
    expect(catalog.byId('planner'), isNotNull);
    expect(catalog.byId('library'), isNotNull);
    expect(catalog.byId('finances'), isNotNull);
    expect(catalog.byId('history'), isNotNull);
    expect(catalog.byId('memory'), isNotNull);
    expect(catalog.byId('settings'), isNotNull);
    expect(catalog.byId('model_setup'), isNotNull);
    expect(catalog.byId('about'), isNotNull);
  });

  test('discovery rejects unknown pages and supports purpose lookup', () {
    final catalog = ApplicationCatalog();

    expect(catalog.byId('unknown'), isNull);
    expect(catalog.byId('library')!.purpose, contains('notes'));
  });

  test('registered routes reject unknown IDs and require typed parameters', () {
    final catalog = ApplicationCatalog();

    expect(catalog.byId('library')!.routeId, 'library');
    expect(catalog.byId('note_editor')!.routeId, 'note_editor');
    expect(catalog.byId('note_editor')!.requiredParameters, ['noteId']);
    expect(catalog.routeById('/unknown'), isNull);
  });
}
