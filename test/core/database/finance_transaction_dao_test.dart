import 'package:drift/drift.dart' show InvalidDataException, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/finance_transaction_dao.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late FinanceTransactionDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() async {
    database = createTestDatabase();
    dao = database.financeTransactionDao;
    await database.customStatement('DELETE FROM finance_transactions');
    await database.customStatement('DELETE FROM finance_categories');
    await database.financeCategoryDao.insertCategory(
      FinanceCategoriesCompanion.insert(
        id: 'cat-a',
        name: 'Groceries',
        kind: 'expense',
        createdAt: base,
        updatedAt: base,
      ),
    );
    await database.financeCategoryDao.insertCategory(
      FinanceCategoriesCompanion.insert(
        id: 'cat-b',
        name: 'Salary',
        kind: 'income',
        createdAt: base,
        updatedAt: base,
      ),
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<FinanceTransaction> insertTransaction({
    String id = 'transaction-1',
    String kind = 'expense',
    int amountMinor = 1000,
    String currency = 'USD',
    String? categoryId,
    String note = '',
    DateTime? occurredAt,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) async {
    final occurred = occurredAt ?? base;
    final created = createdAt ?? base;
    final updated = updatedAt ?? created;
    await dao.insertTransaction(
      FinanceTransactionsCompanion.insert(
        id: id,
        kind: kind,
        amountMinor: amountMinor,
        currency: currency,
        categoryId: categoryId == null
            ? const Value.absent()
            : Value(categoryId),
        note: note.isEmpty ? const Value.absent() : Value(note),
        occurredAt: occurred,
        createdAt: created,
        updatedAt: updated,
        deletedAt: deletedAt == null ? const Value.absent() : Value(deletedAt),
      ),
    );
    return (await dao.findById(id))!;
  }

  group('create and read', () {
    test('creates and reads a transaction', () async {
      final occurredAt = DateTime.utc(2026, 1, 15);
      final transaction = await insertTransaction(
        kind: 'income',
        amountMinor: 2500,
        currency: 'EUR',
        categoryId: 'cat-b',
        note: 'January salary',
        occurredAt: occurredAt,
      );

      expect(transaction.id, 'transaction-1');
      expect(transaction.kind, 'income');
      expect(transaction.amountMinor, 2500);
      expect(transaction.currency, 'EUR');
      expect(transaction.categoryId, 'cat-b');
      expect(transaction.note, 'January salary');
      expect(transaction.occurredAt, occurredAt);
      expect(transaction.deletedAt, isNull);
    });

    test('defaults the note to an empty string', () async {
      final transaction = await insertTransaction();

      expect(transaction.note, '');
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test('find returns a soft-deleted transaction', () async {
      await insertTransaction(deletedAt: base.add(const Duration(days: 1)));

      expect(await dao.findById('transaction-1'), isNotNull);
    });
  });

  group('constraints', () {
    test('rejects a non-positive amount', () async {
      expect(
        () => insertTransaction(amountMinor: 0),
        throwsA(isA<SqliteException>()),
      );
      expect(
        () => insertTransaction(id: 'transaction-2', amountMinor: -5),
        throwsA(isA<SqliteException>()),
      );
    });

    test('rejects a currency that is not three uppercase letters', () async {
      expect(
        () => insertTransaction(currency: 'usd'),
        throwsA(isA<SqliteException>()),
      );
      expect(
        () => insertTransaction(id: 'transaction-2', currency: 'US'),
        throwsA(isA<InvalidDataException>()),
      );
    });

    test('rejects an unknown kind', () async {
      expect(
        () => insertTransaction(kind: 'transfer'),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('listing', () {
    test('lists active transactions only, newest first then by id', () async {
      await insertTransaction(
        id: 'older',
        occurredAt: DateTime.utc(2026, 1, 2),
      );
      await insertTransaction(
        id: 'b-newer',
        occurredAt: DateTime.utc(2026, 1, 3),
      );
      await insertTransaction(
        id: 'a-newer',
        occurredAt: DateTime.utc(2026, 1, 3),
      );
      await insertTransaction(
        id: 'deleted',
        occurredAt: DateTime.utc(2026, 1, 4),
        deletedAt: base,
      );

      final transactions = await dao.getActiveTransactions();

      expect(transactions.map((t) => t.id), ['a-newer', 'b-newer', 'older']);
    });

    test('respects a list limit and offset', () async {
      await insertTransaction(id: 'a', occurredAt: DateTime.utc(2026, 1, 1));
      await insertTransaction(id: 'b', occurredAt: DateTime.utc(2026, 1, 2));
      await insertTransaction(id: 'c', occurredAt: DateTime.utc(2026, 1, 3));

      expect((await dao.getActiveTransactions(limit: 2)).map((t) => t.id), [
        'c',
        'b',
      ]);
      expect(
        (await dao.getActiveTransactions(limit: 2, offset: 2)).map((t) => t.id),
        ['a'],
      );
    });
  });

  group('range queries', () {
    final from = DateTime.utc(2026, 1, 10);
    final to = DateTime.utc(2026, 1, 20);

    Future<void> insertRangeFixture() async {
      await insertTransaction(
        id: 'before',
        occurredAt: DateTime.utc(2026, 1, 9),
      );
      await insertTransaction(id: 'at-from', occurredAt: from);
      await insertTransaction(
        id: 'middle',
        occurredAt: DateTime.utc(2026, 1, 15),
      );
      await insertTransaction(
        id: 'last',
        occurredAt: DateTime.utc(2026, 1, 19, 23, 59),
      );
      await insertTransaction(id: 'at-to', occurredAt: to);
      await insertTransaction(
        id: 'deleted',
        occurredAt: DateTime.utc(2026, 1, 12),
        deletedAt: base,
      );
    }

    test('includes from, excludes to, and skips deleted rows', () async {
      await insertRangeFixture();

      final transactions = await dao.getTransactionsInRange(from, to);

      expect(transactions.map((t) => t.id), ['last', 'middle', 'at-from']);
    });

    test('orders newest first and pages with limit and offset', () async {
      await insertRangeFixture();

      expect(
        (await dao.getTransactionsInRange(from, to, limit: 2)).map((t) => t.id),
        ['last', 'middle'],
      );
      expect(
        (await dao.getTransactionsInRange(
          from,
          to,
          limit: 2,
          offset: 2,
        )).map((t) => t.id),
        ['at-from'],
      );
    });

    test('an empty range returns no rows', () async {
      await insertRangeFixture();

      expect(
        await dao.getTransactionsInRange(
          DateTime.utc(2025, 1, 1),
          DateTime.utc(2025, 2, 1),
        ),
        isEmpty,
      );
    });
  });

  group('aggregates', () {
    final from = DateTime.utc(2026, 1, 10);
    final to = DateTime.utc(2026, 1, 20);

    Future<void> insertAggregateFixture() async {
      await insertTransaction(
        id: 'expense-a',
        amountMinor: 1000,
        categoryId: 'cat-a',
        occurredAt: DateTime.utc(2026, 1, 10),
      );
      await insertTransaction(
        id: 'expense-uncategorized',
        amountMinor: 500,
        occurredAt: DateTime.utc(2026, 1, 15),
      );
      await insertTransaction(
        id: 'income-b',
        kind: 'income',
        amountMinor: 5000,
        categoryId: 'cat-b',
        occurredAt: DateTime.utc(2026, 1, 19),
      );
      await insertTransaction(
        id: 'outside',
        amountMinor: 999,
        categoryId: 'cat-a',
        occurredAt: DateTime.utc(2026, 1, 9),
      );
      await insertTransaction(
        id: 'deleted',
        amountMinor: 777,
        categoryId: 'cat-a',
        occurredAt: DateTime.utc(2026, 1, 12),
        deletedAt: base,
      );
    }

    test('sums by kind over the half-open range', () async {
      await insertAggregateFixture();

      expect(await dao.sumAmountByKind(from, to), {
        'expense': 1500,
        'income': 5000,
      });
    });

    test('sums by category, with null for uncategorized', () async {
      await insertAggregateFixture();

      expect(await dao.sumAmountByCategory(from, to), {
        'cat-a': 1000,
        'cat-b': 5000,
        null: 500,
      });
    });

    test('can scope the aggregates to one currency', () async {
      await insertTransaction(
        id: 'usd',
        amountMinor: 1000,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 10),
      );
      await insertTransaction(
        id: 'eur',
        amountMinor: 2000,
        currency: 'EUR',
        occurredAt: DateTime.utc(2026, 1, 11),
      );

      expect(await dao.sumAmountByKind(from, to, currency: 'USD'), {
        'expense': 1000,
      });
      expect(await dao.sumAmountByCategory(from, to, currency: 'EUR'), {
        null: 2000,
      });
    });

    test('returns empty maps when nothing matches', () async {
      await insertAggregateFixture();

      expect(
        await dao.sumAmountByKind(
          DateTime.utc(2025, 1, 1),
          DateTime.utc(2025, 2, 1),
        ),
        isEmpty,
      );
      expect(
        await dao.sumAmountByCategory(
          DateTime.utc(2025, 1, 1),
          DateTime.utc(2025, 2, 1),
        ),
        isEmpty,
      );
    });

    test(
      'soft-deleted rows leave the aggregates and return on restore',
      () async {
        await insertAggregateFixture();

        await dao.softDeleteTransaction(
          'expense-a',
          deletedAt: DateTime.utc(2026, 2, 1),
        );
        expect(await dao.sumAmountByKind(from, to), {
          'expense': 500,
          'income': 5000,
        });
        expect(await dao.sumAmountByCategory(from, to), {
          'cat-b': 5000,
          null: 500,
        });

        await dao.restoreTransaction(
          'expense-a',
          updatedAt: DateTime.utc(2026, 2, 2),
        );
        expect(await dao.sumAmountByKind(from, to), {
          'expense': 1500,
          'income': 5000,
        });
      },
    );
  });

  group('soft delete and restore', () {
    test('soft delete keeps the row and records both timestamps', () async {
      await insertTransaction();
      final deletedAt = base.add(const Duration(days: 2));

      final rows = await dao.softDeleteTransaction(
        'transaction-1',
        deletedAt: deletedAt,
      );

      expect(rows, 1);
      final transaction = await dao.findById('transaction-1');
      expect(transaction, isNotNull);
      expect(transaction!.deletedAt!.isAtSameMomentAs(deletedAt), isTrue);
      expect(transaction.updatedAt.isAtSameMomentAs(deletedAt), isTrue);
    });

    test(
      'soft deleting an already-deleted transaction changes nothing',
      () async {
        final originalDeletedAt = base;
        await insertTransaction(deletedAt: originalDeletedAt);

        final rows = await dao.softDeleteTransaction(
          'transaction-1',
          deletedAt: base.add(const Duration(days: 1)),
        );

        expect(rows, 0);
        final transaction = await dao.findById('transaction-1');
        expect(
          transaction!.deletedAt!.isAtSameMomentAs(originalDeletedAt),
          isTrue,
        );
      },
    );

    test('restores a deleted transaction', () async {
      await insertTransaction(deletedAt: base.add(const Duration(days: 1)));
      final restoredAt = base.add(const Duration(days: 2));

      final rows = await dao.restoreTransaction(
        'transaction-1',
        updatedAt: restoredAt,
      );

      expect(rows, 1);
      final transaction = await dao.findById('transaction-1');
      expect(transaction!.deletedAt, isNull);
      expect(transaction.updatedAt.isAtSameMomentAs(restoredAt), isTrue);
      expect((await dao.getActiveTransactions()).map((t) => t.id), [
        'transaction-1',
      ]);
    });

    test('restoring an active transaction changes nothing', () async {
      await insertTransaction();

      final rows = await dao.restoreTransaction(
        'transaction-1',
        updatedAt: base.add(const Duration(days: 3)),
      );

      expect(rows, 0);
    });
  });

  group('update guard', () {
    test('updating a soft-deleted transaction changes nothing', () async {
      await insertTransaction(deletedAt: base);

      final rows = await dao.updateTransaction(
        'transaction-1',
        const FinanceTransactionsCompanion(amountMinor: Value(777)),
      );

      expect(rows, 0);
      final transaction = await dao.findById('transaction-1');
      expect(transaction!.amountMinor, 1000);
    });
  });

  test('lists deleted transactions by most recent deletion', () async {
    await insertTransaction(id: 'active');
    await insertTransaction(
      id: 'early',
      deletedAt: base.add(const Duration(days: 1)),
    );
    await insertTransaction(
      id: 'late',
      deletedAt: base.add(const Duration(days: 3)),
    );
    await insertTransaction(
      id: 'middle',
      deletedAt: base.add(const Duration(days: 2)),
    );

    final deleted = await dao.getDeletedTransactions();

    expect(deleted.map((row) => row.id), ['late', 'middle', 'early']);
    expect((await dao.getDeletedTransactions(limit: 1)).single.id, 'late');
  });
}
