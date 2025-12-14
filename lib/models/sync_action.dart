import 'dart:convert';

/// Types d'entités synchronisables
enum EntityType {
  client,
  operation;

  static EntityType fromString(String value) {
    return EntityType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => EntityType.client,
    );
  }
}

/// Types d'actions de synchronisation
enum SyncActionType {
  create,
  update,
  delete;

  static SyncActionType fromString(String value) {
    return SyncActionType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => SyncActionType.create,
    );
  }
}

/// Modèle pour une action de synchronisation dans la file FIFO
class SyncAction {
  final int? id;
  final String entityType;    // 'client', 'operation'
  final String action;        // 'create', 'update', 'delete'
  final String localId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int attempts;
  final String? lastError;

  SyncAction({
    this.id,
    required this.entityType,
    required this.action,
    required this.localId,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError,
  });

  /// Convertit en Map pour SQLite
  Map<String, dynamic> toSQLite() {
    return {
      if (id != null) 'id': id,
      'entityType': entityType,
      'action': action,
      'localId': localId,
      'payload': jsonEncode(payload),
      'createdAt': createdAt.toIso8601String(),
      'attempts': attempts,
      'lastError': lastError,
    };
  }

  /// Crée un SyncAction depuis un record SQLite
  factory SyncAction.fromSQLite(Map<String, dynamic> map) {
    return SyncAction(
      id: map['id'] as int?,
      entityType: map['entityType'] as String,
      action: map['action'] as String,
      localId: map['localId'] as String,
      payload: jsonDecode(map['payload'] as String) as Map<String, dynamic>,
      createdAt: DateTime.parse(map['createdAt'] as String),
      attempts: map['attempts'] as int? ?? 0,
      lastError: map['lastError'] as String?,
    );
  }

  /// Crée une copie avec des modifications
  SyncAction copyWith({
    int? id,
    String? entityType,
    String? action,
    String? localId,
    Map<String, dynamic>? payload,
    DateTime? createdAt,
    int? attempts,
    String? lastError,
  }) {
    return SyncAction(
      id: id ?? this.id,
      entityType: entityType ?? this.entityType,
      action: action ?? this.action,
      localId: localId ?? this.localId,
      payload: payload ?? this.payload,
      createdAt: createdAt ?? this.createdAt,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
    );
  }

  /// Incrémente le compteur de tentatives
  SyncAction incrementAttempts({String? error}) {
    return copyWith(
      attempts: attempts + 1,
      lastError: error,
    );
  }

  /// Vérifie si c'est une action CREATE
  bool get isCreate => action == 'create';

  /// Vérifie si c'est une action UPDATE
  bool get isUpdate => action == 'update';

  /// Vérifie si c'est une action DELETE
  bool get isDelete => action == 'delete';

  /// Vérifie si c'est pour un client
  bool get isClientAction => entityType == 'client';

  /// Vérifie si c'est pour une opération
  bool get isOperationAction => entityType == 'operation';

  @override
  String toString() =>
      'SyncAction(id: $id, entityType: $entityType, action: $action, localId: $localId, attempts: $attempts)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncAction &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          entityType == other.entityType &&
          action == other.action &&
          localId == other.localId;

  @override
  int get hashCode =>
      id.hashCode ^
      entityType.hashCode ^
      action.hashCode ^
      localId.hashCode;
}
