/// États possibles du moteur de synchronisation
enum EngineState {
  idle,       // En attente, pas d'activité
  listening,  // Écoute les changements réseau
  syncing,    // Synchronisation en cours
  error,      // Erreur rencontrée
  stopped;    // Arrêté (token expiré ou manuel)

  static EngineState fromString(String value) {
    return EngineState.values.firstWhere(
      (e) => e.name == value,
      orElse: () => EngineState.idle,
    );
  }
}

/// Modèle pour le statut de synchronisation
/// Utilisé pour la communication entre SyncEngine et UI via la table sync_status
class SyncStatus {
  final EngineState engineState;
  final int pendingCount;
  final int currentItem;
  final int totalItems;
  final bool isOnline;
  final bool tokenValid;
  final DateTime? lastSyncAt;
  final DateTime? lastErrorAt;
  final String? lastError;

  SyncStatus({
    this.engineState = EngineState.idle,
    this.pendingCount = 0,
    this.currentItem = 0,
    this.totalItems = 0,
    this.isOnline = false,
    this.tokenValid = true,
    this.lastSyncAt,
    this.lastErrorAt,
    this.lastError,
  });

  /// Statut par défaut (initial)
  factory SyncStatus.initial() {
    return SyncStatus();
  }

  /// Convertit en Map pour SQLite
  Map<String, dynamic> toSQLite() {
    return {
      'id': 1, // Single row table
      'engineState': engineState.name,
      'pendingCount': pendingCount,
      'currentItem': currentItem,
      'totalItems': totalItems,
      'isOnline': isOnline ? 1 : 0,
      'tokenValid': tokenValid ? 1 : 0,
      'lastSyncAt': lastSyncAt?.toIso8601String(),
      'lastErrorAt': lastErrorAt?.toIso8601String(),
      'lastErrorMessage': lastError,
      'updatedAt': DateTime.now().toIso8601String(),
    };
  }

  /// Crée un SyncStatus depuis un record SQLite
  factory SyncStatus.fromSQLite(Map<String, dynamic> map) {
    return SyncStatus(
      engineState: EngineState.fromString(map['engineState'] as String? ?? 'idle'),
      pendingCount: map['pendingCount'] as int? ?? 0,
      currentItem: map['currentItem'] as int? ?? 0,
      totalItems: map['totalItems'] as int? ?? 0,
      isOnline: (map['isOnline'] as int? ?? 0) == 1,
      tokenValid: (map['tokenValid'] as int? ?? 1) == 1,
      lastSyncAt: map['lastSyncAt'] != null 
          ? DateTime.parse(map['lastSyncAt'] as String) 
          : null,
      lastErrorAt: map['lastErrorAt'] != null 
          ? DateTime.parse(map['lastErrorAt'] as String) 
          : null,
      lastError: map['lastErrorMessage'] as String?,
    );
  }

  /// Crée une copie avec des modifications
  SyncStatus copyWith({
    EngineState? engineState,
    int? pendingCount,
    int? currentItem,
    int? totalItems,
    bool? isOnline,
    bool? tokenValid,
    DateTime? lastSyncAt,
    DateTime? lastErrorAt,
    String? lastError,
  }) {
    return SyncStatus(
      engineState: engineState ?? this.engineState,
      pendingCount: pendingCount ?? this.pendingCount,
      currentItem: currentItem ?? this.currentItem,
      totalItems: totalItems ?? this.totalItems,
      isOnline: isOnline ?? this.isOnline,
      tokenValid: tokenValid ?? this.tokenValid,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastErrorAt: lastErrorAt ?? this.lastErrorAt,
      lastError: lastError ?? this.lastError,
    );
  }

  /// Vérifie si la synchronisation est en cours
  bool get isSyncing => engineState == EngineState.syncing;

  /// Vérifie si le moteur est en erreur
  bool get hasError => engineState == EngineState.error;

  /// Vérifie si le moteur est arrêté
  bool get isStopped => engineState == EngineState.stopped;

  /// Vérifie si tout est synchronisé
  bool get isFullySynced => pendingCount == 0 && engineState != EngineState.error;

  /// Vérifie si une re-connexion est nécessaire
  bool get needsRelogin => !tokenValid;

  /// Calcule le pourcentage de progression
  double get progress {
    if (totalItems == 0) return 0.0;
    return currentItem / totalItems;
  }

  @override
  String toString() =>
      'SyncStatus(state: ${engineState.name}, pending: $pendingCount, online: $isOnline, tokenValid: $tokenValid)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncStatus &&
          runtimeType == other.runtimeType &&
          engineState == other.engineState &&
          pendingCount == other.pendingCount &&
          currentItem == other.currentItem &&
          totalItems == other.totalItems &&
          isOnline == other.isOnline &&
          tokenValid == other.tokenValid;

  @override
  int get hashCode =>
      engineState.hashCode ^
      pendingCount.hashCode ^
      currentItem.hashCode ^
      totalItems.hashCode ^
      isOnline.hashCode ^
      tokenValid.hashCode;
}
