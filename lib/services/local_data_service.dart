import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../models/client.dart';
import '../models/operation.dart';
import '../models/sync_action.dart';
import 'local_database.dart';
import 'sync_queue_service.dart';

/// Service de gestion des données locales (offline-first)
/// Gère les opérations CRUD sur les clients et opérations en local
/// avec synchronisation automatique via la file sync_queue
class LocalDataService {
  // Singleton instance
  static final LocalDataService _instance = LocalDataService._internal();
  static LocalDataService get instance => _instance;

  LocalDataService._internal();

  final _uuid = const Uuid();

  // ============================================
  // CLIENTS CRUD
  // ============================================

  /// Crée un nouveau client en local
  /// - Génère un localId (UUID) automatiquement
  /// - Ajoute une entrée CREATE à la sync_queue
  /// Requirements: 6.1
  Future<Client> createClient(Client client) async {
    final db = await LocalDatabase.instance.database;
    
    // Generate unique localId
    final localId = _uuid.v4();
    final now = DateTime.now();
    
    // Create client with local fields
    final localClient = Client(
      id: localId,
      localId: localId,
      pbId: null,
      name: client.name,
      phone: client.phone,
      balance: client.balance,
      userId: client.userId,
      createdAt: now,
      updatedAt: null,
      syncStatus: 'pending',
    );
    
    // Insert into local database
    await db.insert(
      'clients',
      localClient.toSQLite(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    
    // Add to sync queue
    await SyncQueueService.instance.enqueue(SyncAction(
      entityType: 'client',
      action: 'create',
      localId: localId,
      payload: localClient.toSQLite(),
      createdAt: now,
    ));
    
    return localClient;
  }

  /// Récupère tous les clients de l'utilisateur depuis la base locale
  /// Triés par balance décroissante (plus grande dette en premier)
  /// Requirements: 6.2
  Future<List<Client>> getClients({String? userId}) async {
    final db = await LocalDatabase.instance.database;
    
    List<Map<String, dynamic>> results;
    
    if (userId != null) {
      results = await db.query(
        'clients',
        where: 'userId = ?',
        whereArgs: [userId],
        orderBy: 'balance DESC',
      );
    } else {
      results = await db.query(
        'clients',
        orderBy: 'balance DESC',
      );
    }
    
    return results.map((map) => Client.fromSQLite(map)).toList();
  }

  /// Récupère un client par son localId
  Future<Client?> getClient(String localId) async {
    final db = await LocalDatabase.instance.database;
    
    final results = await db.query(
      'clients',
      where: 'localId = ?',
      whereArgs: [localId],
      limit: 1,
    );
    
    if (results.isEmpty) {
      return null;
    }
    
    return Client.fromSQLite(results.first);
  }

  /// Met à jour un client existant en local
  /// - Met à jour la base locale
  /// - Ajoute une entrée UPDATE à la sync_queue
  /// Requirements: 6.3
  Future<Client> updateClient(Client client) async {
    final db = await LocalDatabase.instance.database;
    final now = DateTime.now();
    
    // Update with new timestamp and pending status
    final updatedClient = client.copyWith(
      updatedAt: now,
      syncStatus: 'pending',
    );
    
    // Update in local database
    await db.update(
      'clients',
      updatedClient.toSQLite(),
      where: 'localId = ?',
      whereArgs: [client.localId],
    );
    
    // Add to sync queue
    await SyncQueueService.instance.enqueue(SyncAction(
      entityType: 'client',
      action: 'update',
      localId: client.localId,
      payload: updatedClient.toSQLite(),
      createdAt: now,
    ));
    
    return updatedClient;
  }


  /// Supprime un client en local
  /// - Vérifie qu'il n'y a pas d'opérations liées
  /// - Ajoute une entrée DELETE à la sync_queue
  /// Requirements: 6.4
  /// 
  /// Throws [ClientHasOperationsException] if client has existing operations
  Future<void> deleteClient(String localId) async {
    final db = await LocalDatabase.instance.database;
    
    // Check for existing operations linked to this client
    final operationsCount = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM operations WHERE clientLocalId = ?',
        [localId],
      ),
    ) ?? 0;
    
    if (operationsCount > 0) {
      throw ClientHasOperationsException(
        'Impossible de supprimer ce client car il a $operationsCount opération(s) associée(s).',
      );
    }
    
    // Get client data before deletion for sync payload
    final client = await getClient(localId);
    if (client == null) {
      throw ClientNotFoundException('Client non trouvé: $localId');
    }
    
    final now = DateTime.now();
    
    // Delete from local database
    await db.delete(
      'clients',
      where: 'localId = ?',
      whereArgs: [localId],
    );
    
    // Add to sync queue (only if client was synced to server)
    // If pbId is null, the client was never synced, so no need to delete on server
    if (client.pbId != null) {
      await SyncQueueService.instance.enqueue(SyncAction(
        entityType: 'client',
        action: 'delete',
        localId: localId,
        payload: {'pbId': client.pbId},
        createdAt: now,
      ));
    }
  }

