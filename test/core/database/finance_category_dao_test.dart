import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/finance_category_dao.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late FinanceCategoryDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() async {
    database = createTestDatabase();
    dao = database.financeCategoryDao;
    await database.customStatement('DELETE FROM finance_categories');
  });

  tearDown(() async {
    await database.close();
  });

  Future<FinanceCategory> insertCategory({
    String id = 'category-1',
    String name = 'Groceries',
    String kind = 'expense',
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) async {
    final created = createdAt ?? base;
    final updated = updatedAt ?? created;
    await dao.insertCategory(
      FinanceCategoriesCompanion.insert(
        id: id,
        name: name,
        kind: kind,
        createdAt: created,
        updatedAt: updated,
        deletedAt: deletedAt == null ? const Value.absent() : Value(deletedAt),
      ),
    );
    return (await dao.findById(id))!;
  }

  group('create and read', () {
    test('creates and reads a category', () async {
      final category = await insertCategory(name: 'Salary', kind: 'income');

      expect(category.id, 'category-1');
      expect(category.name, 'Salary');
      expect(category.kind, 'income');
      expect(category.createdAt.isAtSameMomentAs(base), isTrue);
      expect(category.updatedAt.isAtSameMomentAs(base), isTrue);
      expect(category.deletedAt, isNull);
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test('find returns a soft-deleted category', () async {
      await insertCategory(deletedAt: base.add(const Duration(days: 1)));

      expect(await dao.findById('category-1'), isNotNull);
    });

    test('rejects an unknown kind', () async {
      expect(
        () => insertCategory(kind: 'transfer'),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('listing', () {
    test('lists active categories only, by name then id', () async {
      await insertCategory(id: 'b', name: 'Transport');
      await insertCategory(id: 'a', name: 'Transport');
      await insertCategory(
        id: 'deleted',
        name: 'Archived',
        deletedAt: base.add(const Duration(days: 1)),
      );

      final categories = await dao.getActiveCategories();

      expect(categories.map((category) => category.id), ['a', 'b']);
    });

    test('respects a list limit and offset', () async {
      await insertCategory(id: 'a', name: 'Alpha');
      await insertCategory(id: 'b', name: 'Beta');
      await insertCategory(id: 'c', name: 'Gamma');

      final firstPage = await dao.getActiveCategories(limit: 2);
      final secondPage = await dao.getActiveCategories(limit: 2, offset: 2);

      expect(firstPage.map((category) => category.id), ['a', 'b']);
      expect(secondPage.map((category) => category.id), ['c']);
    });
  });

  group('soft delete and restore', () {
    test('soft delete keeps the row and records both timestamps', () async {
      await insertCategory();
      final deletedAt = base.add(const Duration(days: 2));

      final rows = await dao.softDeleteCategory(
        'category-1',
        deletedAt: deletedAt,
      );

      expect(rows, 1);
      final category = await dao.findById('category-1');
      expect(category, isNotNull);
      expect(category!.deletedAt!.isAtSameMomentAs(deletedAt), isTrue);
      expect(category.updatedAt.isAtSameMomentAs(deletedAt), isTrue);
      expect(await dao.getActiveCategories(), isEmpty);
    });

    test('soft deleting an already-deleted category changes nothing', () async {
      final originalDeletedAt = base;
      await insertCategory(deletedAt: originalDeletedAt);

      final rows = await dao.softDeleteCategory(
        'category-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect(rows, 0);
      final category = await dao.findById('category-1');
      expect(category!.deletedAt!.isAtSameMomentAs(originalDeletedAt), isTrue);
    });

    test('restores a deleted category and updates updated_at', () async {
      await insertCategory(deletedAt: base.add(const Duration(days: 1)));
      final restoredAt = base.add(const Duration(days: 2));

      final rows = await dao.restoreCategory(
        'category-1',
        updatedAt: restoredAt,
      );

      expect(rows, 1);
      final category = await dao.findById('category-1');
      expect(category!.deletedAt, isNull);
      expect(category.updatedAt.isAtSameMomentAs(restoredAt), isTrue);
      expect((await dao.getActiveCategories()).map((category) => category.id), [
        'category-1',
      ]);
    });

    test('restoring an active category changes nothing', () async {
      await insertCategory();

      final rows = await dao.restoreCategory(
        'category-1',
        updatedAt: base.add(const Duration(days: 3)),
      );

      expect(rows, 0);
      final category = await dao.findById('category-1');
      expect(category!.deletedAt, isNull);
      expect(category.updatedAt.isAtSameMomentAs(base), isTrue);
    });
  });

  test('lists deleted categories by most recent deletion', () async {
    await insertCategory(id: 'active', name: 'Name 0');
    await insertCategory(
      id: 'early',
      name: 'Name 1',
      deletedAt: base.add(const Duration(days: 1)),
    );
    await insertCategory(
      id: 'late',
      name: 'Name 2',
      deletedAt: base.add(const Duration(days: 3)),
    );
    await insertCategory(
      id: 'middle',
      name: 'Name 3',
      deletedAt: base.add(const Duration(days: 2)),
    );

    final deleted = await dao.getDeletedCategories();

    expect(deleted.map((row) => row.id), ['late', 'middle', 'early']);
    expect((await dao.getDeletedCategories(limit: 1)).single.id, 'late');
  });
}
