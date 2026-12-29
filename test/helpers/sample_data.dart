import 'package:drift/drift.dart' show Value;
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';

/// The moment the sample data is built around.
///
/// It lies in a past year, so timestamps read as plain dates and a golden
/// image does not change with the day it is made on.
final DateTime sampleNow = DateTime(2025, 11, 12, 9, 30);

/// Fills [database] with a little of everything the screens show.
Future<void> seedSampleData(AppDatabase database) async {
  // Each item gets its own time, so newest-first lists have one order.
  var writes = 0;
  DateTime clock() => sampleNow.subtract(
    const Duration(hours: 2) - Duration(minutes: ++writes),
  );
  final today = DateTime(sampleNow.year, sampleNow.month, sampleNow.day);

  final notes = NotesService(database.notesDao, clock: clock);
  await notes.createNote(
    title: 'Lisbon trip',
    content: 'Book the early train to Sintra. Pack the small camera.',
  );
  await notes.createNote(
    title: 'Reading list',
    content: 'The Dispossessed\nThinking in Systems',
  );

  final scheduling = SchedulingService(
    events: database.scheduleEventDao,
    reminders: database.reminderDao,
    todos: database.todoItemDao,
    clock: clock,
  );
  await scheduling.createEvent(
    title: 'Design review',
    location: 'Studio',
    startAt: today.add(const Duration(hours: 14)),
    endAt: today.add(const Duration(hours: 15)),
  );
  await scheduling.createReminder(
    title: 'Call the dentist',
    triggerAt: today.add(const Duration(hours: 16)),
  );
  await scheduling.createTodo(
    title: 'Send the signed lease',
    dueAt: today.add(const Duration(hours: 18)),
  );
  await scheduling.createTodo(title: 'Water the plants');

  final finance = FinanceService(
    categories: database.financeCategoryDao,
    transactions: database.financeTransactionDao,
    budgets: database.financeBudgetDao,
    clock: clock,
  );
  final categories = await finance.listActiveCategories();
  final expense = categories.firstWhere((item) => item.kind == 'expense');
  final income = categories.firstWhere((item) => item.kind == 'income');
  await finance.createBudget(
    categoryId: expense.id,
    amountMinor: 40000,
    currency: 'EUR',
  );
  await finance.createTransaction(
    kind: 'income',
    amountMinor: 320000,
    currency: 'EUR',
    categoryId: income.id,
    note: 'November',
    occurredAt: today.subtract(const Duration(days: 2)),
  );
  await finance.createTransaction(
    kind: 'expense',
    amountMinor: 6420,
    currency: 'EUR',
    categoryId: expense.id,
    note: 'Weekly shop',
    occurredAt: today,
  );

  await MemoryService(
    items: database.memoryItemDao,
    tags: database.memoryTagDao,
    links: database.memoryLinkDao,
    events: database.memoryEventDao,
    settings: SettingsRepository(database.settingsDao),
    clock: clock,
  ).contribute(
    const MemoryContribution(
      value: 'Prefers trains to flights',
      kind: MemoryKind.preference,
      sensitivity: MemorySensitivity.normal,
      source: MemorySource(type: MemorySourceType.user, label: 'You'),
    ),
  );

  for (final (id, title, status, minutesAgo) in [
    ('task-1', 'Summarise my notes', AgentTaskStatus.completed, 10),
    ('task-2', 'Plan the week', AgentTaskStatus.failed, 40),
  ]) {
    await database.agentTaskDao.insertTask(
      AgentTasksCompanion.insert(
        id: id,
        title: Value(title),
        userRequest: title,
        status: Value(status),
        createdAt: sampleNow.subtract(Duration(minutes: minutesAgo)),
        completedAt: Value(sampleNow.subtract(Duration(minutes: minutesAgo))),
      ),
    );
  }
}
