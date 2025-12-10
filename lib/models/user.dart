/// Modèle utilisateur pour l'agent Wave
class User {
  final String id;
  final String email;
  final String name;
  final double? declaredCapital;
  final DateTime createdAt;

  User({
    required this.id,
    required this.email,
    required this.name,
    this.declaredCapital,
    required this.createdAt,
  });

  /// Crée un User depuis un record PocketBase
  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String,
      email: json['email'] as String,
      name: json['name'] as String? ?? '',
      declaredCapital: (json['declaredCapital'] as num?)?.toDouble(),
      createdAt: DateTime.parse(json['created'] as String),
    );
  }

  /// Convertit en Map pour PocketBase
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'name': name,
      'declaredCapital': declaredCapital,
      'created': createdAt.toIso8601String(),
    };
  }

  /// Crée une copie avec des modifications
  User copyWith({
    String? id,
    String? email,
    String? name,
    double? declaredCapital,
    DateTime? createdAt,
  }) {
    return User(
      id: id ?? this.id,
      email: email ?? this.email,
      name: name ?? this.name,
      declaredCapital: declaredCapital ?? this.declaredCapital,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  String toString() => 'User(id: $id, email: $email, name: $name)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is User &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          email == other.email &&
          name == other.name;

  @override
  int get hashCode => id.hashCode ^ email.hashCode ^ name.hashCode;
}
