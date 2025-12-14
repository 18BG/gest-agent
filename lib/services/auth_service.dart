import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user.dart';
import 'database_service.dart';
import 'local_database.dart';
import 'sync_engine.dart';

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
  /// Arrête le SyncEngine et efface les données locales
  /// 
  /// Requirements: 1.4, 1.5, 4.1
  Future<void> logout() async {
    // Stop SyncEngine first to prevent any pending sync operations
    // Requirements: 4.1 - Stop SyncEngine on logout
    SyncEngine.instance.stop();
    
    // Clear all local data (clients, operations, sync_queue, etc.)
    // Requirements: 1.5 - Clear LocalDatabase on logout
    await LocalDatabase.instance.clearAll();
    
    // Clear persisted session
    await _clearPersistedSession();
    
    // Clear PocketBase auth store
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

  /// Vérifie la validité du token avec le serveur
  /// Appelé lors de la reprise de l'app et lors de la reconnexion réseau
  /// 
  /// Requirements: 10.1
  Future<TokenValidationResult> verifyToken() async {
    // Check if we have a session first
    if (!_pb.authStore.isValid || _pb.authStore.record == null) {
      return TokenValidationResult.noSession;
    }

    // Check network connectivity
    final connectivityResult = await Connectivity().checkConnectivity();
    final isOnline = !connectivityResult.contains(ConnectivityResult.none);

    if (!isOnline) {
      // Offline - can't verify, assume valid for now
      return TokenValidationResult.offlineAssumeValid;
    }

    try {
      // Try to refresh the token with the server
      final authData = await _pb.collection('users').authRefresh()
          .timeout(const Duration(seconds: authTimeout));

      if (_pb.authStore.isValid && _pb.authStore.record != null) {
        _currentUser = User.fromJson(_pb.authStore.record!.toJson());
        DatabaseService.instance.setCurrentUser(_currentUser!.id);
        
        // Update persisted session
        await _persistSession(authData.token, authData.record.toJson());
        
        // Update sync_status to mark token as valid
        await _updateTokenValidStatus(true);
        
        return TokenValidationResult.valid;
      }
      
      return TokenValidationResult.invalid;
    } on TimeoutException {
      // Network timeout - assume valid
      return TokenValidationResult.offlineAssumeValid;
    } on SocketException {
      // No network - assume valid
      return TokenValidationResult.offlineAssumeValid;
    } on ClientException catch (e) {
      if (e.statusCode == 0 || e.originalError is SocketException) {
        // Network error - assume valid
        return TokenValidationResult.offlineAssumeValid;
      }
      
      // 401/403 = token expired or invalid
      if (e.statusCode == 401 || e.statusCode == 403) {
        await _handleTokenExpired();
        return TokenValidationResult.expired;
      }
      
      // Other server errors - assume valid
      return TokenValidationResult.offlineAssumeValid;
    } catch (e) {
      // Unknown error - assume valid
      return TokenValidationResult.offlineAssumeValid;
    }
  }

  /// Gère l'expiration du token
  /// Met à jour sync_status et arrête le SyncEngine
  /// 
  /// Requirements: 10.2
  Future<void> _handleTokenExpired() async {
    // Update sync_status to mark token as invalid
    await _updateTokenValidStatus(false);
    
    // Stop the sync engine
    SyncEngine.instance.stop();
  }

  /// Met à jour le statut de validité du token dans sync_status
  Future<void> _updateTokenValidStatus(bool isValid) async {
    try {
      final db = await LocalDatabase.instance.database;
      await db.update(
        'sync_status',
        {
          'tokenValid': isValid ? 1 : 0,
          'updatedAt': DateTime.now().toIso8601String(),
        },
        where: 'id = 1',
      );
    } catch (e) {
      // Silently fail - not critical
    }
  }

  /// Re-login après expiration du token
  /// Préserve les données locales et reprend la synchronisation
  /// Vérifie que c'est le même utilisateur qui se reconnecte
  /// 
  /// Requirements: 10.4, 10.5
  Future<LoginResult> relogin(String phone, String pin) async {
    // Store the previous user ID to verify same user is logging back in
    final previousUserId = _currentUser?.id;
    
    try {
      final normalizedPhone = phone.replaceAll(' ', '');
      
      final authData = await _pb.collection('users').authWithPassword(
        '$normalizedPhone@gestagent.com',
        pin,
      ).timeout(const Duration(seconds: authTimeout));
      
      final newUser = User.fromJson(authData.record.toJson());
      
      // Verify same user is logging back in to preserve data integrity
      // If different user, we need to clear local data first
      if (previousUserId != null && previousUserId != newUser.id) {
        // Different user - clear local data before proceeding
        await LocalDatabase.instance.clearAll();
      }
      
      _currentUser = newUser;
      DatabaseService.instance.setCurrentUser(_currentUser!.id);
      
      // Persist the new session
      await _persistSession(authData.token, authData.record.toJson());
      
      // Update sync_status to mark token as valid
      await _updateTokenValidStatus(true);
      
      // Resume sync engine - will process pending queue items
      // Requirements: 10.4 - Resume sync from where it stopped
      SyncEngine.instance.start();
      
      return LoginResult.success();
    } on TimeoutException {
      return LoginResult.failure(AuthErrorType.timeout);
    } on SocketException {
      return LoginResult.failure(AuthErrorType.network);
    } on ClientException catch (e) {
      if (e.statusCode == 0 || e.originalError is SocketException) {
        return LoginResult.failure(AuthErrorType.serverDown);
      }
      if (e.statusCode == 400 || e.statusCode == 401) {
        return LoginResult.failure(AuthErrorType.invalidCredentials);
      }
      return LoginResult.failure(AuthErrorType.unknown, e.toString());
    } catch (e) {
      return LoginResult.failure(AuthErrorType.unknown, e.toString());
    }
  }
}

/// Résultat de la vérification du token
enum TokenValidationResult {
  valid,              // Token valide et rafraîchi
  expired,            // Token expiré (401/403)
  invalid,            // Token invalide
  offlineAssumeValid, // Pas de connexion, on assume valide
  noSession,          // Pas de session
}
