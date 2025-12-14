import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

/// Service de base de données locale SQLite
/// Gère le stockage offline et la synchronisation
class LocalDatabase {
  // Singleton instance
  static final LocalDatabase _instance = LocalDatabase._internal();
  static LocalDatabase get instance => _instance;

  LocalDatabase._internal();

  Database? _db;
  static const String _databaseName = 'gest_agent.db';
  static const int _databaseVersion = 1;

  /// Initialise la base de données SQLite
  Future<void> init() async {
    if (_db != null) return;

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, _databaseName);

    _db = await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: _createTables,
      onUpgrade: _onUpgrade,
    );

    // Ensure sync_status has initial row
    await _ensureSyncStatusRow();
    // Ensure balances has initial row
    await _ensureBalancesRow();
  }

  /// Getter pour accéder à la base de données
  Future<Database> get database async {
    if (_db == null) {
      await init();
    }
    return _db!;
  }

  /// Crée toutes les tables nécessaires
  Future<void> _createTables(Database db, int version) async {
    // Clients table
    await db.execute('''
      CREATE TABLE clients (
        localId TEXT PRIMARY KEY,
        pbId TEXT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        balance REAL DEFAULT 0,
        userId TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        updatedAt TEXT,
        syncStatus TEXT DEFAULT 'pending'
      )
    ''');

    // Operations table
    await db.execute('''
      CREATE TABLE operations (
        localId TEXT PRIMARY KEY,
        pbId TEXT,
        clientLocalId TEXT,
        type TEXT NOT NULL,
        amount REAL NOT NULL,
        isPaid INTEGER NOT NULL,
        userId TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        updatedAt TEXT,
        syncStatus TEXT DEFAULT 'pending',
        FOREIGN KEY (clientLocalId) REFERENCES clients(localId)
      )
    ''');

    // Sync queue (FIFO)
    await db.execute('''
      CREATE TABLE sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entityType TEXT NOT NULL,
        action TEXT NOT NULL,
        localId TEXT NOT NULL,
        payload TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        attempts INTEGER DEFAULT 0,
        lastError TEXT
      )
    ''');

    // ID mapping for sync
    await db.execute('''
      CREATE TABLE id_mapping (
        localId TEXT PRIMARY KEY,
        pbId TEXT NOT NULL,
        entityType TEXT NOT NULL
      )
    ''');

    // Sync status (single row)
    await db.execute('''
      CREATE TABLE sync_status (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        engineState TEXT DEFAULT 'idle',
        pendingCount INTEGER DEFAULT 0,
        currentItem INTEGER DEFAULT 0,
        totalItems INTEGER DEFAULT 0,
        isOnline INTEGER DEFAULT 0,
        tokenValid INTEGER DEFAULT 1,
        lastSyncAt TEXT,
        lastErrorAt TEXT,
        lastErrorMessage TEXT,
        updatedAt TEXT
      )
    ''');

    // Local balances cache
    await db.execute('''
      CREATE TABLE balances (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        uvBalance REAL DEFAULT 0,
        cashBalance REAL DEFAULT 0,
        totalDebts REAL DEFAULT 0,
        updatedAt TEXT
      )
    ''');

    // Create indexes for better query performance
    await db.execute('CREATE INDEX idx_clients_userId ON clients(userId)');
    await db.execute('CREATE INDEX idx_clients_syncStatus ON clients(syncStatus)');
    await db.execute('CREATE INDEX idx_operations_userId ON operations(userId)');
    await db.execute('CREATE INDEX idx_operations_clientLocalId ON operations(clientLocalId)');
    await db.execute('CREATE INDEX idx_operations_syncStatus ON operations(syncStatus)');
    await db.execute('CREATE INDEX idx_sync_queue_createdAt ON sync_queue(createdAt)');
    await db.execute('CREATE INDEX idx_id_mapping_pbId ON id_mapping(pbId)');
  }

  /// Gère les migrations de version
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Future migrations will be handled here
  }

  /// Assure qu'une ligne existe dans sync_status
  Future<void> _ensureSyncStatusRow() async {
    final db = await database;
    final result = await db.query('sync_status', where: 'id = 1');
    if (result.isEmpty) {
      await db.insert('sync_status', {
        'id': 1,
        'engineState': 'idle',
        'pendingCount': 0,
        'currentItem': 0,
        'totalItems': 0,
        'isOnline': 0,
        'tokenValid': 1,
        'updatedAt': DateTime.now().toIso8601String(),
      });
    }
  }

  /// Assure qu'une ligne existe dans balances
  Future<void> _ensureBalancesRow() async {
    final db = await database;
    final result = await db.query('balances', where: 'id = 1');
    if (result.isEmpty) {
      await db.insert('balances', {
        'id': 1,
        'uvBalance': 0.0,
        'cashBalance': 0.0,
        'totalDebts': 0.0,
        'updatedAt': DateTime.now().toIso8601String(),
      });
    }
  }

  /// Efface toutes les données locales (appelé lors du logout)
  Future<void> clearAll() async {
    final db = await database;
    
    // Delete all data from tables
    await db.delete('clients');
    await db.delete('operations');
    await db.delete('sync_queue');
    await db.delete('id_mapping');
    
    // Reset sync_status to initial state
    await db.update('sync_status', {
      'engineState': 'idle',
      'pendingCount': 0,
      'currentItem': 0,
      'totalItems': 0,
      'isOnline': 0,
      'tokenValid': 1,
      'lastSyncAt': null,
      'lastErrorAt': null,
      'lastErrorMessage': null,
      'updatedAt': DateTime.now().toIso8601String(),
    }, where: 'id = 1');
    
    // Reset balances to zero
    await db.update('balances', {
      'uvBalance': 0.0,
      'cashBalance': 0.0,
      'totalDebts': 0.0,
      'updatedAt': DateTime.now().toIso8601String(),
    }, where: 'id = 1');
  }

  /// Gets the local balances from the balances table
  /// Requirements: 8.1 - Read balances from local database
  Future<({double uvBalance, double cashBalance, double totalDebts})> getBalances() async {
    final db = await database;
    final result = await db.query('balances', where: 'id = 1');
    
    if (result.isEmpty) {
      return (uvBalance: 0.0, cashBalance: 0.0, totalDebts: 0.0);
    }
    
    final row = result.first;
    return (
      uvBalance: (row['uvBalance'] as num?)?.toDouble() ?? 0.0,
      cashBalance: (row['cashBalance'] as num?)?.toDouble() ?? 0.0,
      totalDebts: (row['totalDebts'] as num?)?.toDouble() ?? 0.0,
    );
  }

  /// Updates the local balances in the balances table
  /// Requirements: 8.1 - Update balances in local database
  Future<void> updateBalances({
    double? uvBalance,
    double? cashBalance,
    double? totalDebts,
  }) async {
    final db = await database;
    final updates = <String, dynamic>{
      'updatedAt': DateTime.now().toIso8601String(),
    };
    
    if (uvBalance != null) updates['uvBalance'] = uvBalance;
    if (cashBalance != null) updates['cashBalance'] = cashBalance;
    if (totalDebts != null) updates['totalDebts'] = totalDebts;
    
    await db.update('balances', updates, where: 'id = 1');
  }

  /// Ferme la connexion à la base de données
  Future<void> close() async {
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
  }
}