  /// Met à jour le solde d'un client
  /// Utilisé lors de la création/modification/suppression d'opérations
  Future<void> updateClientBalance(String localId, double newBalance) async {
    final db = await LocalDatabase.instance.database;
    final now = DateTime.now();
    
    await db.update(
      'clients',
      {
        'balance': newBalance,
        'updatedAt': now.toIso8601String(),
        'syncStatus': 'pending',
      },
      where: 'localId = ?',
      whereArgs: [localId],
    );
    
    // Get updated client for sync queue
    final client = await getClient(localId);
    if (client != null) {
      await SyncQueueService.instance.enqueue(SyncAction(
        entityType: 'client',
        action: 'update',
        localId: localId,
        payload: client.toSQLite(),
        createdAt: now,
      ));
    }
  }

  /// Recherche des clients par nom ou téléphone
  Future<List<Client>> searchClients(String query, {String? userId}) async {
    final db = await LocalDatabase.instance.database;
    final searchPattern = '%$query%';
    
    String whereClause = '(name LIKE ? OR phone LIKE ?)';
    List<dynamic> whereArgs = [searchPattern, searchPattern];
    
    if (userId != null) {
      whereClause = 'userId = ? AND $whereClause';
      whereArgs = [userId, ...whereArgs];
    }
    
    final results = await db.query(
      'clients',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'balance DESC',
    );
    
    return results.map((map) => Client.fromSQLite(map)).toList();
  }

  /// Compte le nombre de clients en attente de synchronisation
  Future<int> getPendingClientsCount({String? userId}) async {
    final db = await LocalDatabase.instance.database;
    
    String query = 'SELECT COUNT(*) FROM clients WHERE syncStatus = ?';
    List<dynamic> args = ['pending'];
    
    if (userId != null) {
      query = 'SELECT COUNT(*) FROM clients WHERE syncStatus = ? AND userId = ?';
      args = ['pending', userId];
    }
    
    return Sqflite.firstIntValue(await db.rawQuery(query, args)) ?? 0;
  }

