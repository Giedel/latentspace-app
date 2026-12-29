import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/create_transaction_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/delete_transaction_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/update_transaction_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/finance_service.dart';

import 'finance_tool_test_context.dart';

void main() {
  setUp(setUpFinanceTools);
  tearDown(tearDownFinanceTools);

  late FinanceCategory category;

  setUp(() async {
    category = await service.createCategory(name: 'Food', kind: 'expense');
  });

  group('create_transaction', () {
    test('creates a transaction and returns a compact summary', () async {
      final result = await CreateTransactionTool(service)
          .execute(const ToolContext(), {
            'kind': 'expense',
            'amount_minor': 1250,
            'currency': 'USD',
            'category_id': category.id,
            'note': 'Lunch',
            'occurred_at': '2026-01-10',
          });
      final output = result.toJson();

      expect(output['created'], isTrue);
      expect(output['kind'], 'expense');
      expect(output['amount_minor'], 1250);
      expect(output['currency'], 'USD');
      expect(output['category_id'], category.id);
      expect(output['occurred_on'], '2026-01-10');
      expect(output.containsKey('note'), isFalse);
      expect(output['untrusted_content_notice'], isNotEmpty);

      final stored = await database.financeTransactionDao.findById(
        output['id']! as String,
      );
      expect(stored, isNotNull);
      expect(stored!.amountMinor, 1250);
      expect(stored.note, 'Lunch');
      expect(stored.occurredAt, DateTime.utc(2026, 1, 10));
    });

    test('uses today when the date is left out', () async {
      final result =
          await CreateTransactionTool(
            service,
            clock: () => DateTime(2026, 12, 28, 23, 30),
          ).execute(const ToolContext(), {
            'kind': 'expense',
            'amount_minor': 1250,
            'currency': 'PHP',
          });
      expect(result.toJson()['occurred_on'], '2026-12-28');
    });

    test('maps service validation failures to plain tool errors', () async {
      await expectLater(
        CreateTransactionTool(service).execute(const ToolContext(), {
          'kind': 'expense',
          'amount_minor': 0,
          'currency': 'USD',
          'occurred_at': '2026-01-10',
        }),
        throwsA(
          isA<ToolValidationException>().having(
            (error) => error.message,
            'message',
            'The finance request was rejected as invalid',
          ),
        ),
      );
      expect(
        await database.financeTransactionDao.getActiveTransactions(),
        isEmpty,
      );
    });

    test('maps an unknown category to a plain execution error', () async {
      await expectLater(
        CreateTransactionTool(service).execute(const ToolContext(), {
          'kind': 'expense',
          'amount_minor': 100,
          'currency': 'USD',
          'category_id': 'missing-category',
          'occurred_at': '2026-01-10',
        }),
        throwsA(
          isA<ToolExecutionException>()
              .having(
                (error) => error.message,
                'message',
                'The finance record was not found',
              )
              .having(
                (error) => error.message,
                'message',
                isNot(contains('missing-category')),
              ),
        ),
      );
    });

    test('rejects an unparseable occurred_at without writing', () async {
      await expectLater(
        CreateTransactionTool(service).execute(const ToolContext(), {
          'kind': 'expense',
          'amount_minor': 100,
          'currency': 'USD',
          'occurred_at': 'tomorrow',
        }),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        await database.financeTransactionDao.getActiveTransactions(),
        isEmpty,
      );
    });

    test('rejects an impossible calendar date without writing', () async {
      await expectLater(
        CreateTransactionTool(service).execute(const ToolContext(), {
          'kind': 'expense',
          'amount_minor': 100,
          'currency': 'USD',
          'occurred_at': '2026-02-30',
        }),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        await database.financeTransactionDao.getActiveTransactions(),
        isEmpty,
      );
    });

    test('rejects an unknown kind', () async {
      await expectLater(
        CreateTransactionTool(service).execute(const ToolContext(), {
          'kind': 'transfer',
          'amount_minor': 100,
          'currency': 'USD',
          'occurred_at': '2026-01-10',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('update_transaction', () {
    late FinanceTransaction transaction;

    setUp(() async {
      transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 1000,
        currency: 'USD',
        categoryId: category.id,
        note: 'Old',
        occurredAt: DateTime.utc(2026, 1, 5),
      );
    });

    test('updates the supplied fields and leaves the rest', () async {
      final result = await UpdateTransactionTool(service)
          .execute(const ToolContext(), {
            'id': transaction.id,
            'amount_minor': 2000,
            'note': 'New',
            'occurred_at': '2026-01-20',
          });

      expect(result.toJson()['updated'], isTrue);
      final stored = await database.financeTransactionDao.findById(
        transaction.id,
      );
      expect(stored!.amountMinor, 2000);
      expect(stored.note, 'New');
      expect(stored.categoryId, category.id);
      expect(stored.occurredAt, DateTime.utc(2026, 1, 20));
    });

    test('clears the category on request', () async {
      await UpdateTransactionTool(service).execute(const ToolContext(), {
        'id': transaction.id,
        'clear_category': true,
      });

      final stored = await database.financeTransactionDao.findById(
        transaction.id,
      );
      expect(stored!.categoryId, isNull);
    });

    test('rejects setting and clearing the category together', () async {
      await expectLater(
        UpdateTransactionTool(service).execute(const ToolContext(), {
          'id': transaction.id,
          'category_id': category.id,
          'clear_category': true,
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test(
      'rejects an update with no fields before calling the service',
      () async {
        final counting = _CountingFinanceService(database);

        await expectLater(
          UpdateTransactionTool(counting)
              .execute(const ToolContext(), {'id': transaction.id}),
          throwsA(isA<ToolValidationException>()),
        );
        expect(counting.updateCalls, 0);
      },
    );

    test('rejects a missing or deleted transaction safely', () async {
      await expectLater(
        UpdateTransactionTool(
          service,
        ).execute(const ToolContext(), {'id': 'missing', 'amount_minor': 100}),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            'The finance record was not found',
          ),
        ),
      );

      await service.deleteTransaction(transaction.id);
      await expectLater(
        UpdateTransactionTool(service).execute(const ToolContext(), {
          'id': transaction.id,
          'amount_minor': 100,
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  group('delete_transaction', () {
    test('soft-deletes and keeps the row', () async {
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 1000,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 5),
      );

      final result = await DeleteTransactionTool(service)
          .execute(const ToolContext(), {'id': transaction.id});

      expect(result.toJson()['deleted'], isTrue);
      expect(result.toJson()['id'], transaction.id);
      final stored = await database.financeTransactionDao.findById(
        transaction.id,
      );
      expect(stored, isNotNull);
      expect(stored!.deletedAt, isNotNull);
      expect(await service.getTransaction(transaction.id), isNull);
    });

    test('rejects a missing transaction', () async {
      await expectLater(
        DeleteTransactionTool(service)
            .execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  test('a cancelled write performs no write', () async {
    final token = ToolCancellation()..cancel();

    await expectLater(
      CreateTransactionTool(service).execute(ToolContext(cancellation: token), {
        'kind': 'expense',
        'amount_minor': 100,
        'currency': 'USD',
        'occurred_at': '2026-01-10',
      }),
      throwsA(isA<ToolCancelledException>()),
    );
    expect(
      await database.financeTransactionDao.getActiveTransactions(),
      isEmpty,
    );
  });
}

/// Counts update calls so tests can prove an invalid update never reaches the
/// service.
class _CountingFinanceService extends FinanceService {
  _CountingFinanceService(AppDatabase database)
    : super(
        categories: database.financeCategoryDao,
        transactions: database.financeTransactionDao,
        budgets: database.financeBudgetDao,
      );

  int updateCalls = 0;

  @override
  Future<FinanceTransaction> updateTransaction(
    String id, {
    String? kind,
    int? amountMinor,
    String? currency,
    String? categoryId,
    bool clearCategory = false,
    String? note,
    DateTime? occurredAt,
  }) {
    updateCalls++;
    return super.updateTransaction(
      id,
      kind: kind,
      amountMinor: amountMinor,
      currency: currency,
      categoryId: categoryId,
      clearCategory: clearCategory,
      note: note,
      occurredAt: occurredAt,
    );
  }
}
