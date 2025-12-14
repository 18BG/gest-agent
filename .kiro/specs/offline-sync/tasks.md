# Implementation Plan - Offline Sync

- [x] 1. Setup Foundation





  - [x] 1.1 Add dependencies to pubspec.yaml


    - Add sqflite, path, connectivity_plus, uuid packages
    - _Requirements: 1.1_

  - [x] 1.2 Create LocalDatabase singleton with table creation

    - Create lib/services/local_database.dart
    - Implement init(), database getter, clearAll()
    - Create all 6 tables: clients, operations, sync_queue, id_mapping, sync_status, balances
    - _Requirements: 1.1, 1.5_
  - [x] 1.3 Write property test for LocalDatabase initialization






    - **Property 1: Local ID uniqueness**
    - **Validates: Requirements 2.1, 2.2**

- [x] 2. Data Models Enhancement





  - [x] 2.1 Extend Client model with local fields


    - Add localId, pbId, syncStatus fields
    - Add toSQLite() and fromSQLite() methods
    - _Requirements: 2.1, 2.5_

  - [x] 2.2 Extend Operation model with local fields

    - Add localId, pbId, clientLocalId, syncStatus fields
    - Add toSQLite() and fromSQLite() methods
    - _Requirements: 2.2, 2.5_

  - [x] 2.3 Create SyncAction model

    - Create lib/models/sync_action.dart
    - Fields: id, entityType, action, localId, payload, createdAt, attempts, lastError
    - _Requirements: 3.1_

  - [x] 2.4 Create SyncStatus model

    - Create lib/models/sync_status.dart
    - Fields: engineState, pendingCount, currentItem, totalItems, isOnline, tokenValid, lastSyncAt, lastError
    - _Requirements: 5.1_

- [x] 3. Checkpoint - Verify models compile





  - Ensure all tests pass, ask the user if questions arise.

- [x] 4. Sync Queue Service





  - [x] 4.1 Create SyncQueueService


    - Create lib/services/sync_queue_service.dart
    - Implement enqueue(), peek(), dequeue(), getPendingCount()
    - _Requirements: 3.1, 3.2_
  - [ ]* 4.2 Write property test for FIFO ordering
    - **Property 2: Queue FIFO ordering**
    - **Validates: Requirements 3.2, 3.3**
  - [x] 4.3 Implement queue compaction logic


    - Implement compact() method for CREATE+UPDATE merging
    - Implement CREATE+DELETE cancellation
    - _Requirements: 3.5, 3.6_
  - [x] 4.4 Write property tests for compaction






    - **Property 3: Queue compaction - CREATE+UPDATE**
    - **Property 4: Queue compaction - CREATE+DELETE cancellation**
    - **Validates: Requirements 3.5, 3.6**

- [x] 5. ID Mapping Service






  - [x] 5.1 Create IdMappingService

    - Create lib/services/id_mapping_service.dart
    - Implement saveMapping(), resolvePbId(), resolveLocalId()
    - _Requirements: 2.3, 2.4_
  - [ ]* 5.2 Write property test for ID resolution
    - **Property 8: ID mapping resolution**
    - **Validates: Requirements 2.4**

- [x] 6. Local Data Service - Clients





  - [x] 6.1 Create LocalDataService for clients


    - Create lib/services/local_data_service.dart
    - Implement createClient(), getClients(), updateClient()
    - Auto-generate localId (UUID) on create
    - Auto-add to sync_queue on create/update
    - _Requirements: 6.1, 6.2, 6.3_

  - [x] 6.2 Implement client deletion with validation

    - Check for existing operations before delete
    - Add DELETE to sync_queue
    - _Requirements: 6.4_
  - [ ]* 6.3 Write unit tests for client CRUD
    - Test create with localId generation
    - Test sync_queue entry creation
    - _Requirements: 6.1, 6.2, 6.3, 6.4_

- [x] 7. Local Data Service - Operations





  - [x] 7.1 Implement createOperation with balance adjustment


    - Insert operation with localId
    - Update client.balance for non-paid operations (+amount)
    - Update client.balance for paiementClient (-amount)
    - Add to sync_queue
    - _Requirements: 7.1, 7.2, 7.3_
  - [ ]* 7.2 Write property tests for balance on create
    - **Property 5: Client balance consistency on operation create**
    - **Property 6: Client balance consistency on payment**
    - **Validates: Requirements 7.2, 7.3**

  - [x] 7.3 Implement updateOperation with balance recalculation

    - Reverse old balance effect, apply new balance effect
    - Add UPDATE to sync_queue
    - _Requirements: 7.4_

  - [x] 7.4 Implement deleteOperation with balance reversal

    - Reverse balance effect based on operation type
    - Add DELETE to sync_queue
    - _Requirements: 7.5_
  - [ ]* 7.5 Write property test for balance reversal
    - **Property 7: Client balance reversal on delete**
    - **Validates: Requirements 7.5**

- [-] 8. Balance Calculator




  - [x] 8.1 Create BalanceCalculator service


    - this will not be used in the app, because we will never get all the operations in local storagem so the local view to calculate balnce will be wring as the list operations increases
    - Create lib/services/balance_calculator.dart
    - Implement calculateUvBalance(), calculateCashBalance(), calculateTotalDebts()
    - Match PocketBase SQL view logic exactly
    - _Requirements: 8.1, 8.2, 8.3, 8.4_
  - [ ]* 8.2 Write property tests for balance calculations
    - **Property 10: UV balance calculation**
    - **Property 11: Cash balance calculation**
    - **Property 12: Total debts calculation**
    - **Validates: Requirements 8.2, 8.3, 8.4**

