import 'package:flutter/material.dart';
import '../models/operation.dart';
import '../models/client.dart';
import '../providers/app_state.dart';
import '../services/database_service.dart';
import '../utils/constants.dart';
import '../widgets/operation_tile.dart';
import 'edit_operation_screen.dart';
import 'edit_payment_screen.dart';

export '../services/database_service.dart' show DatabaseException;

/// Écran liste des opérations avec filtres
/// Utilise AppState pour les données
class OperationsScreen extends StatefulWidget {
  const OperationsScreen({super.key});

  @override
  State<OperationsScreen> createState() => _OperationsScreenState();
}

class _OperationsScreenState extends State<OperationsScreen> {
  List<Operation> _filteredOperations = [];
  bool _isLoading = true;
  bool _isDeleting = false; // Pour éviter les clics multiples

  // Filtres
  OperationType? _selectedType;
  Client? _selectedClient;
  DateTimeRange? _dateRange;

  @override
  void initState() {
    super.initState();
    _loadData();
    // Écouter les changements du provider
    AppState.instance.addListener(_onAppStateChanged);
  }

  @override
  void dispose() {
    AppState.instance.removeListener(_onAppStateChanged);
    super.dispose();
  }

  void _onAppStateChanged() {
    if (mounted) {
      // Différer le setState pour éviter l'erreur "setState during build"
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyFilters();
      });
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      await AppState.instance.loadOperations(force: true);
      await AppState.instance.loadClients();
      if (mounted) {
        setState(() {
          _filteredOperations = AppState.instance.operations;
          _isLoading = false;
        });
      }
    } on DatabaseException catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError(e.userMessage);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError('Erreur de chargement');
      }
    }
  }

  void _applyFilters() {
    final allOperations = AppState.instance.operations;
    setState(() {
      _filteredOperations = allOperations.where((op) {
        if (_selectedType != null && op.type != _selectedType) return false;
        if (_selectedClient != null && op.clientId != _selectedClient!.id) return false;
        if (_dateRange != null) {
          if (op.createdAt.isBefore(_dateRange!.start) ||
              op.createdAt.isAfter(_dateRange!.end.add(const Duration(days: 1)))) {
            return false;
          }
        }
        return true;
      }).toList();
    });
  }

  void _clearFilters() {
    setState(() {
      _selectedType = null;
      _selectedClient = null;
      _dateRange = null;
      _filteredOperations = AppState.instance.operations;
    });
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: WaveColors.error),
    );
  }

  void _showSuccess(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: WaveColors.success),
    );
  }

  Future<void> _editOperation(Operation op) async {
    // Rediriger vers la bonne page selon le type d'opération
    final Widget screen;
    if (op.type == OperationType.paiementClient) {
      screen = EditPaymentScreen(payment: op);
    } else {
      screen = EditOperationScreen(operation: op);
    }
    
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (result == true) {
      _applyFilters();
    }
  }

  Future<void> _deleteOperation(Operation op) async {
    if (_isDeleting) return; // Éviter les clics multiples

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer ?'),
        content: Text('${op.type.label} - ${op.amount.toStringAsFixed(0)} FCFA'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: WaveColors.error),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _isDeleting = true);

    try {
      // Ajuster le solde client selon le type d'opération
      if (op.clientId != null) {
        final client = await DatabaseService.instance.getClient(op.clientId!);
        if (client != null) {
          double newBalance = client.balance;
          
          if (op.type == OperationType.paiementClient) {
            // Paiement client : annuler = ajouter le montant au solde (restaurer la dette)
            newBalance = client.balance + op.amount;
          } else if (!op.isPaid) {
            // Opération non payée : annuler = retirer le montant du solde (retirer la dette)
            newBalance = client.balance - op.amount;
          }
          
          if (newBalance != client.balance) {
            await DatabaseService.instance.updateClientBalance(op.clientId!, newBalance);
            AppState.instance.updateClient(client.copyWith(balance: newBalance));
          }
        }
      }

      await DatabaseService.instance.deleteOperation(op.id);
      
      // Mettre à jour le provider
      AppState.instance.removeOperation(op.id);
      
      _showSuccess('Supprimé');
    } catch (e) {
      _showError('Erreur lors de la suppression');
    } finally {
      if (mounted) {
        setState(() => _isDeleting = false);
      }
    }
  }

  Future<void> _selectDateRange() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _dateRange,
      locale: const Locale('fr', 'FR'),
    );
    if (range != null) {
      _dateRange = range;
      _applyFilters();
    }
  }

  bool get _hasFilters =>
      _selectedType != null || _selectedClient != null || _dateRange != null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WaveColors.greyLight,
      appBar: AppBar(
        title: const Text('Opérations'),
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        elevation: 0,
        actions: [
          if (_hasFilters)
            IconButton(
              icon: const Icon(Icons.clear),
              onPressed: _clearFilters,
              tooltip: 'Effacer filtres',
            ),
          IconButton(
            icon: const Icon(Icons.filter_list),
            onPressed: _showFilterSheet,
            tooltip: 'Filtrer',
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    return Column(
      children: [
        if (_hasFilters) _buildActiveFilters(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadData,
            color: WaveColors.primary,
            child: _isLoading
                ? _buildLoading()
                : _filteredOperations.isEmpty
                    ? _buildEmpty()
                    : _buildList(),
          ),
        ),
      ],
    );
  }

  Widget _buildLoading() {
    return const Center(
      child: CircularProgressIndicator(color: WaveColors.primary),
    );
  }

  Widget _buildEmpty() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.receipt_long, size: 64, color: WaveColors.grey),
                  const SizedBox(height: 16),
                  Text(
                    _hasFilters ? 'Aucun résultat' : 'Aucune opération',
                    style: const TextStyle(
                      fontSize: 18,
                      color: WaveColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _loadData,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Actualiser'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: WaveColors.primary,
                      foregroundColor: WaveColors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildList() {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: _filteredOperations.length,
      itemBuilder: (ctx, i) {
        final op = _filteredOperations[i];
        return OperationTile(
          operation: op,
          onEdit: () => _editOperation(op),
          onDelete: _isDeleting ? null : () => _deleteOperation(op),
        );
      },
    );
  }

  Widget _buildActiveFilters() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: WaveColors.white,
      child: Wrap(
        spacing: 8,
        children: [
          if (_selectedType != null)
            Chip(
              label: Text(_selectedType!.label),
              onDeleted: () {
                _selectedType = null;
                _applyFilters();
              },
              backgroundColor: WaveColors.primary.withValues(alpha: 0.1),
            ),
          if (_selectedClient != null)
            Chip(
              label: Text(_selectedClient!.name),
              onDeleted: () {
                _selectedClient = null;
                _applyFilters();
              },
              backgroundColor: WaveColors.primary.withValues(alpha: 0.1),
            ),
          if (_dateRange != null)
            Chip(
              label: Text(
                '${_dateRange!.start.day}/${_dateRange!.start.month} - ${_dateRange!.end.day}/${_dateRange!.end.month}',
              ),
              onDeleted: () {
                _dateRange = null;
                _applyFilters();
              },
              backgroundColor: WaveColors.primary.withValues(alpha: 0.1),
            ),
        ],
      ),
    );
  }

  void _showFilterSheet() {
    final clients = AppState.instance.clients;
    
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Filtrer les opérations',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            const Text('Type', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            DropdownButtonFormField<OperationType?>(
              value: _selectedType,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('Tous les types')),
                ...OperationType.values.map(
                  (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                ),
              ],
              onChanged: (v) {
                _selectedType = v;
                _applyFilters();
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 16),
            const Text('Client', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            DropdownButtonFormField<Client?>(
              value: _selectedClient,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('Tous les clients')),
                ...clients.map(
                  (c) => DropdownMenuItem(value: c, child: Text(c.name)),
                ),
              ],
              onChanged: (v) {
                _selectedClient = v;
                _applyFilters();
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _selectDateRange();
                },
                icon: const Icon(Icons.date_range),
                label: Text(
                  _dateRange != null ? 'Modifier la période' : 'Filtrer par date',
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}
