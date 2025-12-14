import 'package:sqflite/sqflite.dart';
import '../models/sync_action.dart';
import 'local_database.dart';

/// Service de gestion de la file de synchronisation FIFO
/// Gère l'ajout, la récupération et la suppression des actions de sync
class SyncQueueService {
  // Singleton instance
  static final SyncQueueService _instance = SyncQueueService._internal();
  static SyncQueueService get instance => _instance;

  SyncQueueService._internal();

  /// Ajoute une action à la file de synchronisation
  /// L'action sera traitée en ordre FIFO (oldest first)
  /// Requirements: 3.1
  Future<int> enqueue(SyncAction action) async {
    final db = await LocalDatabase.instance.database;
    
    final id = await db.insert(
      'sync_queue',
      action.toSQLite(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    
    // Update pending count in sync_status
    await _updatePendingCount(db);
    
    return id;
  }

  /// Récupère la prochaine action à traiter (FIFO - oldest first)
  /// Ne supprime pas l'action de la file
  /// Requirements: 3.2
  Future<SyncAction?> peek() async {
    final db = await LocalDatabase.instance.database;
    
    final results = await db.query(
      'sync_queue',
      orderBy: 'createdAt ASC, id ASC',
      limit: 1,
    );
    
    if (results.isEmpty) {
      return null;
    }
    
    return SyncAction.fromSQLite(results.first);
  }

  /// Supprime une action de la file après traitement réussi
  Future<void> dequeue(int id) async {
    final db = await LocalDatabase.instance.database;
    
    await db.delete(
      'sync_queue',
      where: 'id = ?',
      whereArgs: [id],
    );
    
    // Update pending count in sync_status
    await _updatePendingCount(db);
  }


  /// Retourne le nombre d'actions en attente de synchronisation
  Future<int> getPendingCount() async {
    final db = await LocalDatabase.instance.database;
    
    final result = await db.rawQuery('SELECT COUNT(*) as count FROM sync_queue');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Récupère toutes les actions en attente (pour debug/affichage)
  Future<List<SyncAction>> getAll() async {
    final db = await LocalDatabase.instance.database;
    
    final results = await db.query(
      'sync_queue',
      orderBy: 'createdAt ASC, id ASC',
    );
    
    return results.map((map) => SyncAction.fromSQLite(map)).toList();
  }

  /// Met à jour une action (ex: incrémenter attempts après échec)
  Future<void> updateAction(SyncAction action) async {
    if (action.id == null) return;
    
    final db = await LocalDatabase.instance.database;
    
    await db.update(
      'sync_queue',
      action.toSQLite(),
      where: 'id = ?',
      whereArgs: [action.id],
    );
  }

  /// Met à jour le compteur pendingCount dans sync_status
  Future<void> _updatePendingCount(Database db) async {
    final count = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM sync_queue'),
    ) ?? 0;
    
    await db.update(
      'sync_status',
      {
        'pendingCount': count,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = 1',
    );
  }

  /// Compacte la file en fusionnant CREATE+UPDATE et annulant CREATE+DELETE
  /// Requirements: 3.5, 3.6
  Future<void> compact() async {
    final db = await LocalDatabase.instance.database;
    
    // Get all actions grouped by localId and entityType
    final actions = await getAll();
    
    if (actions.isEmpty) return;
    
    // Group actions by (entityType, localId)
    final Map<String, List<SyncAction>> grouped = {};
    for (final action in actions) {
      final key = '${action.entityType}:${action.localId}';
      grouped.putIfAbsent(key, () => []);
      grouped[key]!.add(action);
    }
    
    // Process each group
    for (final entry in grouped.entries) {
      final groupActions = entry.value;
      if (groupActions.length <= 1) continue;
      
      // Sort by createdAt to ensure correct order
      groupActions.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      
      await _compactGroup(db, groupActions);
    }
    
    // Update pending count after compaction
    await _updatePendingCount(db);
  }

  /// Compacte un groupe d'actions pour le même localId
  Future<void> _compactGroup(Database db, List<SyncAction> actions) async {
    if (actions.isEmpty) return;
    
    final first = actions.first;
    final last = actions.last;
    
    // Case 1: CREATE followed by DELETE - cancel both (Requirement 3.6)
    if (first.isCreate && last.isDelete) {
      // Delete all actions in this group
      for (final action in actions) {
        if (action.id != null) {
          await db.delete('sync_queue', where: 'id = ?', whereArgs: [action.id]);
        }
      }
      return;
    }
    
    // Case 2: CREATE followed by UPDATE(s) - merge into single CREATE (Requirement 3.5)
    if (first.isCreate) {
      // Find all UPDATEs after the CREATE
      final updates = actions.where((a) => a.isUpdate).toList();
      
      if (updates.isNotEmpty) {
        // Get the latest payload from the last UPDATE
        final latestPayload = updates.last.payload;
        
        // Update the CREATE with the latest payload
        await db.update(
          'sync_queue',
          {'payload': SyncAction(
            entityType: first.entityType,
            action: first.action,
            localId: first.localId,
            payload: latestPayload,
            createdAt: first.createdAt,
          ).toSQLite()['payload']},
          where: 'id = ?',
          whereArgs: [first.id],
        );
        
        // Delete all UPDATE actions
        for (final update in updates) {
          if (update.id != null) {
            await db.delete('sync_queue', where: 'id = ?', whereArgs: [update.id]);
          }
        }
      }
    }
  }
}
