import 'package:sqflite/sqflite.dart' hide DatabaseException;
import '../models/client.dart';
import '../models/operation.dart';
import 'database_service.dart';
import 'local_database.dart';
import 'balance_calculator.dart';

/// Result of initial sync operation
class InitialSyncResult {
  final bool success;
  final String? errorMessage;
  final int clientsDownloaded;
  final int operationsDownloaded;

  InitialSyncResult.success({
    required this.clientsDownloaded,
    required this.operationsDownloaded,
  })  : success = true,
        errorMessage = null;

  InitialSyncResult.failure(this.errorMessage)
      : success = false,
        clientsDownloaded = 0,
        operationsDownloaded = 0;

  String get userMessage {
    if (success) {
      return 'Synchronisation réussie: $clientsDownloaded clients, $operationsDownloaded opérations';
    }
    return errorMessage ?? 'Erreur de synchronisation';
  }
}

/// Service for initial data synchronization after login.
/// 
/// Downloads all clients and recent operations from PocketBase
/// and stores them locally for offline access.
/// 
/// Requirements: 9.1, 9.2, 9.3, 9.4, 9.5
class InitialSyncService {
  // Singleton instance
  static final InitialSyncService _instance = InitialSyncService._internal();
  static InitialSyncService get instance => _instance;

  InitialSyncService._internal();

  /// Maximum number of operations to download
  static const int maxOperationsToDownload = 100;

  /// Performs initial data download after login.
  /// 
  /// Downloads all clients and 100 most recent operations from PocketBase,
  /// stores them locally with syncStatus='synced'.
  /// 
  /// Requirements: 9.1, 9.2, 9.3
  Future<InitialSyncResult> performInitialSync() async {
    try {
      // Ensure local database is initialized
      await LocalDatabase.instance.init();
      
      // Clear any existing local data first
      await _clearLocalData();

      // Download clients
      final clients = await _downloadClients();
      
      // Download operations
      final operations = await _downloadOperations();

      // Store clients locally
      await _storeClients(clients);

      // Store operations locally
      await _storeOperations(operations);

      // Calculate and store initial balances
      await _calculateAndStoreBalances(clients, operations);

      return InitialSyncResult.success(
        clientsDownloaded: clients.length,
        operationsDownloaded: operations.length,
      );
    } on DatabaseException catch (e) {
      return InitialSyncResult.failure(e.userMessage);
    } catch (e) {
      return InitialSyncResult.failure(
        'Erreur lors de la synchronisation initiale: ${e.toString()}',
      );
    }
  }


  /// Clears local data before initial sync
  Future<void> _clearLocalData() async {
    final db = await LocalDatabase.instance.database;
    
    // Clear clients and operations (but not sync_queue or sync_status)
    await db.delete('clients');
    await db.delete('operations');
    await db.delete('id_mapping');
  }

  /// Downloads all clients for the current user from PocketBase.
  /// Requirements: 9.1
  Future<List<Client>> _downloadClients() async {
    return await DatabaseService.instance.getClients();
  }

  /// Downloads the 100 most recent operations from PocketBase.
  /// Requirements: 9.2
  Future<List<Operation>> _downloadOperations() async {
    return await DatabaseService.instance.getOperations(
      limit: maxOperationsToDownload,
    );
  }

  /// Stores downloaded clients locally with syncStatus='synced'.
  /// Uses pbId as localId for synced items.
  /// Requirements: 9.3
  Future<void> _storeClients(List<Client> clients) async {
    final db = await LocalDatabase.instance.database;
    final batch = db.batch();

    for (final client in clients) {
      // Use pbId as localId for items downloaded from server
      final localClient = Client(
        id: client.id,
        localId: client.id, // pbId becomes localId
        pbId: client.id,    // Store original pbId
        name: client.name,
        phone: client.phone,
        balance: client.balance,
        userId: client.userId,
        createdAt: client.createdAt,
        updatedAt: client.updatedAt,
        syncStatus: 'synced',
      );

      batch.insert(
        'clients',
        localClient.toSQLite(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      // Save ID mapping for future reference
      batch.insert(
        'id_mapping',
        {
          'localId': client.id,
          'pbId': client.id,
          'entityType': 'client',
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  /// Stores downloaded operations locally with syncStatus='synced'.
  /// Uses pbId as localId for synced items.
  /// Requirements: 9.3
  Future<void> _storeOperations(List<Operation> operations) async {
    final db = await LocalDatabase.instance.database;
    final batch = db.batch();

    for (final operation in operations) {
      // Use pbId as localId for items downloaded from server
      // clientLocalId should reference the client's pbId (which is now also localId)
      final localOperation = Operation(
        id: operation.id,
        localId: operation.id,     // pbId becomes localId
        pbId: operation.id,        // Store original pbId
        clientId: operation.clientId,
        clientLocalId: operation.clientId, // Client's pbId is now also its localId
        type: operation.type,
        amount: operation.amount,
        isPaid: operation.isPaid,
        userId: operation.userId,
        createdAt: operation.createdAt,
        updatedAt: operation.updatedAt,
        syncStatus: 'synced',
      );

      batch.insert(
        'operations',
        localOperation.toSQLite(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      // Save ID mapping for future reference
      batch.insert(
        'id_mapping',
        {
          'localId': operation.id,
          'pbId': operation.id,
          'entityType': 'operation',
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }


  /// Calculates and stores initial balances after download.
  /// Requirements: 9.5
  Future<void> _calculateAndStoreBalances(
    List<Client> clients,
    List<Operation> operations,
  ) async {
    final db = await LocalDatabase.instance.database;

    // Calculate balances using BalanceCalculator
    final balances = BalanceCalculator.calculateAll(
      operations: operations,
      clients: clients,
    );

    // Update balances table
    await db.update(
      'balances',
      {
        'uvBalance': balances.uvBalance,
        'cashBalance': balances.cashBalance,
        'totalDebts': balances.totalDebts,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = 1',
    );
  }

  /// Checks if initial sync has been performed.
  /// Returns true if there are any clients or operations in local database.
  Future<bool> hasInitialSyncCompleted() async {
    final db = await LocalDatabase.instance.database;
    
    final clientCount = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM clients'),
    ) ?? 0;
    
    final operationCount = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM operations'),
    ) ?? 0;
    
    return clientCount > 0 || operationCount > 0;
  }

  /// Gets the local balances from the balances table.
  Future<BalanceResult> getLocalBalances() async {
    final db = await LocalDatabase.instance.database;
    
    final result = await db.query('balances', where: 'id = 1');
    
    if (result.isEmpty) {
      return const BalanceResult(
        uvBalance: 0,
        cashBalance: 0,
        totalDebts: 0,
      );
    }
    
    final row = result.first;
    return BalanceResult(
      uvBalance: (row['uvBalance'] as num?)?.toDouble() ?? 0,
      cashBalance: (row['cashBalance'] as num?)?.toDouble() ?? 0,
      totalDebts: (row['totalDebts'] as num?)?.toDouble() ?? 0,
    );
  }

  /// Updates local balances from server (called after successful sync).
  /// Requirements: 8.5
  Future<void> refreshBalancesFromServer() async {
    try {
      final serverBalances = await DatabaseService.instance.getAllBalances();
      final db = await LocalDatabase.instance.database;
      
      await db.update(
        'balances',
        {
          'uvBalance': serverBalances.uv,
          'cashBalance': serverBalances.cash,
          'totalDebts': serverBalances.debts,
          'updatedAt': DateTime.now().toIso8601String(),
        },
        where: 'id = 1',
      );
    } catch (e) {
      // Silently fail - local balances will be used
    }
  }
}
