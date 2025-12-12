import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user.dart';
import 'database_service.dart';

/// Types d'erreurs d'authentification
enum AuthErrorType {
  invalidCredentials, // Téléphone ou PIN incorrect
  network,            // Pas de connexion internet
  serverDown,         // Serveur inaccessible
  timeout,            // Requête trop longue
  phoneAlreadyExists, // Numéro déjà utilisé
  sessionExpired,     // Session expirée ou invalide
  unknown,            // Erreur inconnue
}

/// Résultat de la vérification de session
enum SessionStatus {
  valid,           // Session valide et rafraîchie
  validOffline,    // Session locale valide mais pas de connexion pour refresh
  expired,         // Session expirée ou invalide
  noSession,       // Aucune session trouvée
}

/// Résultat d'une tentative de connexion
class LoginResult {
  final bool success;
  final AuthErrorType? errorType;
  final String? errorMessage;

  LoginResult.success() : success = true, errorType = null, errorMessage = null;
  
  LoginResult.failure(this.errorType, [this.errorMessage]) : success = false;

  /// Message utilisateur friendly
  String get userMessage {
    if (success) return '';
    switch (errorType) {
      case AuthErrorType.invalidCredentials:
        return 'Numéro ou code PIN incorrect';
      case AuthErrorType.network:
        return 'Pas de connexion internet. Vérifiez votre connexion.';
      case AuthErrorType.serverDown:
        return 'Serveur inaccessible. Réessayez plus tard.';
      case AuthErrorType.timeout:
        return 'Le serveur met trop de temps à répondre. Réessayez.';
      case AuthErrorType.phoneAlreadyExists:
        return 'Ce numéro de téléphone est déjà utilisé';
      case AuthErrorType.sessionExpired:
        return 'Session expirée. Veuillez vous reconnecter.';
      case AuthErrorType.unknown:
      case null:
        return 'Une erreur est survenue. Réessayez.';
    }
  }
}

/// Résultat d'une tentative d'inscription
class RegisterResult {
  final bool success;
  final AuthErrorType? errorType;
  final String? errorMessage;

  RegisterResult.success() : success = true, errorType = null, errorMessage = null;
  
  RegisterResult.failure(this.errorType, [this.errorMessage]) : success = false;

  String get userMessage {
    if (success) return '';
    switch (errorType) {
      case AuthErrorType.phoneAlreadyExists:
        return 'Ce numéro de téléphone est déjà utilisé';
      case AuthErrorType.network:
        return 'Pas de connexion internet. Vérifiez votre connexion.';
      case AuthErrorType.serverDown:
        return 'Serveur inaccessible. Réessayez plus tard.';
      case AuthErrorType.timeout:
        return 'Le serveur met trop de temps à répondre. Réessayez.';
      case AuthErrorType.sessionExpired:
        return 'Session expirée. Veuillez vous reconnecter.';
      case AuthErrorType.invalidCredentials:
      case AuthErrorType.unknown:
      case null:
        return 'Une erreur est survenue. Réessayez.';
    }
  }
}

/// Service d'authentification avec singleton pattern
/// Gère la connexion, déconnexion et session de l'agent
class AuthService {
  // Singleton instance
  static final AuthService _instance = AuthService._internal();
  static AuthService get instance => _instance;

  AuthService._internal();

  User? _currentUser;
  
  /// Timeout pour les requêtes auth (en secondes)
  static const int authTimeout = 15;

  /// Clés SharedPreferences pour la session
  static const String _keyAuthToken = 'auth_token';
  static const String _keyUserData = 'user_data';

  /// Utilisateur actuellement connecté
  User? get currentUser => _currentUser;

  /// Vérifie si un utilisateur est connecté
  bool get isLoggedIn => _currentUser != null;

  /// Accès au client PocketBase via DatabaseService
  PocketBase get _pb => DatabaseService.instance.pb;

  /// Connecte un utilisateur avec numéro de téléphone et PIN
  /// Le téléphone est utilisé comme username dans PocketBase
  /// 
  /// Requirements: 1.2, 1.3
  Future<LoginResult>  login(String phone, String pin) async {
    try {
      // Normaliser le numéro (enlever espaces)
      final normalizedPhone = phone.replaceAll(' ', '');
      
      final authData = await _pb.collection('users').authWithPassword(
        '$normalizedPhone@gestagent.com', // username = téléphone
        pin,
      ).timeout(const Duration(seconds: authTimeout));
      _currentUser = User.fromJson(authData.record.toJson());
      DatabaseService.instance.setCurrentUser(_currentUser!.id);
      
      // Persister la session en arrière-plan
     await _persistSession(authData.token, authData.record.toJson());
      
      return LoginResult.success();
      
    } on TimeoutException {
      _currentUser = null;
      return LoginResult.failure(AuthErrorType.timeout);
      
    } on SocketException {
      _currentUser = null;
      return LoginResult.failure(AuthErrorType.network);
      
    } on ClientException catch (e) {
      _currentUser = null;
      
      // Serveur inaccessible (statusCode 0 ou erreur socket)
      if (e.statusCode == 0 || e.originalError is SocketException) {
        return LoginResult.failure(AuthErrorType.serverDown);
      }
      
      // Identifiants invalides (400 ou 401)
      if (e.statusCode == 400 || e.statusCode == 401) {
        return LoginResult.failure(AuthErrorType.invalidCredentials);
      }
      
      return LoginResult.failure(AuthErrorType.unknown, e.toString());
      
    } catch (e) {
      _currentUser = null;
      return LoginResult.failure(AuthErrorType.unknown, e.toString());
    }
  }