- [x] 9. Checkpoint - Verify local operations work





  - Ensure all tests pass, ask the user if questions arise.

- [x] 10. Sync Engine Core

  - [x] 10.1 Create SyncEngine singleton
    - Create lib/services/sync_engine.dart
    - Implement start(), stop(), forceSync()
    - Setup connectivity listener
    - Setup periodic queue polling (5 seconds)
    - _Requirements: 4.1, 4.2_
  - [x] 10.2 Implement queue processing loop
    - Process items in FIFO order
    - Resolve foreign keys via IdMappingService
    - Update sync_status during processing
    - _Requirements: 4.3, 3.2_
  - [x] 10.3 Implement sync item processor
    - Handle CREATE: send to PocketBase, save id_mapping, update local pbId
    - Handle UPDATE: resolve pbId, send to PocketBase
    - Handle DELETE: resolve pbId, delete from PocketBase
    - _Requirements: 2.3, 2.4_
  - [x] 10.4 Implement retry logic with exponential backoff
    - Retry 3 times: 1s, 5s, 15s delays
    - Set engineState to 'error' after failures
    - _Requirements: 4.4_
  - [x] 10.5 Implement token validation
    - Check token before sync
    - Set engineState to 'stopped', tokenValid to false on 401/403
    - _Requirements: 4.5, 10.2_
  - [x] 10.6 Write property test for sync status






    - **Property 9: Sync status reflects queue state**
    - **Validates: Requirements 5.1**

- [x] 11. Sync Status Provider





  - [x] 11.1 Create SyncStatusProvider


    - Create lib/providers/sync_status_provider.dart
    - Poll sync_status table every 2 seconds
    - Expose SyncStatus to UI
    - _Requirements: 5.2_


  - [x] 11.2 Update providers.dart with new providers





    - Add syncStatusProvider
    - Add localDataServiceProvider
    - _Requirements: 5.2_

- [x] 12. Initial Sync on Login





  - [x] 12.1 Implement initial data download


    - Download all clients for user
    - Download 100 most recent operations
    - Store with pbId as localId, syncStatus='synced'


    - _Requirements: 9.1, 9.2, 9.3_
  - [x] 12.2 Calculate initial balances after download


    - Run balance calculator
    - Store in balances table
    - _Requirements: 9.5_
  - [x] 12.3 Handle initial download errors





    - Show error message
    - Allow retry
    - _Requirements: 9.4_

- [x] 13. Checkpoint - Verify sync engine works





  - Ensure all tests pass, ask the user if questions arise.

- [x] 14. UI Integration - Sync Indicators





  - [x] 14.1 Create SyncIndicator widget


    - Create lib/widgets/sync_indicator.dart
    - Show green cloud when synced
    - Show orange badge with count when pending
    - Show spinner when syncing
    - Show red icon when error
    - _Requirements: 11.3, 11.4, 11.5_
  - [x] 14.2 Create SyncStatusBadge widget


    - Create lib/widgets/sync_status_badge.dart
    - Orange dot for pending items
    - _Requirements: 11.1, 11.2_
  - [x] 14.3 Add SyncIndicator to AppBar


    - Update main_screen.dart or app.dart
    - _Requirements: 11.3_

- [x] 15. UI Integration - Screens Update





  - [x] 15.1 Update ClientsScreen to use LocalDataService


    - Replace DatabaseService calls with LocalDataService
    - Add SyncStatusBadge to client tiles
    - _Requirements: 6.2, 6.5_


  - [x] 15.2 Update OperationsScreen to use LocalDataService
    - Replace DatabaseService calls with LocalDataService
    - Add SyncStatusBadge to operation tiles

    - _Requirements: 7.6_

  - [x] 15.3 Update AddOperationScreen for offline
    - Use LocalDataService.createOperation()
    - Show success message with sync indicator

    - _Requirements: 7.1_
  - [x] 15.4 Update EditOperationScreen for offline

    - Use LocalDataService.updateOperation()
    - _Requirements: 7.4_

  - [x] 15.5 Update HomeScreen for local balances

    - Read from local balances table
    - _Requirements: 8.1_

  - [x] 15.6 Update AddClientScreen for offline

    - Use LocalDataService.createClient()
    - _Requirements: 6.1_
  - [x] 15.7 Update ClientDetailScreen for offline


    - Use LocalDataService for payments
    - _Requirements: 7.3_

- [x] 16. Session Management





  - [x] 16.1 Update AuthService for token validation


    - Add verifyToken() method
    - Call on app resume and network reconnect
    - _Requirements: 10.1_

  - [x] 16.2 Handle token expiration in UI

    - Watch tokenValid from sync_status
    - Show re-login prompt when false
    - _Requirements: 10.3_


  - [x] 16.3 Implement re-login flow





    - Preserve local data
    - Resume sync after successful login
    - _Requirements: 10.4, 10.5_

- [x] 17. App Lifecycle Integration





  - [x] 17.1 Update main.dart for initialization


    - Initialize LocalDatabase on startup
    - Start SyncEngine after login
    - _Requirements: 4.1_
  - [x] 17.2 Handle logout cleanup


    - Stop SyncEngine
    - Clear LocalDatabase
    - _Requirements: 1.5_

- [x] 18. Final Checkpoint - Full integration test





  - Ensure all tests pass, ask the user if questions arise.
