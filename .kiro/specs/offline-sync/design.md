# Design Document - Offline Sync

## Overview

Cette fonctionnalité transforme Gest'Agent en application offline-first avec synchronisation automatique. L'architecture repose sur une base SQLite locale, une file FIFO pour les changements, et un SyncEngine isolé qui communique avec l'UI uniquement via une table de statut.

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                         APPLICATION                              │
│  ┌──────────┐  ┌──────────┐  ┌──────────────────┐               │
│  │ Screens  │  │Providers │  │ LocalDataService │               │
│  └────┬─────┘  └────┬─────┘  └────────┬─────────┘               │
│       └─────────────┴─────────────────┘                          │
│                         │                                        │
│                         ▼                                        │
│              ┌─────────────────────┐                             │
│              │   LocalDatabase     │                             │
│              │      (SQLite)       │                             │
│              │  ┌───────────────┐  │                             │
│              │  │ clients       │  │                             │
│              │  │ operations    │  │                             │
│              │  │ sync_queue    │  │                             │
│              │  │ id_mapping    │  │                             │
│              │  │ sync_status ◄─┼──┼── UI polls here             │
│              │  │ balances      │  │                             │
│              │  └───────────────┘  │                             │
│              └──────────┬──────────┘                             │
└─────────────────────────┼────────────────────────────────────────┘
                          │
      ════════════════════╪════════════════════ (Isolation)
                          │
┌─────────────────────────┼────────────────────────────────────────┐
│                         ▼                                        │
│              ┌─────────────────────┐                             │
│              │    SYNC ENGINE      │  ← Isolated background      │
│              │  - Network listener │                             │
│              │  - Queue processor  │                             │
│              │  - Retry logic      │                             │
│              └──────────┬──────────┘                             │
│                         ▼                                        │
│              ┌─────────────────────┐                             │
│              │     PocketBase      │                             │
│              └─────────────────────┘                             │
└──────────────────────────────────────────────────────────────────┘
```

## Components and Interfaces

### 1. LocalDatabase (lib/services/local_database.dart)

```dart
class LocalDatabase {
  static final LocalDatabase instance = LocalDatabase._();
  Database? _db;
  
  Future<void> init() async;
  Future<Database> get database async;
  Future<void> clearAll() async;
  
  // Tables
  Future<void> _createTables(Database db) async;
}
```

### 2. LocalDataService (lib/services/local_data_service.dart)

```dart
class LocalDataService {
  // Clients CRUD
  Future<Client> createClient(Client client) async;
  Future<List<Client>> getClients() async;
  Future<Client> updateClient(Client client) async;
  Future<void> deleteClient(String localId) async;
  
  // Operations CRUD
  Future<Operation> createOperation(Operation op) async;
  Future<List<Operation>> getOperations({int limit = 100}) async;
  Future<Operation> updateOperation(Operation op) async;
  Future<void> deleteOperation(String localId) async;
  
  // Balances
  Future<Balances> getBalances() async;
  Future<void> adjustBalances(Operation op, {bool reverse = false}) async;
}
```

### 3. SyncQueueService (lib/services/sync_queue_service.dart)

```dart
class SyncQueueService {
  Future<void> enqueue(SyncAction action) async;
  Future<SyncAction?> peek() async;
  Future<void> dequeue(int id) async;
  Future<int> getPendingCount() async;
  Future<void> compact() async;
}

class SyncAction {
  final int? id;
  final String entityType;  // 'client', 'operation'
  final String action;      // 'create', 'update', 'delete'
  final String localId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
}
```

### 4. SyncEngine (lib/services/sync_engine.dart)

```dart
class SyncEngine {
  static final SyncEngine instance = SyncEngine._();
  
  void start();
  void stop();
  Future<void> forceSync() async;
  
  // Internal
  Future<void> _processQueue() async;
  Future<bool> _syncItem(SyncAction item) async;
  Future<void> _updateStatus(SyncStatus status) async;
  Future<String?> _resolveClientPbId(String localId) async;
}

enum EngineState { idle, listening, syncing, error, stopped }
```

### 5. SyncStatusProvider (lib/providers/sync_status_provider.dart)

```dart
final syncStatusProvider = StreamProvider<SyncStatus>((ref) {
  return Stream.periodic(Duration(seconds: 2), (_) async {
    return await LocalDatabase.instance.getSyncStatus();
  }).asyncMap((f) => f);
});

class SyncStatus {
  final EngineState engineState;
  final int pendingCount;
  final int currentItem;
  final int totalItems;
  final bool isOnline;
  final bool tokenValid;
  final DateTime? lastSyncAt;
  final String? lastError;
}
```

## Data Models

### SQLite Schema

```sql
-- Clients table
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
);