  /// Inscrit un nouvel utilisateur
  /// Le téléphone devient le username, le PIN devient le password
  Future<RegisterResult> register({
    required String firstName,
    required String lastName,
    required String phone,
    required String pin,
  }) async {
    try {
      final normalizedPhone = phone.replaceAll(' ', '');
      final fullName = '$firstName $lastName';
      
      // Créer le compte utilisateur
      await _pb.collection('users').create(body: {
        'username': normalizedPhone,
        'password': pin,
        'passwordConfirm': pin,
        'name': fullName,
        'email': '$normalizedPhone@gestagent.com', // Email fictif requis par PocketBase
      }).timeout(const Duration(seconds: authTimeout));

      return RegisterResult.success();
      
    } on TimeoutException {
      return RegisterResult.failure(AuthErrorType.timeout);
      
    } on SocketException {
      return RegisterResult.failure(AuthErrorType.network);
      
    } on ClientException catch (e) {
      if (e.statusCode == 0 || e.originalError is SocketException) {
        return RegisterResult.failure(AuthErrorType.serverDown);
      }
      
      // Vérifier si c'est une erreur de doublon (username/phone déjà utilisé)
      final responseData = e.response;
      if (responseData['data'] != null) {
        final data = responseData['data'] as Map<String, dynamic>;
        if (data.containsKey('username')) {
          return RegisterResult.failure(AuthErrorType.phoneAlreadyExists);
        }
      }
      
      return RegisterResult.failure(AuthErrorType.unknown, e.toString());
      
    } catch (e) {
      return RegisterResult.failure(AuthErrorType.unknown, e.toString());
    }
  }

  /// Déconnecte l'utilisateur courant
  /// 
  /// Requirements: 1.4
  Future<void> logout() async {
   // Effacer la session persistée
   await _clearPersistedSession();
    _pb.authStore.clear();
    _currentUser = null;
    
  
  }

  /// Vérifie et restaure la session existante
  /// Retourne le statut de la session
  /// 
  /// Requirements: 1.4
  Future<SessionStatus> checkSession() async {
    // D'abord essayer de restaurer depuis SharedPreferences
    if (!_pb.authStore.isValid) {
      await _restoreSession();
    }

    // Pas de session trouvée
    if (!_pb.authStore.isValid || _pb.authStore.record == null) {
      return SessionStatus.noSession;
    }

    // Session locale trouvée, essayer de rafraîchir
    try {
      final authData = await _pb.collection('users').authRefresh()
          .timeout(const Duration(seconds: authTimeout));
      
      if (_pb.authStore.record != null) {
        _currentUser = User.fromJson(_pb.authStore.record!.toJson());
        DatabaseService.instance.setCurrentUser(_currentUser!.id);
        
        // Mettre à jour la session persistée avec les nouvelles données
        _persistSession(authData.token, authData.record.toJson());
        
        return SessionStatus.valid;
      }
    } on TimeoutException {
      // Timeout = problème réseau, garder la session locale
      return _useLocalSession();
    } on SocketException {
      // Pas de connexion, garder la session locale
      return _useLocalSession();
    } on ClientException catch (e) {
      // Erreur réseau (statusCode 0) = garder la session locale
      if (e.statusCode == 0 || e.originalError is SocketException) {
        return _useLocalSession();
      }
      
      // Session invalide/expirée (401, 403) = effacer
      if (e.statusCode == 401 || e.statusCode == 403) {
        _pb.authStore.clear();
        _currentUser = null;
        _clearPersistedSession();
        return SessionStatus.expired;
      }
      
      // Autre erreur serveur, garder la session locale par sécurité
      return _useLocalSession();
    } catch (e) {
      // Erreur inconnue, garder la session locale
      return _useLocalSession();
    }

    return SessionStatus.noSession;
  }

  /// Utilise la session locale sans refresh (mode offline)
  SessionStatus _useLocalSession() {
    if (_pb.authStore.record != null) {
      _currentUser = User.fromJson(_pb.authStore.record!.toJson());
      DatabaseService.instance.setCurrentUser(_currentUser!.id);
      return SessionStatus.validOffline;
    }
    return SessionStatus.noSession;
  }

  /// Tente de rafraîchir la session (pour retry après erreur réseau)
  Future<bool> refreshSession() async {
    try {
      final authData = await _pb.collection('users').authRefresh()
          .timeout(const Duration(seconds: authTimeout));
      
      if (_pb.authStore.record != null) {
        _currentUser = User.fromJson(_pb.authStore.record!.toJson());
        _persistSession(authData.token, authData.record.toJson());
        return true;
      }
    } catch (e) {
      // Silencieux
    }
    return false;
  }

  /// Persiste la session dans SharedPreferences
  Future<void> _persistSession(String token, Map<String, dynamic> userData) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyAuthToken, token);
      await prefs.setString(_keyUserData, jsonEncode(userData));
    } catch (e) {
      // Silencieux - pas critique
    }
  }

  /// Restaure la session depuis SharedPreferences
  Future<void> _restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_keyAuthToken);
      final userDataStr = prefs.getString(_keyUserData);

      if (token != null && userDataStr != null) {
        final userData = jsonDecode(userDataStr) as Map<String, dynamic>;
        // Restaurer le token dans PocketBase authStore
        _pb.authStore.save(token, RecordModel.fromJson(userData));
      }
    } catch (e) {
      // Silencieux - on continue sans session
    }
  }

  /// Efface la session persistée
  Future<void> _clearPersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyAuthToken);
      await prefs.remove(_keyUserData);
    } catch (e) {
      // Silencieux
    }
  }
}
