# Requirements Document

## Introduction

Ce document définit les exigences pour rendre l'application Gest'Agent entièrement fonctionnelle hors ligne avec synchronisation automatique. L'objectif est de permettre aux agents Mobile Money de continuer leurs opérations sans connexion internet pendant 24-72h, avec une synchronisation transparente et fiable lorsque la connexion est rétablie.

## Glossary

- **Agent** : Utilisateur de l'application, agent Mobile Money
- **SyncEngine** : Service isolé responsable de la synchronisation en arrière-plan
- **LocalDatabase** : Base de données SQLite locale stockant toutes les données
- **PocketBase** : Serveur backend distant
- **SyncQueue** : File d'attente FIFO des opérations à synchroniser
- **LocalId** : Identifiant unique généré localement (UUID)
- **PbId** : Identifiant PocketBase attribué après synchronisation
- **SyncStatus** : Table de statut permettant la communication entre SyncEngine et UI
- **Pending** : État d'un élément en attente de synchronisation
- **Operation** : Transaction financière (dépôt, retrait, transfert, vente crédit, paiement client, approvisionnement)
- **Client** : Client de l'agent avec un solde (dette positive, crédit négatif)

## Requirements

### Requirement 1: Base de données locale

**User Story:** As an agent, I want my data stored locally, so that I can access and modify it without internet connection.

#### Acceptance Criteria

1. WHEN the application starts for the first time, THE LocalDatabase SHALL create all required SQLite tables (clients, operations, sync_queue, sync_status, id_mapping).
2. WHEN a user logs in successfully, THE LocalDatabase SHALL download and store the 100 most recent operations and all clients from PocketBase.
3. WHEN the application reads data, THE LocalDatabase SHALL serve data from SQLite instead of PocketBase.
4. WHEN data is modified locally, THE LocalDatabase SHALL update SQLite immediately and add an entry to sync_queue.
5. WHEN the user logs out, THE LocalDatabase SHALL clear all local data and reset sync_status.

### Requirement 2: Gestion des identifiants locaux et distants

**User Story:** As an agent, I want to create clients and operations offline, so that I can work without waiting for server responses.

#### Acceptance Criteria

1. WHEN a new client is created offline, THE System SHALL generate a unique localId (UUID) and set pbId to null.
2. WHEN a new operation is created offline with a client reference, THE System SHALL store the clientLocalId and set clientPbId to null.
3. WHEN a client is synchronized successfully, THE System SHALL store the mapping (localId → pbId) in id_mapping table.
4. WHEN an operation with clientLocalId is being synchronized, THE System SHALL resolve clientPbId from id_mapping before sending to server.
5. WHEN an item has pbId not null, THE System SHALL consider it as synchronized.

### Requirement 3: File de synchronisation FIFO

**User Story:** As an agent, I want my offline changes synchronized in the correct order, so that data integrity is maintained.

#### Acceptance Criteria

1. WHEN a create/update/delete action occurs offline, THE System SHALL add an entry to sync_queue with timestamp, action type, entity type, and localId.
2. WHEN processing the sync_queue, THE SyncEngine SHALL process items in FIFO order (oldest first).
3. WHEN a client is created then an operation for that client, THE sync_queue SHALL naturally have the client before the operation due to FIFO.
4. WHEN a sync item fails, THE SyncEngine SHALL stop processing and keep the failed item at the front of the queue.
5. WHEN a CREATE is followed by UPDATE(s) for the same localId, THE System SHALL compact them into a single CREATE with latest values before sync.
6. WHEN a CREATE is followed by DELETE for the same localId, THE System SHALL remove both from the queue (cancel out).

### Requirement 4: SyncEngine isolé

**User Story:** As an agent, I want synchronization to happen silently in the background, so that my work is not interrupted.

#### Acceptance Criteria

1. WHEN the application starts, THE SyncEngine SHALL start automatically and run independently from the UI.
2. WHEN network connectivity changes, THE SyncEngine SHALL detect it and attempt sync if online.
3. WHEN the SyncEngine is processing, THE SyncEngine SHALL update sync_status table with current state (idle, listening, syncing, error, stopped).
4. WHEN the SyncEngine encounters an error, THE SyncEngine SHALL retry up to 3 times with exponential backoff (1s, 5s, 15s) before stopping.
5. WHEN the auth token is expired, THE SyncEngine SHALL set engineState to 'stopped' and tokenValid to false.
6. WHEN the SyncEngine is in error state, THE SyncEngine SHALL allow manual retry via sync_commands table.
7. THE SyncEngine SHALL NOT communicate directly with UI components or providers.

### Requirement 5: Table sync_status pour communication

**User Story:** As an agent, I want to see the sync status, so that I know if my data is up to date.

#### Acceptance Criteria

