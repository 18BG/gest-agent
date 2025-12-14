// ============================================
// RIVERPOD PROVIDERS - Guide pour débutants
// ============================================
//
// Riverpod utilise des "providers" pour gérer l'état.
//
// Types de providers principaux :
// - Provider : valeur simple, read-only
// - StateProvider : valeur simple, modifiable
// - NotifierProvider : état complexe avec logique (ce qu'on utilise ici)
// - FutureProvider : pour les données async
//
// Comment ça marche :
// 1. On définit un provider (variable globale)
// 2. Les widgets "watch" le provider pour recevoir les mises à jour
// 3. Quand l'état change, seuls les widgets qui watch sont reconstruits
//
// Avantages vs Singleton :
// - Pas besoin de addListener/removeListener manuels
// - Testing facile (on peut override les providers)
// - Dispose automatique quand plus utilisé

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/client.dart';
import '../models/operation.dart';
import '../services/database_service.dart';
import '../services/auth_service.dart';
import '../services/local_data_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Re-export sync status provider for convenience
export 'sync_status_provider.dart';

// ============================================
// APP STATE PROVIDER
// ============================================

/// État de l'application (clients, opérations, balances)
class AppStateData {
  final List<Client> clients;
  final List<Operation> operations;
  final double uvBalance;
  final double cashBalance;
  final double totalDebts;
  
  // Pagination
  final int currentOperationsPage;
  final int currentClientsPage;
  final bool hasMoreOperations;
  final bool hasMoreClients;
  
  // Loading states
  final bool isLoadingClients;
  final bool isLoadingOperations;
  final bool isLoadingBalances;
  final bool isLoadingMore;

  const AppStateData({
    this.clients = const [],
    this.operations = const [],
    this.uvBalance = 0,
    this.cashBalance = 0,
    this.totalDebts = 0,
    this.currentOperationsPage = 1,
    this.currentClientsPage = 1,
    this.hasMoreOperations = true,
    this.hasMoreClients = true,
    this.isLoadingClients = false,
    this.isLoadingOperations = false,
    this.isLoadingBalances = false,
    this.isLoadingMore = false,
  });

  // Getters calculés
  double get totalBalance => uvBalance + cashBalance;
  double get totalCapital => uvBalance + cashBalance + totalDebts;

