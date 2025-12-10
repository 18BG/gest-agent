import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_state.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';

/// Provider pour la gestion du capital déclaré et la détection d'écarts
/// Séparé de AppState pour garder le code propre et performant
class CapitalState extends ChangeNotifier {
  // Singleton
  static final CapitalState _instance = CapitalState._internal();
  static CapitalState get instance => _instance;
  CapitalState._internal();

  // Clés SharedPreferences
  static const String _keyDeclaredCapital = 'declared_capital';
  static const String _keyLastCalibrationDate = 'last_calibration_date';

  // Tolérance d'écart (en FCFA) - en dessous on considère que c'est OK
  static const double tolerance = 100;

  // État
  double? _declaredCapital;
  DateTime? _lastCalibrationDate;
  bool _isLoaded = false;

  // Getters
  double? get declaredCapital => _declaredCapital;
  DateTime? get lastCalibrationDate => _lastCalibrationDate;
  bool get isLoaded => _isLoaded;

  /// Capital jamais défini
  bool get needsCapitalSetup => _declaredCapital == null;

  /// Capital calculé depuis AppState
  double get calculatedCapital => AppState.instance.totalCapital;

  /// Différence entre déclaré et calculé
  double get capitalDifference {
    if (_declaredCapital == null) return 0;
    return _declaredCapital! - calculatedCapital;
  }

  /// Écart significatif détecté (au-delà de la tolérance)
  bool get hasCapitalMismatch {
    if (_declaredCapital == null) return false;
    return capitalDifference.abs() > tolerance;
  }

  /// Charge le capital déclaré depuis SharedPreferences
  /// Si rien en local, utilise la valeur du User (déjà chargée au login)
  /// Non-bloquant, appelé au démarrage
  Future<void> load() async {
    if (_isLoaded) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      _declaredCapital = prefs.getDouble(_keyDeclaredCapital);

      final lastCalibStr = prefs.getString(_keyLastCalibrationDate);
      if (lastCalibStr != null) {
        _lastCalibrationDate = DateTime.tryParse(lastCalibStr);
      }

      // Si rien en local, utiliser la valeur du User (déjà chargée au login)
      if (_declaredCapital == null) {
        _loadFromUser();
      }

      _isLoaded = true;
      notifyListeners();
    } catch (e) {
      // Silencieux - on continue sans les données
      _isLoaded = true;
    }
  }

  /// Charge le capital depuis le User courant (déjà en mémoire)
  /// Pas de requête réseau - instantané
  void _loadFromUser() {
    final user = AuthService.instance.currentUser;
    if (user?.declaredCapital != null) {
      _declaredCapital = user!.declaredCapital;
      _saveToPrefs(); // Sauvegarder en local pour la prochaine fois
      notifyListeners();
    }
  }

  /// Synchronise le capital vers PocketBase
  /// Retourne true si succès, false sinon
  Future<bool> syncToPocketBase() async {
    if (_declaredCapital == null) return false;

    try {
      final userId = DatabaseService.instance.currentUserId;
      if (userId == null) return false;

      await DatabaseService.instance.pb.collection('users').update(
        userId,
        body: {'declaredCapital': _declaredCapital},
      );
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Définit le capital déclaré et sauvegarde en local
  Future<void> setDeclaredCapital(double capital) async {
    _declaredCapital = capital;
    _lastCalibrationDate = DateTime.now();
    notifyListeners();

    // Sauvegarde async non-bloquante
    _saveToPrefs();
  }

  /// Recalibre : met le capital déclaré = capital calculé
  Future<void> recalibrate() async {
    await setDeclaredCapital(calculatedCapital);
  }

  /// Efface le capital déclaré (reset)
  Future<void> clear() async {
    _declaredCapital = null;
    _lastCalibrationDate = null;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyDeclaredCapital);
      await prefs.remove(_keyLastCalibrationDate);
    } catch (e) {
      // Silencieux
    }
  }

  /// Vérifie l'écart silencieusement (appelé après chaque opération)
  /// Ne bloque pas l'UI
  void checkMismatchSilently() {
    // Juste notifier les listeners pour mettre à jour les badges
    // Le calcul est instantané (pas d'I/O)
    if (_isLoaded && _declaredCapital != null) {
      notifyListeners();
    }
  }

  /// Sauvegarde en arrière-plan
  Future<void> _saveToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_declaredCapital != null) {
        await prefs.setDouble(_keyDeclaredCapital, _declaredCapital!);
      }
      if (_lastCalibrationDate != null) {
        await prefs.setString(
          _keyLastCalibrationDate,
          _lastCalibrationDate!.toIso8601String(),
        );
      }
    } catch (e) {
      // Silencieux - pas critique
    }
  }
}
