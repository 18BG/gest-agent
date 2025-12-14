import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:pocketbase/pocketbase.dart';
import '../models/sync_action.dart';
import '../models/sync_status.dart';
import 'database_service.dart';
import 'id_mapping_service.dart';
import 'local_data_service.dart';
import 'local_database.dart';
import 'sync_queue_service.dart';

/// Moteur de synchronisation isolé
/// Gère la synchronisation en arrière-plan entre la base locale et PocketBase
/// Communique avec l'UI uniquement via la table sync_status
/// 
/// Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7
class SyncEngine {
  // Singleton instance
  static final SyncEngine _instance = SyncEngine._internal();
  static SyncEngine get instance => _instance;

  SyncEngine._internal();

  // Services
  final _syncQueue = SyncQueueService.instance;
  final _idMapping = IdMappingService.instance;
  final _localData = LocalDataService.instance;

  // State
  bool _isRunning = false;
  bool _isProcessing = false;
  Timer? _pollingTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  // Configuration
  static const Duration _pollingInterval = Duration(seconds: 5);
  static const int _maxRetries = 3;
  static const List<Duration> _retryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 5),
    Duration(seconds: 15),
  ];

  /// Démarre le moteur de synchronisation
  /// - Configure l'écoute de connectivité
  /// - Démarre le polling périodique de la queue
  /// Requirements: 4.1, 4.2
  void start() {
    if (_isRunning) return;
    _isRunning = true;

    // Setup connectivity listener
    _setupConnectivityListener();

    // Start periodic queue polling
    _startPolling();

    // Update status to listening
    _updateStatus(EngineState.listening);
  }

  /// Arrête le moteur de synchronisation
  void stop() {
    _isRunning = false;
    _pollingTimer?.cancel();
    _pollingTimer = null;
    _connectivitySubscription?.cancel();
    _connectivitySubscription = null;

    _updateStatus(EngineState.stopped);
  }

  /// Force une synchronisation immédiate
  /// Utilisé pour retry manuel après erreur
  Future<void> forceSync() async {
    if (!_isRunning) {
      start();
    }
    await _processQueue();
  }

  /// Configure l'écoute des changements de connectivité
  /// Requirements: 4.2
  void _setupConnectivityListener() {
    _connectivitySubscription?.cancel();
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      (List<ConnectivityResult> results) async {
        final isOnline = !results.contains(ConnectivityResult.none);
        
        // Update online status
        await _updateOnlineStatus(isOnline);

        // If we just came online, try to sync
        if (isOnline && _isRunning && !_isProcessing) {
          await _processQueue();
        }
      },
    );
  }

  /// Démarre le polling périodique de la queue
  /// Requirements: 4.1
  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(_pollingInterval, (_) async {
      if (_isRunning && !_isProcessing) {
        await _processQueue();
      }
    });
  }

  /// Traite la file de synchronisation en ordre FIFO
  /// Requirements: 3.2, 4.3
  Future<void> _processQueue() async {
    if (_isProcessing) return;
    _isProcessing = true;

    try {
      // Check if online
      final connectivityResult = await Connectivity().checkConnectivity();
      final isOnline = !connectivityResult.contains(ConnectivityResult.none);
      
      await _updateOnlineStatus(isOnline);

      if (!isOnline) {
        _isProcessing = false;
        return;
      }

      // Check token validity before processing
      final tokenValid = await _verifyToken();
      if (!tokenValid) {
        await _updateStatus(EngineState.stopped, tokenValid: false);
        _isProcessing = false;
        return;
      }

      // Compact queue before processing
      await _syncQueue.compact();

      // Get pending count
      final pendingCount = await _syncQueue.getPendingCount();
      if (pendingCount == 0) {
        await _updateStatus(EngineState.listening);
        _isProcessing = false;
        return;
      }

      // Update status to syncing
      await _updateStatus(
        EngineState.syncing,
        totalItems: pendingCount,
        currentItem: 0,
      );

      int processedCount = 0;

      // Process items in FIFO order
      while (_isRunning) {
        final item = await _syncQueue.peek();
        if (item == null) break;

        processedCount++;
        await _updateStatus(
          EngineState.syncing,
          currentItem: processedCount,
          totalItems: pendingCount,
        );

        final success = await _syncItem(item);
        
        if (success) {
          // Remove from queue on success
          if (item.id != null) {
            await _syncQueue.dequeue(item.id!);
          }
        } else {
          // Stop processing on failure (item stays at front)
          break;
        }
      }

      // Update final status
      final remainingCount = await _syncQueue.getPendingCount();
      if (remainingCount == 0) {
        await _updateStatus(
          EngineState.listening,
          lastSyncAt: DateTime.now(),
        );
      }
    } catch (e) {
      await _updateStatus(
        EngineState.error,
        lastError: e.toString(),
      );
    } finally {
      _isProcessing = false;
    }
  }


  /// Synchronise un élément individuel
  /// Requirements: 2.3, 2.4
  Future<bool> _syncItem(SyncAction item) async {
    try {
      switch (item.action) {
        case 'create':
          return await _handleCreate(item);
        case 'update':
          return await _handleUpdate(item);
        case 'delete':
          return await _handleDelete(item);
        default:
          // Unknown action, remove from queue
          return true;
      }
    } on ClientException catch (e) {
      return await _handleSyncError(item, e);
    } on SocketException catch (e) {
      return await _handleSyncError(item, e);
    } on TimeoutException catch (e) {
      return await _handleSyncError(item, e);
    } catch (e) {
      return await _handleSyncError(item, e);
    }
  }

  /// Gère la création d'un élément sur le serveur
  /// Requirements: 2.3
  Future<bool> _handleCreate(SyncAction item) async {
    final pb = DatabaseService.instance.pb;
    final collection = item.entityType == 'client' ? 'clients' : 'operations';

    // Prepare payload for PocketBase
    final payload = Map<String, dynamic>.from(item.payload);
    
    // Remove local-only fields
    payload.remove('localId');
    payload.remove('pbId');
    payload.remove('syncStatus');
    payload.remove('clientLocalId');

    // For operations, resolve clientPbId from clientLocalId
    if (item.entityType == 'operation') {
      final clientLocalId = item.payload['clientLocalId'] as String?;
      if (clientLocalId != null) {
        final clientPbId = await _idMapping.resolvePbId(clientLocalId);
        if (clientPbId != null) {
          payload['clientId'] = clientPbId;
        } else {
          // Client not yet synced, cannot sync this operation
          // This shouldn't happen due to FIFO ordering, but handle gracefully
          await _updateSyncActionError(
            item,
            'Client not yet synced: $clientLocalId',
          );
          return false;
        }
      }
    }

    // Map local field names to PocketBase field names
    if (item.entityType == 'client') {
      // balance -> totalDebt for PocketBase
      if (payload.containsKey('balance')) {
        payload['totalDebt'] = payload['balance'];
        payload.remove('balance');
      }
      // createdAt -> created (PocketBase handles this automatically)
      payload.remove('createdAt');
      payload.remove('updatedAt');
    } else {
      // For operations
      payload.remove('createdAt');
      payload.remove('updatedAt');
      // isPaid needs to be boolean for PocketBase
      if (payload['isPaid'] is int) {
        payload['isPaid'] = payload['isPaid'] == 1;
      }
    }

    // Create on server
    final record = await pb.collection(collection).create(body: payload);
    final pbId = record.id;

    // Save ID mapping
    await _idMapping.saveMapping(
      localId: item.localId,
      pbId: pbId,
      entityType: item.entityType,
    );

    // Update local record with pbId and synced status
    if (item.entityType == 'client') {
      await _localData.updateClientSyncStatus(item.localId, 'synced', pbId: pbId);
    } else {
      await _localData.updateOperationSyncStatus(item.localId, 'synced', pbId: pbId);
    }

    return true;
  }

  /// Gère la mise à jour d'un élément sur le serveur
  /// Requirements: 2.4
  Future<bool> _handleUpdate(SyncAction item) async {
    final pb = DatabaseService.instance.pb;
    final collection = item.entityType == 'client' ? 'clients' : 'operations';

    // Resolve pbId from localId
    String? pbId = item.payload['pbId'] as String?;
    pbId ??= await _idMapping.resolvePbId(item.localId);

    if (pbId == null) {
      // Item was never synced, treat as create
      return await _handleCreate(item);
    }

    // Prepare payload for PocketBase
    final payload = Map<String, dynamic>.from(item.payload);
    
    // Remove local-only fields
    payload.remove('localId');
    payload.remove('pbId');
    payload.remove('syncStatus');
    payload.remove('clientLocalId');

    // For operations, resolve clientPbId
    if (item.entityType == 'operation') {
      final clientLocalId = item.payload['clientLocalId'] as String?;
      if (clientLocalId != null) {
        final clientPbId = await _idMapping.resolvePbId(clientLocalId);
        if (clientPbId != null) {
          payload['clientId'] = clientPbId;
        }
      }
    }

    // Map local field names to PocketBase field names
    if (item.entityType == 'client') {
      if (payload.containsKey('balance')) {
        payload['totalDebt'] = payload['balance'];
        payload.remove('balance');
      }
      payload.remove('createdAt');
      payload.remove('updatedAt');
    } else {
      payload.remove('createdAt');
      payload.remove('updatedAt');
      if (payload['isPaid'] is int) {
        payload['isPaid'] = payload['isPaid'] == 1;
      }
    }

    // Update on server
    await pb.collection(collection).update(pbId, body: payload);

    // Update local record status
    if (item.entityType == 'client') {
      await _localData.updateClientSyncStatus(item.localId, 'synced');
    } else {
      await _localData.updateOperationSyncStatus(item.localId, 'synced');
    }

    return true;
  }

  /// Gère la suppression d'un élément sur le serveur
  Future<bool> _handleDelete(SyncAction item) async {
    final pb = DatabaseService.instance.pb;
    final collection = item.entityType == 'client' ? 'clients' : 'operations';

    // Get pbId from payload or mapping
    String? pbId = item.payload['pbId'] as String?;
    pbId ??= await _idMapping.resolvePbId(item.localId);

    if (pbId == null) {
      // Item was never synced, nothing to delete on server
      return true;
    }

    try {
      // Delete on server
      await pb.collection(collection).delete(pbId);
    } on ClientException catch (e) {
      // 404 means already deleted, which is fine
      if (e.statusCode != 404) {
        rethrow;
      }
    }

    // Remove ID mapping
    await _idMapping.deleteMapping(item.localId);

    return true;
  }


  /// Gère les erreurs de synchronisation avec retry exponential backoff
  /// Requirements: 4.4
  Future<bool> _handleSyncError(SyncAction item, dynamic error) async {
    final attempts = item.attempts + 1;
    final errorMessage = _getErrorMessage(error);

    // Check for auth errors (token expired)
    if (error is ClientException) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        // Token expired - stop engine
        await _updateStatus(
          EngineState.stopped,
          tokenValid: false,
          lastError: 'Session expirée',
        );
        return false;
      }
    }

    // Update attempt count
    final updatedItem = item.incrementAttempts(error: errorMessage);
    await _syncQueue.updateAction(updatedItem);

    // Check if max retries reached
    if (attempts >= _maxRetries) {
      await _updateStatus(
        EngineState.error,
        lastError: 'Échec après $_maxRetries tentatives: $errorMessage',
      );
      return false;
    }

    // Wait with exponential backoff before retry
    final delay = _retryDelays[attempts - 1];
    await Future.delayed(delay);

    // Retry
    return await _syncItem(updatedItem);
  }

  /// Extrait un message d'erreur lisible
  String _getErrorMessage(dynamic error) {
    if (error is ClientException) {
      if (error.statusCode == 0) {
        return 'Serveur inaccessible';
      }
      return 'Erreur serveur (${error.statusCode})';
    }
    if (error is SocketException) {
      return 'Pas de connexion internet';
    }
    if (error is TimeoutException) {
      return 'Timeout - serveur trop lent';
    }
    return error.toString();
  }

  /// Met à jour l'erreur d'une action de sync
  Future<void> _updateSyncActionError(SyncAction item, String error) async {
    final updatedItem = item.copyWith(lastError: error);
    await _syncQueue.updateAction(updatedItem);
  }

  /// Vérifie la validité du token d'authentification
  /// Requirements: 4.5, 10.2
  Future<bool> _verifyToken() async {
    try {
      final pb = DatabaseService.instance.pb;
      
      // Check if we have a valid auth store
      if (!pb.authStore.isValid) {
        return false;
      }

      // Try to refresh the token
      await pb.collection('users').authRefresh();
      return true;
    } on ClientException catch (e) {
      // 401/403 means token is invalid
      if (e.statusCode == 401 || e.statusCode == 403) {
        return false;
      }
      // Other errors (network) - assume token is still valid
      return true;
    } catch (e) {
      // Network errors - assume token is still valid
      return true;
    }
  }

  /// Met à jour le statut de synchronisation dans la base locale
  Future<void> _updateStatus(
    EngineState state, {
    int? pendingCount,
    int? currentItem,
    int? totalItems,
    bool? tokenValid,
    DateTime? lastSyncAt,
    String? lastError,
  }) async {
    try {
      final db = await LocalDatabase.instance.database;
      
      // Get current pending count if not provided
      final actualPendingCount = pendingCount ?? await _syncQueue.getPendingCount();

      final updates = <String, dynamic>{
        'engineState': state.name,
        'pendingCount': actualPendingCount,
        'updatedAt': DateTime.now().toIso8601String(),
      };

      if (currentItem != null) {
        updates['currentItem'] = currentItem;
      }
      if (totalItems != null) {
        updates['totalItems'] = totalItems;
      }
      if (tokenValid != null) {
        updates['tokenValid'] = tokenValid ? 1 : 0;
      }
      if (lastSyncAt != null) {
        updates['lastSyncAt'] = lastSyncAt.toIso8601String();
      }
      if (lastError != null) {
        updates['lastErrorAt'] = DateTime.now().toIso8601String();
        updates['lastErrorMessage'] = lastError;
      }

      await db.update(
        'sync_status',
        updates,
        where: 'id = 1',
      );
    } catch (e) {
      // Silently fail - status update is not critical
    }
  }

  /// Met à jour le statut online dans la base locale
  Future<void> _updateOnlineStatus(bool isOnline) async {
    try {
      final db = await LocalDatabase.instance.database;
      await db.update(
        'sync_status',
        {
          'isOnline': isOnline ? 1 : 0,
          'updatedAt': DateTime.now().toIso8601String(),
        },
        where: 'id = 1',
      );
    } catch (e) {
      // Silently fail
    }
  }

  /// Récupère le statut actuel de synchronisation
  Future<SyncStatus> getStatus() async {
    try {
      final db = await LocalDatabase.instance.database;
      final result = await db.query('sync_status', where: 'id = 1');
      
      if (result.isEmpty) {
        return SyncStatus.initial();
      }
      
      return SyncStatus.fromSQLite(result.first);
    } catch (e) {
      return SyncStatus.initial();
    }
  }

  /// Vérifie si le moteur est en cours d'exécution
  bool get isRunning => _isRunning;

  /// Vérifie si une synchronisation est en cours
  bool get isProcessing => _isProcessing;
}