  /// Met à jour le statut de synchronisation d'un client
  Future<void> updateClientSyncStatus(
    String localId, 
    String syncStatus, 
    {String? pbId}
  ) async {
    final db = await LocalDatabase.instance.database;
    
    final updates = <String, dynamic>{
      'syncStatus': syncStatus,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    
    if (pbId != null) {
      updates['pbId'] = pbId;
    }
    
    await db.update(
      'clients',
      updates,
      where: 'localId = ?',
      whereArgs: [localId],
    );
  }

  // ============================================
  // OPERATIONS CRUD
  // ============================================

  /// Crée une nouvelle opération en local
  /// - Génère un localId (UUID) automatiquement
  /// - Met à jour le solde du client si applicable
  /// - Ajoute une entrée CREATE à la sync_queue
  /// Requirements: 7.1, 7.2, 7.3
  Future<Operation> createOperation(Operation operation) async {
    final db = await LocalDatabase.instance.database;
    
    // Generate unique localId
    final localId = _uuid.v4();
    final now = DateTime.now();
    
    // Create operation with local fields
    final localOperation = Operation(
      id: localId,
      localId: localId,
      pbId: null,
      clientId: operation.clientId,
      clientLocalId: operation.clientLocalId ?? operation.clientId,
      type: operation.type,
      amount: operation.amount,
      isPaid: operation.isPaid,
      userId: operation.userId,
      createdAt: now,
      updatedAt: null,
      syncStatus: 'pending',
    );
    
    // Insert into local database
    await db.insert(
      'operations',
      localOperation.toSQLite(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    
    // Update client balance if operation has a client
    if (localOperation.clientLocalId != null) {
      await _adjustClientBalanceForOperation(localOperation, reverse: false);
    }
    
    // Add to sync queue
    await SyncQueueService.instance.enqueue(SyncAction(
      entityType: 'operation',
      action: 'create',
      localId: localId,
      payload: localOperation.toSQLite(),
      createdAt: now,
    ));
    
    return localOperation;
  }

  /// Ajuste le solde du client en fonction de l'opération
  /// - Non-paid operations: +amount (client doit plus)
  /// - paiementClient: -amount (client paie sa dette)
  /// Requirements: 7.2, 7.3
  Future<void> _adjustClientBalanceForOperation(
    Operation operation, {
    required bool reverse,
  }) async {
    if (operation.clientLocalId == null) return;
    
    final client = await getClient(operation.clientLocalId!);
    if (client == null) return;
    
    double adjustment = _calculateBalanceAdjustment(operation);
    
    // Reverse the adjustment if we're undoing an operation
    if (reverse) {
      adjustment = -adjustment;
    }
    
    final newBalance = client.balance + adjustment;
    
    // Update client balance directly without adding to sync queue
    // (the operation itself will be synced, server will recalculate)
    final db = await LocalDatabase.instance.database;
    await db.update(
      'clients',
      {
        'balance': newBalance,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'localId = ?',
      whereArgs: [operation.clientLocalId],
    );
  }

  /// Calcule l'ajustement de solde pour une opération
  /// - paiementClient: -amount (réduit la dette du client)
  /// - Non-paid operations avec client: +amount (augmente la dette)
  double _calculateBalanceAdjustment(Operation operation) {
    // paiementClient reduces client debt
    if (operation.type == OperationType.paiementClient) {
      return -operation.amount;
    }
    
    // Non-paid operations with client increase debt
    // (client owes more because they didn't pay)
    if (!operation.isPaid && operation.clientLocalId != null) {
      return operation.amount;
    }
    
    // Paid operations don't affect client balance
    return 0;
  }

  /// Récupère les opérations depuis la base locale
  /// Triées par date de création décroissante (plus récentes en premier)
  Future<List<Operation>> getOperations({
    String? userId,
    String? clientLocalId,
    int limit = 100,
  }) async {
    final db = await LocalDatabase.instance.database;
    
    String? whereClause;
    List<dynamic> whereArgs = [];
    
    if (userId != null && clientLocalId != null) {
      whereClause = 'userId = ? AND clientLocalId = ?';
      whereArgs = [userId, clientLocalId];
    } else if (userId != null) {
      whereClause = 'userId = ?';
      whereArgs = [userId];
    } else if (clientLocalId != null) {
      whereClause = 'clientLocalId = ?';
      whereArgs = [clientLocalId];
    }
    
    final results = await db.query(
      'operations',
      where: whereClause,
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'createdAt DESC',
      limit: limit,
    );
    
    return results.map((map) => Operation.fromSQLite(map)).toList();
  }

  /// Récupère une opération par son localId
  Future<Operation?> getOperation(String localId) async {
    final db = await LocalDatabase.instance.database;
    
    final results = await db.query(
      'operations',
      where: 'localId = ?',
      whereArgs: [localId],
      limit: 1,
    );
    
    if (results.isEmpty) {
      return null;
    }
    
    return Operation.fromSQLite(results.first);
  }

  /// Met à jour une opération existante en local
  /// - Recalcule les ajustements de solde client
  /// - Ajoute une entrée UPDATE à la sync_queue
  /// Requirements: 7.4
  Future<Operation> updateOperation(Operation operation) async {
    final db = await LocalDatabase.instance.database;
    final now = DateTime.now();
    
    // Get the old operation to reverse its balance effect
    final oldOperation = await getOperation(operation.localId);
    if (oldOperation == null) {
      throw OperationNotFoundException('Opération non trouvée: ${operation.localId}');
    }
    
    // Reverse old balance effect
    if (oldOperation.clientLocalId != null) {
      await _adjustClientBalanceForOperation(oldOperation, reverse: true);
    }
    
    // Update with new timestamp and pending status
    final updatedOperation = operation.copyWith(
      updatedAt: now,
      syncStatus: 'pending',
    );
    
    // Update in local database
    await db.update(
      'operations',
      updatedOperation.toSQLite(),
      where: 'localId = ?',
      whereArgs: [operation.localId],
    );
    
    // Apply new balance effect
    if (updatedOperation.clientLocalId != null) {
      await _adjustClientBalanceForOperation(updatedOperation, reverse: false);
    }
    
    // Add to sync queue
    await SyncQueueService.instance.enqueue(SyncAction(
      entityType: 'operation',
      action: 'update',
      localId: operation.localId,
      payload: updatedOperation.toSQLite(),
      createdAt: now,
    ));
    
    return updatedOperation;
  }

  /// Supprime une opération en local
  /// - Inverse l'effet sur le solde client
  /// - Ajoute une entrée DELETE à la sync_queue
  /// Requirements: 7.5
  Future<void> deleteOperation(String localId) async {
    final db = await LocalDatabase.instance.database;
    
    // Get operation data before deletion
    final operation = await getOperation(localId);
    if (operation == null) {
      throw OperationNotFoundException('Opération non trouvée: $localId');
    }
    
    final now = DateTime.now();
    
    // Reverse balance effect before deletion
    if (operation.clientLocalId != null) {
      await _adjustClientBalanceForOperation(operation, reverse: true);
    }
    
    // Delete from local database
    await db.delete(
      'operations',
      where: 'localId = ?',
      whereArgs: [localId],
    );
    
    // Add to sync queue (only if operation was synced to server)
    if (operation.pbId != null) {
      await SyncQueueService.instance.enqueue(SyncAction(
        entityType: 'operation',
        action: 'delete',
        localId: localId,
        payload: {'pbId': operation.pbId},
        createdAt: now,
      ));
    }
  }

  /// Compte le nombre d'opérations en attente de synchronisation
  Future<int> getPendingOperationsCount({String? userId}) async {
    final db = await LocalDatabase.instance.database;
    
    String query = 'SELECT COUNT(*) FROM operations WHERE syncStatus = ?';
    List<dynamic> args = ['pending'];
    
    if (userId != null) {
      query = 'SELECT COUNT(*) FROM operations WHERE syncStatus = ? AND userId = ?';
      args = ['pending', userId];
    }
    
    return Sqflite.firstIntValue(await db.rawQuery(query, args)) ?? 0;
  }

  /// Met à jour le statut de synchronisation d'une opération
  Future<void> updateOperationSyncStatus(
    String localId,
    String syncStatus, {
    String? pbId,
  }) async {
    final db = await LocalDatabase.instance.database;
    
    final updates = <String, dynamic>{
      'syncStatus': syncStatus,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    
    if (pbId != null) {
      updates['pbId'] = pbId;
    }
    
    await db.update(
      'operations',
      updates,
      where: 'localId = ?',
      whereArgs: [localId],
    );
  }
}

/// Exception levée quand on tente de supprimer un client avec des opérations
class ClientHasOperationsException implements Exception {
  final String message;
  ClientHasOperationsException(this.message);
  
  @override
  String toString() => message;
}

/// Exception levée quand un client n'est pas trouvé
class ClientNotFoundException implements Exception {
  final String message;
  ClientNotFoundException(this.message);
  
  @override
  String toString() => message;
}

/// Exception levée quand une opération n'est pas trouvée
class OperationNotFoundException implements Exception {
  final String message;
  OperationNotFoundException(this.message);
  
  @override
  String toString() => message;
}
