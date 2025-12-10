import 'package:flutter/foundation.dart';
import '../models/client.dart';
import '../models/operation.dart';
import '../services/database_service.dart';

/// Provider global pour l'état de l'application
/// Gère les clients, opérations et balances de manière centralisée
class AppState extends ChangeNotifier {
  // Singleton
  static final AppState _instance = AppState._internal();
  static AppState get instance => _instance;
  AppState._internal();

  // État
  List<Client> _clients = [];
  List<Operation> _operations = [];
  double _uvBalance = 0;
  double _cashBalance = 0;
  double _totalDebts = 0;

  // Loading states
  bool _isLoadingClients = false;
  bool _isLoadingOperations = false;
  bool _isLoadingBalances = false;

  // Getters
  List<Client> get clients => _clients;
  List<Operation> get operations => _operations;
  double get uvBalance => _uvBalance;
  double get cashBalance => _cashBalance;
  double get totalDebts => _totalDebts;
  double get totalBalance => _uvBalance + _cashBalance;
  double get totalCapital => _uvBalance + _cashBalance + _totalDebts;
  bool get isLoadingClients => _isLoadingClients;
  bool get isLoadingOperations => _isLoadingOperations;
  bool get isLoadingBalances => _isLoadingBalances;

  /// Charge tous les clients
  Future<void> loadClients({bool force = false}) async {
    if (_isLoadingClients) return;
    if (!force && _clients.isNotEmpty) return;

    _isLoadingClients = true;
    notifyListeners();

    try {
      _clients = await DatabaseService.instance.getClients();
    } catch (e) {
      // Garder les anciennes données en cas d'erreur
      rethrow;
    } finally {
      _isLoadingClients = false;
      notifyListeners();
    }
  }

  /// Charge toutes les opérations
  Future<void> loadOperations({bool force = false, int limit = 200}) async {
    if (_isLoadingOperations) return;
    if (!force && _operations.isNotEmpty) return;

    _isLoadingOperations = true;
    notifyListeners();

    try {
      _operations = await DatabaseService.instance.getOperations(limit: limit);
    } catch (e) {
      rethrow;
    } finally {
      _isLoadingOperations = false;
      notifyListeners();
    }
  }

  /// Charge les balances (UV, espèces, dettes)
  Future<void> loadBalances({bool force = false}) async {
    if (_isLoadingBalances) return;

    _isLoadingBalances = true;
    notifyListeners();

    try {
      final balances = await DatabaseService.instance.getAllBalances();
      _uvBalance = balances.uv;
      _cashBalance = balances.cash;
      _totalDebts = balances.debts;
    } catch (e) {
      rethrow;
    } finally {
      _isLoadingBalances = false;
      notifyListeners();
    }
  }

  /// Charge tout (clients, opérations, balances)
  Future<void> loadAll({bool force = false}) async {
    await Future.wait([
      loadClients(force: force),
      loadOperations(force: force),
      loadBalances(force: force),
    ]);
  }

  /// Rafraîchit tout
  Future<void> refreshAll() async {
    await loadAll(force: true);
  }

  /// Ajoute une opération localement et rafraîchit les balances
  void addOperation(Operation operation) {
    _operations.insert(0, operation);
    notifyListeners();
    // Rafraîchir les balances en arrière-plan
    loadBalances(force: true);
  }

  /// Met à jour une opération localement
  void updateOperation(Operation operation) {
    final index = _operations.indexWhere((o) => o.id == operation.id);
    if (index != -1) {
      _operations[index] = operation;
      notifyListeners();
    }
    loadBalances(force: true);
  }

  /// Supprime une opération localement
  void removeOperation(String operationId) {
    _operations.removeWhere((o) => o.id == operationId);
    notifyListeners();
    loadBalances(force: true);
  }

  /// Ajoute un client localement
  void addClient(Client client) {
    _clients.insert(0, client);
    _sortClients();
    notifyListeners();
  }

  /// Met à jour un client localement
  void updateClient(Client client) {
    final index = _clients.indexWhere((c) => c.id == client.id);
    if (index != -1) {
      _clients[index] = client;
      _sortClients();
      notifyListeners();
    }
    loadBalances(force: true);
  }

  /// Supprime un client localement
  void removeClient(String clientId) {
    _clients.removeWhere((c) => c.id == clientId);
    notifyListeners();
    loadBalances(force: true);
  }

  /// Trie les clients par dette décroissante
  void _sortClients() {
    _clients.sort((a, b) => b.balance.compareTo(a.balance));
  }

  /// Réinitialise l'état (pour déconnexion)
  void clear() {
    _clients = [];
    _operations = [];
    _uvBalance = 0;
    _cashBalance = 0;
    _totalDebts = 0;
    notifyListeners();
  }
}