1. WHEN the SyncEngine changes state, THE SyncEngine SHALL update sync_status table with engineState, pendingCount, currentItem, totalItems.
2. WHEN the UI needs sync information, THE UI SHALL read from sync_status table via polling (every 2 seconds).
3. WHEN pendingCount is greater than 0, THE UI SHALL display an orange indicator on affected items.
4. WHEN engineState is 'syncing', THE UI SHALL display a progress indicator showing currentItem/totalItems.
5. WHEN engineState is 'error' or 'stopped', THE UI SHALL display an error indicator with option to retry or re-login.

### Requirement 6: Opérations CRUD offline - Clients

**User Story:** As an agent, I want to create, read, update clients offline, so that I can manage my client base without internet.

#### Acceptance Criteria

1. WHEN creating a client offline, THE System SHALL insert into local clients table with syncStatus='pending' and add to sync_queue.
2. WHEN reading clients, THE System SHALL return all clients from local database sorted by balance descending.
3. WHEN updating a client offline, THE System SHALL update local database and add UPDATE entry to sync_queue.
4. WHEN attempting to delete a client with operations, THE System SHALL prevent deletion and show error message.
5. WHEN a client has syncStatus='pending', THE UI SHALL display an orange sync indicator on the client tile.

### Requirement 7: Opérations CRUD offline - Operations

**User Story:** As an agent, I want to create, read, update, delete operations offline, so that I can record transactions without internet.

#### Acceptance Criteria

1. WHEN creating an operation offline, THE System SHALL insert into local operations table, update client balance if applicable, and add to sync_queue.
2. WHEN creating a non-paid operation with client, THE System SHALL increase client.balance by operation amount locally.
3. WHEN creating a paiementClient operation, THE System SHALL decrease client.balance by payment amount locally.
4. WHEN updating an operation offline, THE System SHALL recalculate client balance adjustments and add UPDATE to sync_queue.
5. WHEN deleting an operation offline, THE System SHALL reverse client balance adjustments and add DELETE to sync_queue.
6. WHEN an operation has syncStatus='pending', THE UI SHALL display an orange sync indicator on the operation tile.

### Requirement 8: Calcul des soldes locaux

**User Story:** As an agent, I want to see accurate UV and cash balances offline, so that I can track my finances.

#### Acceptance Criteria

1. WHEN an operation is created/updated/deleted locally, THE System SHALL adjust uvBalance and cashBalance according to operation type and isPaid status.
2. WHEN calculating uvBalance locally, THE System SHALL apply: +amount for (approvisionnementUv, retraitUv), -amount for (depotUv, transfert, venteCredit).
3. WHEN calculating cashBalance locally, THE System SHALL apply: +amount for (approvisionnementEspece, paiementClient, isPaid operations except retraitUv/approvisionnementUv), -amount for retraitUv.
4. WHEN calculating totalDebts locally, THE System SHALL sum all positive client.balance values.
5. WHEN sync completes successfully, THE System SHALL fetch fresh balances from server and update local values.

### Requirement 9: Synchronisation initiale

**User Story:** As an agent, I want my existing data downloaded when I log in, so that I can work offline immediately.

#### Acceptance Criteria

1. WHEN a user logs in successfully, THE System SHALL download all clients for that user from PocketBase.
2. WHEN a user logs in successfully, THE System SHALL download the 100 most recent operations for that user from PocketBase.
3. WHEN downloading initial data, THE System SHALL store items with their pbId as localId and syncStatus='synced'.
4. WHEN initial download fails, THE System SHALL allow retry and show error message.
5. WHEN initial download completes, THE System SHALL calculate and store initial balances locally.

### Requirement 10: Gestion de session et token

**User Story:** As an agent, I want to be notified if my session expires, so that I can re-login and not lose data.

#### Acceptance Criteria

1. WHEN the app goes online after being offline, THE AuthService SHALL verify token validity with server.
2. WHEN token is invalid (401/403), THE SyncEngine SHALL stop and set tokenValid=false in sync_status.
3. WHEN tokenValid is false, THE UI SHALL prompt user to re-login.
4. WHEN user re-logins successfully, THE System SHALL resume sync from where it stopped.
5. WHEN user has pending sync items and token expires, THE System SHALL preserve local data until successful re-login and sync.

### Requirement 11: Indicateurs visuels de synchronisation

**User Story:** As an agent, I want to see which items are not yet synchronized, so that I know what will be uploaded when online.

#### Acceptance Criteria

1. WHEN a client has syncStatus='pending', THE ClientTile widget SHALL display an orange dot indicator.
2. WHEN an operation has syncStatus='pending', THE OperationTile widget SHALL display an orange dot indicator.
3. WHEN sync is in progress, THE AppBar or StatusBar SHALL display a sync progress indicator.
4. WHEN all items are synchronized, THE UI SHALL display a green cloud icon indicating up-to-date status.
5. WHEN sync is blocked due to error, THE UI SHALL display a red indicator with error details.

