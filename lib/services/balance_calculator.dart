import '../models/operation.dart';
import '../models/client.dart';
import '../models/payment.dart';

/// Result of balance calculations
class BalanceResult {
  final double uvBalance;
  final double cashBalance;
  final double totalDebts;

  const BalanceResult({
    required this.uvBalance,
    required this.cashBalance,
    required this.totalDebts,
  });

  @override
  String toString() =>
      'BalanceResult(uvBalance: $uvBalance, cashBalance: $cashBalance, totalDebts: $totalDebts)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BalanceResult &&
          runtimeType == other.runtimeType &&
          uvBalance == other.uvBalance &&
          cashBalance == other.cashBalance &&
          totalDebts == other.totalDebts;

  @override
  int get hashCode =>
      uvBalance.hashCode ^ cashBalance.hashCode ^ totalDebts.hashCode;
}

/// Service for calculating agent balances locally.
/// 
/// NOTE: This service is primarily for testing and validation purposes.
/// In production, the local view may be incomplete as we only store
/// the 100 most recent operations locally. For accurate balances,
/// the server-side calculation should be used when online.
/// 
/// BUSINESS LOGIC (from agent's perspective):
/// ==========================================
/// The agent has 2 "pockets":
/// - UV = Wave electronic balance
/// - Cash = Physical cash
/// 
/// OPERATIONS IMPACT:
/// ------------------
/// | Type              | UV       | Cash (if paid) |
/// |-------------------|----------|----------------|
/// | Dépôt UV          | -amount  | +amount        |
/// | Retrait UV        | +amount  | -amount        |
/// | Transfert         | -amount  | +amount        |
/// | Vente Crédit      | -amount  | +amount        |
/// | Appro UV          | +amount  | 0              |
/// | Appro Espèces     | 0        | +amount        |
/// | Paiement Client   | 0        | +amount        |
/// 
/// If isPaid = false (debt):
/// - The agent performed the operation (UV impacted)
/// - But didn't receive cash (Cash not impacted)
/// - Later, client Payment adds to Cash
class BalanceCalculator {
  /// Calculate UV balance from a list of operations.
  /// 
  /// UV Balance formula:
  /// - approvisionnementUv: +amount (agent recharges Wave account)
  /// - retraitUv: +amount (agent receives UV from client)
  /// - approvisionnementEspece: 0 (doesn't impact UV)
  /// - paiementClient: 0 (doesn't impact UV)
  /// - Others (depotUv, transfert, venteCredit): -amount (agent spends UV)
  static double calculateUvBalance(List<Operation> operations) {
    double balance = 0;
    
    for (final op in operations) {
      switch (op.type) {
        case OperationType.approvisionnementUv:
          balance += op.amount;
          break;
        case OperationType.retraitUv:
          balance += op.amount;
          break;
        case OperationType.approvisionnementEspece:
          // No impact on UV
          break;
        case OperationType.paiementClient:
          // No impact on UV
          break;
        case OperationType.depotUv:
        case OperationType.transfert:
        case OperationType.venteCredit:
          balance -= op.amount;
          break;
      }
    }
    
    return balance;
  }

  /// Calculate cash balance from operations and payments.
  /// 
  /// Cash Balance formula:
  /// Part 1 - Operations impact:
  /// - approvisionnementEspece: +amount (agent gets cash)
  /// - retraitUv: -amount (agent gives cash to client)
  /// - approvisionnementUv: 0 (doesn't impact cash)
  /// - paiementClient: +amount (client pays debt, agent receives cash)
  /// - Others IF PAID: +amount (client gave cash)
  /// - Others IF NOT PAID: 0 (debt, no cash received)
  /// 
  /// Part 2 - Payments (separate from operations):
  /// - Each payment adds to cash balance
  static double calculateCashBalance(
    List<Operation> operations, {
    List<Payment> payments = const [],
  }) {
    double balance = 0;
    
    // Part 1: Operations impact
    for (final op in operations) {
      switch (op.type) {
        case OperationType.approvisionnementEspece:
          balance += op.amount;
          break;
        case OperationType.retraitUv:
          balance -= op.amount;
          break;
        case OperationType.approvisionnementUv:
          // No impact on cash
          break;
        case OperationType.paiementClient:
          // Payment from client adds to cash
          balance += op.amount;
          break;
        case OperationType.depotUv:
        case OperationType.transfert:
        case OperationType.venteCredit:
          // Only adds to cash if paid
          if (op.isPaid) {
            balance += op.amount;
          }
          break;
      }
    }
    
    // Part 2: Payments (debt payments from clients)
    for (final payment in payments) {
      balance += payment.amount;
    }
    
    return balance;
  }

  /// Calculate total debts from all clients.
  /// 
  /// Total debts = sum of all positive client balances.
  /// (Positive balance means client owes money to agent)
  static double calculateTotalDebts(List<Client> clients) {
    double total = 0;
    
    for (final client in clients) {
      if (client.balance > 0) {
        total += client.balance;
      }
    }
    
    return total;
  }

  /// Calculate all balances at once.
  /// 
  /// This is a convenience method that calculates UV balance,
  /// cash balance, and total debts in a single call.
  static BalanceResult calculateAll({
    required List<Operation> operations,
    required List<Client> clients,
    List<Payment> payments = const [],
  }) {
    return BalanceResult(
      uvBalance: calculateUvBalance(operations),
      cashBalance: calculateCashBalance(operations, payments: payments),
      totalDebts: calculateTotalDebts(clients),
    );
  }
}
