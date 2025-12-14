import 'package:sqflite/sqflite.dart';
import 'local_database.dart';

/// Service for managing ID mappings between local UUIDs and PocketBase IDs.
/// 
/// When items are created offline, they get a local UUID. After successful
/// sync with PocketBase, we store the mapping (localId → pbId) so that
/// related items can resolve their foreign keys during sync.
class IdMappingService {
  // Singleton instance
  static final IdMappingService _instance = IdMappingService._internal();
  static IdMappingService get instance => _instance;

  IdMappingService._internal();

  /// Saves a mapping between a local ID and a PocketBase ID.
  /// 
  /// Called after a successful sync of a client or operation.
  /// Uses INSERT OR REPLACE to handle updates if mapping already exists.
  /// 
  /// [localId] - The local UUID generated when item was created offline
  /// [pbId] - The PocketBase ID received after successful sync
  /// [entityType] - The type of entity ('client' or 'operation')
  Future<void> saveMapping({
    required String localId,
    required String pbId,
    required String entityType,
  }) async {
    final db = await LocalDatabase.instance.database;
    
    await db.insert(
      'id_mapping',
      {
        'localId': localId,
        'pbId': pbId,
        'entityType': entityType,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Resolves a PocketBase ID from a local ID.
  /// 
  /// Used when syncing operations that reference clients by localId.
  /// Returns null if no mapping exists (client not yet synced).
  /// 
  /// [localId] - The local UUID to resolve
  /// Returns the PocketBase ID if found, null otherwise
  Future<String?> resolvePbId(String localId) async {
    final db = await LocalDatabase.instance.database;
    
    final result = await db.query(
      'id_mapping',
      columns: ['pbId'],
      where: 'localId = ?',
      whereArgs: [localId],
      limit: 1,
    );
    
    if (result.isEmpty) {
      return null;
    }
    
    return result.first['pbId'] as String?;
  }

  /// Resolves a local ID from a PocketBase ID.
  /// 
  /// Used when downloading data from server to find local references.
  /// Returns null if no mapping exists.
  /// 
  /// [pbId] - The PocketBase ID to resolve
  /// Returns the local ID if found, null otherwise
  Future<String?> resolveLocalId(String pbId) async {
    final db = await LocalDatabase.instance.database;
    
    final result = await db.query(
      'id_mapping',
      columns: ['localId'],
      where: 'pbId = ?',
      whereArgs: [pbId],
      limit: 1,
    );
    
    if (result.isEmpty) {
      return null;
    }
    
    return result.first['localId'] as String?;
  }

  /// Checks if a mapping exists for a given local ID.
  /// 
  /// [localId] - The local UUID to check
  /// Returns true if a mapping exists, false otherwise
  Future<bool> hasMapping(String localId) async {
    final pbId = await resolvePbId(localId);
    return pbId != null;
  }

  /// Deletes a mapping by local ID.
  /// 
  /// Called when an item is deleted locally before being synced.
  /// 
  /// [localId] - The local UUID of the mapping to delete
  Future<void> deleteMapping(String localId) async {
    final db = await LocalDatabase.instance.database;
    
    await db.delete(
      'id_mapping',
      where: 'localId = ?',
      whereArgs: [localId],
    );
  }

  /// Gets all mappings for a specific entity type.
  /// 
  /// Useful for debugging or bulk operations.
  /// 
  /// [entityType] - The type of entity ('client' or 'operation')
  /// Returns a map of localId → pbId
  Future<Map<String, String>> getMappingsByType(String entityType) async {
    final db = await LocalDatabase.instance.database;
    
    final result = await db.query(
      'id_mapping',
      where: 'entityType = ?',
      whereArgs: [entityType],
    );
    
    return Map.fromEntries(
      result.map((row) => MapEntry(
        row['localId'] as String,
        row['pbId'] as String,
      )),
    );
  }
}
