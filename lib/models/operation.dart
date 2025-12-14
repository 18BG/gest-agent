/// Types d'opérations possibles
enum OperationType {
  venteCredit,
  transfert,
  depotUv,
  retraitUv,
  approvisionnementUv,    // Approvisionnement en UV (augmente UV)
  approvisionnementEspece, // Approvisionnement en espèces (augmente espèces)
  paiementClient;         // Paiement de dette par un client (augmente espèces)

  String get label {
    switch (this) {
      case OperationType.venteCredit:
        return 'Vente Crédit';
      case OperationType.transfert:
        return 'Transfert';
      case OperationType.depotUv:
        return 'Dépôt UV';
      case OperationType.retraitUv:
        return 'Retrait UV';
      case OperationType.approvisionnementUv:
        return 'Appro. UV';
      case OperationType.approvisionnementEspece:
        return 'Appro. Espèces';
      case OperationType.paiementClient:
        return 'Paiement Client';
    }
  }

  /// Indique si c'est un type d'approvisionnement
  bool get isApprovisionnement =>
      this == OperationType.approvisionnementUv ||
      this == OperationType.approvisionnementEspece;

  /// Indique si c'est un paiement client
  bool get isPaiementClient => this == OperationType.paiementClient;

  static OperationType fromString(String value) {
    return OperationType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => OperationType.transfert,
    );
  }
}

/// Modèle opération pour l'agent Wave
class Operation {
  final String id;
  final String? clientId;
  final OperationType type;
  final double amount;
  final bool isPaid;
  final String userId;
  final DateTime createdAt;
  final DateTime? updatedAt;
  
  // Local sync fields
  final String localId;           // UUID generated locally
  final String? pbId;             // PocketBase ID (null until synced)
  final String? clientLocalId;    // Local client ID for offline reference
  final String syncStatus;        // 'synced', 'pending', 'failed'

  Operation({
    required this.id,
    this.clientId,
    required this.type,
    required this.amount,
    required this.isPaid,
    required this.userId,
    required this.createdAt,
    this.updatedAt,
    String? localId,
    this.pbId,
    this.clientLocalId,
    this.syncStatus = 'synced',
  }) : localId = localId ?? id;
  
  /// Check if operation is synced with server
  bool get isSynced => pbId != null && syncStatus == 'synced';
  
  /// Check if operation has pending changes
  bool get isPending => syncStatus == 'pending';
  
  /// Check if operation sync failed
  bool get isFailed => syncStatus == 'failed';

  /// Crée une Operation depuis un record PocketBase
  factory Operation.fromJson(Map<String, dynamic> json) {
    return Operation(
      id: json['id'] as String,
      clientId: json['clientId'] as String?,
      type: OperationType.fromString(json['type'] as String),
      amount: (json['amount'] as num).toDouble(),
      isPaid: json['isPaid'] as bool,
      userId: json['userId'] as String,
      createdAt: DateTime.parse(json['created'] as String),
    );
  }

  /// Convertit en Map pour PocketBase (création)
  Map<String, dynamic> toJson() {
    return {
      'clientId': clientId,
      'type': type.name,
      'amount': amount,
      'isPaid': isPaid,
      'userId': userId,
    };
  }

  /// Convertit en Map complet (incluant id et created)
  Map<String, dynamic> toFullJson() {
    return {
      'id': id,
      'clientId': clientId,
      'type': type.name,
      'amount': amount,
      'isPaid': isPaid,
      'userId': userId,
      'created': createdAt.toIso8601String(),
    };
  }

  /// Convertit en Map pour SQLite local
  Map<String, dynamic> toSQLite() {
    return {
      'localId': localId,
      'pbId': pbId,
      'clientLocalId': clientLocalId,
      'type': type.name,
      'amount': amount,
      'isPaid': isPaid ? 1 : 0,
      'userId': userId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'syncStatus': syncStatus,
    };
  }

  /// Crée une Operation depuis un record SQLite
  factory Operation.fromSQLite(Map<String, dynamic> map) {
    return Operation(
      id: map['localId'] as String,
      localId: map['localId'] as String,
      pbId: map['pbId'] as String?,
      clientId: map['clientLocalId'] as String?,
      clientLocalId: map['clientLocalId'] as String?,
      type: OperationType.fromString(map['type'] as String),
      amount: (map['amount'] as num).toDouble(),
      isPaid: (map['isPaid'] as int) == 1,
      userId: map['userId'] as String,
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: map['updatedAt'] != null 
          ? DateTime.parse(map['updatedAt'] as String) 
          : null,
      syncStatus: map['syncStatus'] as String? ?? 'pending',
    );
  }

  /// Crée une copie avec des modifications
  Operation copyWith({
    String? id,
    String? clientId,
    OperationType? type,
    double? amount,
    bool? isPaid,
    String? userId,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? localId,
    String? pbId,
    String? clientLocalId,
    String? syncStatus,
  }) {
    return Operation(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      isPaid: isPaid ?? this.isPaid,
      userId: userId ?? this.userId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      localId: localId ?? this.localId,
      pbId: pbId ?? this.pbId,
      clientLocalId: clientLocalId ?? this.clientLocalId,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  @override
  String toString() =>
      'Operation(id: $id, type: ${type.name}, amount: $amount, isPaid: $isPaid)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Operation &&
          runtimeType == other.runtimeType &&
          localId == other.localId &&
          clientLocalId == other.clientLocalId &&
          type == other.type &&
          amount == other.amount &&
          isPaid == other.isPaid &&
          userId == other.userId &&
          syncStatus == other.syncStatus;

  @override
  int get hashCode =>
      localId.hashCode ^
      clientLocalId.hashCode ^
      type.hashCode ^
      amount.hashCode ^
      isPaid.hashCode ^
      userId.hashCode ^
      syncStatus.hashCode;
}
