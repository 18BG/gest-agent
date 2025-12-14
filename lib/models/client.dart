/// Modèle client pour l'agent Wave
/// 
/// Le champ `balance` représente le solde du client:
/// - Positif (+) = le client doit de l'argent à l'agent (dette)
/// - Négatif (-) = l'agent doit de l'argent au client (crédit/avance)
class Client {
  final String id;
  final String name;
  final String phone;
  double balance; // Positif = dette, Négatif = crédit
  final String userId;
  final DateTime createdAt;
  final DateTime? updatedAt;
  
  // Local sync fields
  final String localId;      // UUID generated locally
  final String? pbId;        // PocketBase ID (null until synced)
  final String syncStatus;   // 'synced', 'pending', 'failed'

  Client({
    required this.id,
    required this.name,
    required this.phone,
    required this.balance,
    required this.userId,
    required this.createdAt,
    this.updatedAt,
    String? localId,
    this.pbId,
    this.syncStatus = 'synced',
  }) : localId = localId ?? id;

  /// Check if client is synced with server
  bool get isSynced => pbId != null && syncStatus == 'synced';
  
  /// Check if client has pending changes
  bool get isPending => syncStatus == 'pending';
  
  /// Check if client sync failed
  bool get isFailed => syncStatus == 'failed';

  /// Le client a une dette (doit de l'argent)
  bool get hasDebt => balance > 0;

  /// Le client a un crédit (a de l'argent chez l'agent)
  bool get hasCredit => balance < 0;

  /// Le client est à jour (ni dette ni crédit)
  bool get isBalanced => balance == 0;

  /// Montant de la dette (positif ou 0)
  double get debtAmount => balance > 0 ? balance : 0;

  /// Montant du crédit (positif ou 0)
  double get creditAmount => balance < 0 ? balance.abs() : 0;

  /// Crée un Client depuis un record PocketBase
  /// Note: PocketBase utilise encore 'totalDebt' comme nom de champ
  factory Client.fromJson(Map<String, dynamic> json) {
    return Client(
      id: json['id'] as String,
      name: json['name'] as String,
      phone: json['phone'] as String,
      balance: (json['totalDebt'] as num).toDouble(), // Mapping PocketBase
      userId: json['userId'] as String,
      createdAt: DateTime.parse(json['created'] as String),
    );
  }

  /// Convertit en Map pour PocketBase (création)
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'phone': phone,
      'totalDebt': balance, // Mapping PocketBase
      'userId': userId,
    };
  }

  /// Convertit en Map complet (incluant id et created)
  Map<String, dynamic> toFullJson() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'totalDebt': balance, // Mapping PocketBase
      'userId': userId,
      'created': createdAt.toIso8601String(),
    };
  }

  /// Convertit en Map pour SQLite local
  Map<String, dynamic> toSQLite() {
    return {
      'localId': localId,
      'pbId': pbId,
      'name': name,
      'phone': phone,
      'balance': balance,
      'userId': userId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'syncStatus': syncStatus,
    };
  }

  /// Crée un Client depuis un record SQLite
  factory Client.fromSQLite(Map<String, dynamic> map) {
    return Client(
      id: map['localId'] as String,
      localId: map['localId'] as String,
      pbId: map['pbId'] as String?,
      name: map['name'] as String,
      phone: map['phone'] as String,
      balance: (map['balance'] as num).toDouble(),
      userId: map['userId'] as String,
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: map['updatedAt'] != null 
          ? DateTime.parse(map['updatedAt'] as String) 
          : null,
      syncStatus: map['syncStatus'] as String? ?? 'pending',
    );
  }

  /// Crée une copie avec des modifications
  Client copyWith({
    String? id,
    String? name,
    String? phone,
    double? balance,
    String? userId,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? localId,
    String? pbId,
    String? syncStatus,
  }) {
    return Client(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      balance: balance ?? this.balance,
      userId: userId ?? this.userId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      localId: localId ?? this.localId,
      pbId: pbId ?? this.pbId,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  @override
  String toString() =>
      'Client(id: $id, name: $name, phone: $phone, balance: $balance)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Client &&
          runtimeType == other.runtimeType &&
          localId == other.localId &&
          name == other.name &&
          phone == other.phone &&
          balance == other.balance &&
          userId == other.userId &&
          syncStatus == other.syncStatus;

  @override
  int get hashCode =>
      localId.hashCode ^
      name.hashCode ^
      phone.hashCode ^
      balance.hashCode ^
      userId.hashCode ^
      syncStatus.hashCode;
}