-- Operations table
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
);

-- Sync queue (FIFO)
CREATE TABLE sync_queue (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  entityType TEXT NOT NULL,
  action TEXT NOT NULL,
  localId TEXT NOT NULL,
  payload TEXT NOT NULL,
  createdAt TEXT NOT NULL,
  attempts INTEGER DEFAULT 0,
  lastError TEXT
);

-- ID mapping for sync
CREATE TABLE id_mapping (
  localId TEXT PRIMARY KEY,
  pbId TEXT NOT NULL,
  entityType TEXT NOT NULL
);

-- Sync status (single row)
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
);

-- Local balances cache
CREATE TABLE balances (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  uvBalance REAL DEFAULT 0,
  cashBalance REAL DEFAULT 0,
  totalDebts REAL DEFAULT 0,
  updatedAt TEXT
);
```

### Extended Models

```dart
// Extension of existing Client model
extension ClientLocal on Client {
  String get localId;
  String? get pbId;
  String get syncStatus;  // 'synced', 'pending', 'failed'
  
  bool get isSynced => pbId != null && syncStatus == 'synced';
  bool get isPending => syncStatus == 'pending';
}

// Extension of existing Operation model  
extension OperationLocal on Operation {
  String get localId;
  String? get pbId;
  String? get clientLocalId;
  String get syncStatus;
  
  bool get isSynced => pbId != null && syncStatus == 'synced';
}
```

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system-essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

### Property 1: Local ID uniqueness
*For any* two items created offline (clients or operations), their localIds SHALL be unique (UUID collision probability negligible).
**Validates: Requirements 2.1, 2.2**

### Property 2: Queue FIFO ordering
*For any* sequence of offline actions, the sync_queue SHALL process them in the exact order they were created (by createdAt timestamp).
**Validates: Requirements 3.2, 3.3**

### Property 3: Queue compaction - CREATE+UPDATE
*For any* CREATE followed by one or more UPDATEs for the same localId, compaction SHALL produce exactly one CREATE with the latest payload.
**Validates: Requirements 3.5**

### Property 4: Queue compaction - CREATE+DELETE cancellation
*For any* CREATE followed by DELETE for the same localId, compaction SHALL remove both entries from the queue.
**Validates: Requirements 3.6**

### Property 5: Client balance consistency on operation create
*For any* non-paid operation created with a client, the client's balance SHALL increase by exactly the operation amount.
**Validates: Requirements 7.2**

### Property 6: Client balance consistency on payment
*For any* paiementClient operation created, the client's balance SHALL decrease by exactly the payment amount.
**Validates: Requirements 7.3**

### Property 7: Client balance reversal on delete
*For any* operation deleted, the client's balance change SHALL be exactly reversed (opposite of creation effect).
**Validates: Requirements 7.5**

### Property 8: ID mapping resolution
*For any* operation with clientLocalId being synchronized, if the client was previously synced, the clientPbId SHALL be correctly resolved from id_mapping.
**Validates: Requirements 2.4**

### Property 9: Sync status reflects queue state
*For any* state of the sync_queue, the pendingCount in sync_status SHALL equal the actual count of items in sync_queue.
**Validates: Requirements 5.1**

### Property 10: UV balance calculation
*For any* set of operations, uvBalance SHALL equal: SUM(approvisionnementUv + retraitUv) - SUM(depotUv + transfert + venteCredit).
**Validates: Requirements 8.2**

### Property 11: Cash balance calculation
*For any* set of operations, cashBalance SHALL equal: SUM(approvisionnementEspece + paiementClient + isPaid_operations) - SUM(retraitUv).
**Validates: Requirements 8.3**

### Property 12: Total debts calculation
*For any* set of clients, totalDebts SHALL equal SUM of all positive client.balance values.
**Validates: Requirements 8.4**

## Error Handling

### Network Errors
- Retry with exponential backoff (1s, 5s, 15s)
- After 3 failures, set engineState to 'error'
- Preserve queue position for retry

### Token Expiration
- Set engineState to 'stopped', tokenValid to false
- UI prompts re-login
- After re-login, resume from queue position

### Data Conflicts
- Server always wins (single session guarantee)
- After sync, refresh local data from server

## Testing Strategy

### Unit Tests
- LocalDatabase table creation and CRUD
- SyncQueueService enqueue/dequeue/compact
- Balance calculation functions
- ID mapping resolution

### Property-Based Tests (using glados)
- Queue FIFO ordering with random action sequences
- Compaction rules with random CREATE/UPDATE/DELETE combinations
- Balance consistency across random operation sequences
- ID uniqueness across many generated items

### Integration Tests
- Full sync cycle: offline create → online sync → verify server
- Token expiration handling
- Network interruption recovery