  /// Crée une copie avec des valeurs modifiées (immutabilité)
  AppStateData copyWith({
    List<Client>? clients,
    List<Operation>? operations,
    double? uvBalance,
    double? cashBalance,
    double? totalDebts,
    int? currentOperationsPage,
    int? currentClientsPage,
    bool? hasMoreOperations,
    bool? hasMoreClients,
    bool? isLoadingClients,
    bool? isLoadingOperations,
    bool? isLoadingBalances,
    bool? isLoadingMore,
  }) {
    return AppStateData(
      clients: clients ?? this.clients,
      operations: operations ?? this.operations,
      uvBalance: uvBalance ?? this.uvBalance,
      cashBalance: cashBalance ?? this.cashBalance,
      totalDebts: totalDebts ?? this.totalDebts,
      currentOperationsPage: currentOperationsPage ?? this.currentOperationsPage,
      currentClientsPage: currentClientsPage ?? this.currentClientsPage,
      hasMoreOperations: hasMoreOperations ?? this.hasMoreOperations,
      hasMoreClients: hasMoreClients ?? this.hasMoreClients,
      isLoadingClients: isLoadingClients ?? this.isLoadingClients,
      isLoadingOperations: isLoadingOperations ?? this.isLoadingOperations,
      isLoadingBalances: isLoadingBalances ?? this.isLoadingBalances,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

/// Notifier qui gère la logique de AppState
/// C'est ici qu'on met toute la logique métier
class AppStateNotifier extends Notifier<AppStateData> {
  static const int _pageSize = 15;

  @override
  AppStateData build() {
    // État initial
    return const AppStateData();
  }

  /// Charge la première page de clients
  Future<void> loadClients({bool force = false}) async {
    if (state.isLoadingClients) return;
    if (!force && state.clients.isNotEmpty) return;

    state = state.copyWith(
      isLoadingClients: true,
      currentClientsPage: 1,
      hasMoreClients: true,
    );

    try {
      final clients = await DatabaseService.instance.getClientsPaginated(
        page: 1,
        perPage: _pageSize,
      );
      state = state.copyWith(
        clients: clients,
        hasMoreClients: clients.length >= _pageSize,
        isLoadingClients: false,
      );
    } catch (e) {
      state = state.copyWith(isLoadingClients: false);
    }
  }

  /// Charge plus de clients (pagination)
  Future<void> loadMoreClients() async {
    if (state.isLoadingClients || !state.hasMoreClients) return;

    state = state.copyWith(isLoadingClients: true);

    try {
      final nextPage = state.currentClientsPage + 1;
      final clients = await DatabaseService.instance.getClientsPaginated(
        page: nextPage,
        perPage: _pageSize,
      );

      if (clients.isNotEmpty) {
        state = state.copyWith(
          clients: [...state.clients, ...clients],
          currentClientsPage: nextPage,
          hasMoreClients: clients.length >= _pageSize,
          isLoadingClients: false,
        );
      } else {
        state = state.copyWith(hasMoreClients: false, isLoadingClients: false);
      }
    } catch (e) {
      state = state.copyWith(isLoadingClients: false);
    }
  }

  /// Charge la première page d'opérations
  Future<void> loadOperations({bool force = false}) async {
    if (state.isLoadingOperations) return;
    if (!force && state.operations.isNotEmpty) return;

    state = state.copyWith(
      isLoadingOperations: true,
      currentOperationsPage: 1,
      hasMoreOperations: true,
    );

    try {
      final ops = await DatabaseService.instance.getOperationsPaginated(
        page: 1,
        perPage: _pageSize,
      );
      state = state.copyWith(
        operations: ops,
        hasMoreOperations: ops.length >= _pageSize,
        isLoadingOperations: false,
      );
    } catch (e) {
      state = state.copyWith(isLoadingOperations: false);
    }
  }

  /// Charge plus d'opérations (pagination)
  Future<void> loadMoreOperations() async {
    if (state.isLoadingMore || !state.hasMoreOperations) return;

    state = state.copyWith(isLoadingMore: true);

    try {
      final nextPage = state.currentOperationsPage + 1;
      final ops = await DatabaseService.instance.getOperationsPaginated(
        page: nextPage,
        perPage: _pageSize,
      );

      if (ops.isNotEmpty) {
        state = state.copyWith(
          operations: [...state.operations, ...ops],
          currentOperationsPage: nextPage,
          hasMoreOperations: ops.length >= _pageSize,
          isLoadingMore: false,
        );
      } else {
        state = state.copyWith(hasMoreOperations: false, isLoadingMore: false);
      }
    } catch (e) {
      state = state.copyWith(isLoadingMore: false);
    }
  }

  /// Charge les balances (UV, espèces, dettes)
  Future<void> loadBalances({bool force = false}) async {
    if (state.isLoadingBalances) return;

    state = state.copyWith(isLoadingBalances: true);

    try {
      final balances = await DatabaseService.instance.getAllBalances();
      state = state.copyWith(
        uvBalance: balances.uv,
        cashBalance: balances.cash,
        totalDebts: balances.debts,
        isLoadingBalances: false,
      );
    } catch (e) {
      state = state.copyWith(isLoadingBalances: false);
      rethrow;
    }
  }

  /// Charge tout
  Future<void> loadAll({bool force = false}) async {
    await loadBalances(force: force);
    // Lancer en parallèle sans attendre
    loadClients(force: force);
    loadOperations(force: force);
  }

  /// Rafraîchit tout
  Future<void> refreshAll() async {
    await loadAll(force: true);
  }

  /// Ajoute une opération localement
  void addOperation(Operation operation) {
    state = state.copyWith(
      operations: [operation, ...state.operations],
    );
    loadBalances(force: true);
  }

  /// Met à jour une opération localement
  void updateOperation(Operation operation) {
    final index = state.operations.indexWhere((o) => o.id == operation.id);
    if (index != -1) {
      final newOps = [...state.operations];
      newOps[index] = operation;
      state = state.copyWith(operations: newOps);
    }
    loadBalances(force: true);
  }

  /// Supprime une opération localement
  void removeOperation(String operationId) {
    state = state.copyWith(
      operations: state.operations.where((o) => o.id != operationId).toList(),
    );
    loadBalances(force: true);
  }

  /// Ajoute un client localement
  void addClient(Client client) {
    final newClients = [client, ...state.clients];
    newClients.sort((a, b) => b.balance.compareTo(a.balance));
    state = state.copyWith(clients: newClients);
  }

  /// Met à jour un client localement
  void updateClient(Client client) {
    final index = state.clients.indexWhere((c) => c.id == client.id);
    if (index != -1) {
      final newClients = [...state.clients];
      newClients[index] = client;
      newClients.sort((a, b) => b.balance.compareTo(a.balance));
      state = state.copyWith(clients: newClients);
    }
    loadBalances(force: true);
  }

  /// Supprime un client localement
  void removeClient(String clientId) {
    state = state.copyWith(
      clients: state.clients.where((c) => c.id != clientId).toList(),
    );
    loadBalances(force: true);
  }

  /// Sets clients directly (for offline-first loading from LocalDataService)
  /// Requirements: 6.2
  void setClients(List<Client> clients) {
    // Sort by balance descending (highest debt first)
    final sortedClients = List<Client>.from(clients)
      ..sort((a, b) => b.balance.compareTo(a.balance));
    state = state.copyWith(
      clients: sortedClients,
      isLoadingClients: false,
      hasMoreClients: false, // Local data doesn't paginate
    );
  }

  /// Sets operations directly (for offline-first loading from LocalDataService)
  /// Requirements: 7.6
  void setOperations(List<Operation> operations) {
    state = state.copyWith(
      operations: operations,
      isLoadingOperations: false,
      hasMoreOperations: false, // Local data doesn't paginate
    );
  }

  /// Sets balances directly (for offline-first loading from local database)
  /// Requirements: 8.1
  void setBalances({double? uvBalance, double? cashBalance, double? totalDebts}) {
    state = state.copyWith(
      uvBalance: uvBalance ?? state.uvBalance,
      cashBalance: cashBalance ?? state.cashBalance,
      totalDebts: totalDebts ?? state.totalDebts,
      isLoadingBalances: false,
    );
  }

  /// Réinitialise l'état (pour déconnexion)
  void clear() {
    state = const AppStateData();
  }
}

/// Le provider principal pour AppState
/// Usage: ref.watch(appStateProvider) pour lire
///        ref.read(appStateProvider.notifier).loadClients() pour les actions
final appStateProvider = NotifierProvider<AppStateNotifier, AppStateData>(
  AppStateNotifier.new,
);


// ============================================
// CAPITAL STATE PROVIDER
// ============================================

/// État du capital déclaré
class CapitalStateData {
  final double? declaredCapital;
  final DateTime? lastCalibrationDate;
  final bool isLoaded;

  const CapitalStateData({
    this.declaredCapital,
    this.lastCalibrationDate,
    this.isLoaded = false,
  });

  /// Tolérance d'écart (en FCFA)
  static const double tolerance = 100;

  /// Capital jamais défini
  bool get needsCapitalSetup => declaredCapital == null;

  CapitalStateData copyWith({
    double? declaredCapital,
    DateTime? lastCalibrationDate,
    bool? isLoaded,
    bool clearCapital = false,
  }) {
    return CapitalStateData(
      declaredCapital: clearCapital ? null : (declaredCapital ?? this.declaredCapital),
      lastCalibrationDate: clearCapital ? null : (lastCalibrationDate ?? this.lastCalibrationDate),
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}

/// Notifier pour le capital
class CapitalStateNotifier extends Notifier<CapitalStateData> {
  static const String _keyDeclaredCapital = 'declared_capital';
  static const String _keyLastCalibrationDate = 'last_calibration_date';

  @override
  CapitalStateData build() {
    return const CapitalStateData();
  }

  /// Capital calculé depuis AppState
  double get calculatedCapital {
    final appState = ref.read(appStateProvider);
    return appState.totalCapital;
  }

  /// Différence entre déclaré et calculé
  double get capitalDifference {
    if (state.declaredCapital == null) return 0;
    return state.declaredCapital! - calculatedCapital;
  }

  /// Écart significatif détecté
  bool get hasCapitalMismatch {
    if (state.declaredCapital == null) return false;
    return capitalDifference.abs() > CapitalStateData.tolerance;
  }

  /// Charge le capital depuis SharedPreferences
  Future<void> load() async {
    if (state.isLoaded) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final capital = prefs.getDouble(_keyDeclaredCapital);
      
      DateTime? lastCalib;
      final lastCalibStr = prefs.getString(_keyLastCalibrationDate);
      if (lastCalibStr != null) {
        lastCalib = DateTime.tryParse(lastCalibStr);
      }

      // Si rien en local, utiliser la valeur du User
      double? finalCapital = capital;
      if (finalCapital == null) {
        final user = AuthService.instance.currentUser;
        if (user?.declaredCapital != null) {
          finalCapital = user!.declaredCapital;
          _saveToPrefs(finalCapital, lastCalib);
        }
      }

      state = state.copyWith(
        declaredCapital: finalCapital,
        lastCalibrationDate: lastCalib,
        isLoaded: true,
      );
    } catch (e) {
      state = state.copyWith(isLoaded: true);
    }
  }

  /// Synchronise le capital vers PocketBase
  Future<bool> syncToPocketBase() async {
    if (state.declaredCapital == null) return false;

    try {
      final userId = DatabaseService.instance.currentUserId;
      if (userId == null) return false;

      await DatabaseService.instance.pb.collection('users').update(
        userId,
        body: {'declaredCapital': state.declaredCapital},
      );
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Définit le capital déclaré
  Future<void> setDeclaredCapital(double capital) async {
    final now = DateTime.now();
    state = state.copyWith(
      declaredCapital: capital,
      lastCalibrationDate: now,
    );
    _saveToPrefs(capital, now);
  }

  /// Recalibre : met le capital déclaré = capital calculé
  Future<void> recalibrate() async {
    await setDeclaredCapital(calculatedCapital);
  }

  /// Efface le capital déclaré
  Future<void> clear() async {
    state = state.copyWith(clearCapital: true);

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyDeclaredCapital);
      await prefs.remove(_keyLastCalibrationDate);
    } catch (e) {
      // Silencieux
    }
  }

  /// Sauvegarde en arrière-plan
  Future<void> _saveToPrefs(double? capital, DateTime? lastCalib) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (capital != null) {
        await prefs.setDouble(_keyDeclaredCapital, capital);
      }
      if (lastCalib != null) {
        await prefs.setString(_keyLastCalibrationDate, lastCalib.toIso8601String());
      }
    } catch (e) {
      // Silencieux
    }
  }
}

/// Provider pour le capital
final capitalStateProvider = NotifierProvider<CapitalStateNotifier, CapitalStateData>(
  CapitalStateNotifier.new,
);

// ============================================
// PROVIDERS DÉRIVÉS (calculés automatiquement)
// ============================================

/// Provider pour savoir si on a un écart de capital
/// Se met à jour automatiquement quand appState ou capitalState change
final hasCapitalMismatchProvider = Provider<bool>((ref) {
  final capital = ref.watch(capitalStateProvider);
  final appState = ref.watch(appStateProvider);
  
  if (capital.declaredCapital == null) return false;
  final diff = capital.declaredCapital! - appState.totalCapital;
  return diff.abs() > CapitalStateData.tolerance;
});

/// Provider pour la différence de capital
final capitalDifferenceProvider = Provider<double>((ref) {
  final capital = ref.watch(capitalStateProvider);
  final appState = ref.watch(appStateProvider);
  
  if (capital.declaredCapital == null) return 0;
  return capital.declaredCapital! - appState.totalCapital;
});


// ============================================
// LOCAL DATA SERVICE PROVIDER
// ============================================

/// Provider pour accéder au LocalDataService
/// Usage: ref.read(localDataServiceProvider) pour accéder au service
/// 
/// Note: LocalDataService est un singleton, ce provider permet
/// de l'injecter facilement dans les widgets et de faciliter les tests
final localDataServiceProvider = Provider<LocalDataService>((ref) {
  return LocalDataService.instance;
});
