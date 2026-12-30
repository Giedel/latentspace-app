import '../../../../finance/finance_service.dart';
import '../agent_tool.dart';
import 'add_to_goal_tool.dart';
import 'create_bill_tool.dart';
import 'create_budget_tool.dart';
import 'create_category_tool.dart';
import 'create_goal_tool.dart';
import 'create_transaction_tool.dart';
import 'delete_bill_tool.dart';
import 'delete_budget_tool.dart';
import 'delete_category_tool.dart';
import 'delete_goal_tool.dart';
import 'delete_transaction_tool.dart';
import 'list_bills_tool.dart';
import 'list_budgets_tool.dart';
import 'list_finance_categories_tool.dart';
import 'list_goals_tool.dart';
import 'list_transactions_tool.dart';
import 'pay_bill_tool.dart';
import 'summarize_spending_tool.dart';
import 'update_bill_tool.dart';
import 'update_budget_tool.dart';
import 'update_category_tool.dart';
import 'update_goal_tool.dart';
import 'update_transaction_tool.dart';

/// Builds the Finance tools currently exposed to the agent.
///
/// Reads are safe; every write is destructive and needs the usual approval.
/// Each tool calls [FinanceService] only and never the finance DAOs.
List<AgentTool> createFinanceTools(FinanceService financeService) => [
  ListFinanceCategoriesTool(financeService),
  ListTransactionsTool(financeService),
  SummarizeSpendingTool(financeService),
  ListBudgetsTool(financeService),
  CreateTransactionTool(financeService),
  UpdateTransactionTool(financeService),
  DeleteTransactionTool(financeService),
  CreateBudgetTool(financeService),
  UpdateBudgetTool(financeService),
  DeleteBudgetTool(financeService),
  CreateCategoryTool(financeService),
  UpdateCategoryTool(financeService),
  DeleteCategoryTool(financeService),
  ListBillsTool(financeService),
  CreateBillTool(financeService),
  UpdateBillTool(financeService),
  PayBillTool(financeService),
  DeleteBillTool(financeService),
  ListGoalsTool(financeService),
  CreateGoalTool(financeService),
  UpdateGoalTool(financeService),
  AddToGoalTool(financeService),
  DeleteGoalTool(financeService),
];
