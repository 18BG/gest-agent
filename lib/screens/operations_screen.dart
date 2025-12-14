import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/operation.dart';
import '../models/client.dart';
import '../providers/providers.dart';
import '../services/local_data_service.dart';
import '../services/auth_service.dart';
import '../utils/constants.dart';
import '../widgets/operation_tile.dart';
import '../widgets/sync_indicator.dart';
import 'edit_operation_screen.dart';
import 'edit_payment_screen.dart';

export '../services/database_service.dart' show DatabaseException;

/// Écran liste des opérations avec filtres
class OperationsScreen extends ConsumerStatefulWidget {
  const OperationsScreen({super.key});

  @override
  ConsumerState<OperationsScreen> createState() => _OperationsScreenState();
}

class _OperationsScreenState extends ConsumerState<OperationsScreen> {
  bool _isDeleting = false;

  // Filtres
  OperationType? _selectedType;
  Client? _selectedClient;
  DateTimeRange? _dateRange;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _loadData());
  }

  /// Loads operations from local database (offline-first)
  /// Requirements: 7.6 - Read operations from local database
  Future<void> _loadData() async {
    try {
      final userId = AuthService.instance.currentUser?.id;
      final localDataService = LocalDataService.instance;
      
      // Load operations from local database
      final operations = await localDataService.getOperations(userId: userId);
      ref.read(appStateProvider.notifier).setOperations(operations);
      
      // Also load clients for filtering
      final clients = await localDataService.getClients(userId: userId);
      ref.read(appStateProvider.notifier).setClients(clients);
    } catch (e) {
      if (mounted) _showError('Erreur de chargement');
    }
  }

  Future<void> _loadMore() async {
    final appState = ref.read(appStateProvider);
    if (!appState.hasMoreOperations || appState.isLoadingMore) return;
    await ref.read(appStateProvider.notifier).loadMoreOperations();
  }

  /// Applique les filtres sur les opérations
  List<Operation> _getFilteredOperations(List<Operation> allOperations) {
    return allOperations.where((op) {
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
  }

  void _clearFilters() {
    setState(() {
      _selectedType = null;
      _selectedClient = null;
      _dateRange = null;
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
    final Widget screen;
    if (op.type == OperationType.paiementClient) {
      screen = EditPaymentScreen(payment: op);
    } else {
      screen = EditOperationScreen(operation: op);
    }
    
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  /// Deletes an operation using LocalDataService (offline-first)
  /// Requirements: 7.5 - Delete operation with balance reversal
  Future<void> _deleteOperation(Operation op) async {
    if (_isDeleting) return;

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
      // Use LocalDataService for offline-first deletion
      // This handles balance reversal automatically
      await LocalDataService.instance.deleteOperation(op.localId);
      ref.read(appStateProvider.notifier).removeOperation(op.localId);
      
      // Reload clients to get updated balances
      final userId = AuthService.instance.currentUser?.id;
      final clients = await LocalDataService.instance.getClients(userId: userId);
      ref.read(appStateProvider.notifier).setClients(clients);
      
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
      setState(() => _dateRange = range);
    }
  }

  bool get _hasFilters =>
      _selectedType != null || _selectedClient != null || _dateRange != null;

  @override
  Widget build(BuildContext context) {
    // Watch le provider - le widget se reconstruit automatiquement quand les données changent
    final appState = ref.watch(appStateProvider);
    final filteredOperations = _getFilteredOperations(appState.operations);
    final isLoading = appState.isLoadingOperations && appState.operations.isEmpty;
    
    return Scaffold(
      backgroundColor: WaveColors.greyLight,
      appBar: AppBar(
        title: const Text('Opérations'),
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        elevation: 0,
        actions: [
          // Indicateur de synchronisation (Requirements 11.3)
          const SyncIndicator(),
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
      body: _buildBody(appState, filteredOperations, isLoading),
    );
  }

  Widget _buildBody(AppStateData appState, List<Operation> filteredOperations, bool isLoading) {
    return Column(
      children: [
        if (_hasFilters) _buildActiveFilters(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadData,
            color: WaveColors.primary,
            child: isLoading
                ? _buildLoading()
                : filteredOperations.isEmpty
                    ? _buildEmpty()
                    : _buildList(appState, filteredOperations),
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
                    style: const TextStyle(fontSize: 18, color: WaveColors.textSecondary),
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

  Widget _buildList(AppStateData appState, List<Operation> filteredOperations) {
    final hasMore = appState.hasMoreOperations && !_hasFilters;
    final isLoadingMore = appState.isLoadingMore;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification && !_hasFilters) {
          final maxScroll = notification.metrics.maxScrollExtent;
          final currentScroll = notification.metrics.pixels;
          if (currentScroll >= maxScroll * 0.8) {
            _loadMore();
          }
        }
        return false;
      },
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: filteredOperations.length + (hasMore ? 1 : 0),
        itemBuilder: (ctx, i) {
          if (i >= filteredOperations.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: isLoadingMore
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton(
                        onPressed: _loadMore,
                        child: const Text('Charger plus'),
                      ),
              ),
            );
          }

          final op = filteredOperations[i];
          return OperationTile(
            operation: op,
            onEdit: () => _editOperation(op),
            onDelete: _isDeleting ? null : () => _deleteOperation(op),
          );
        },
      ),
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
              onDeleted: () => setState(() => _selectedType = null),
              backgroundColor: WaveColors.primary.withValues(alpha: 0.1),
            ),
          if (_selectedClient != null)
            Chip(
              label: Text(_selectedClient!.name),
              onDeleted: () => setState(() => _selectedClient = null),
              backgroundColor: WaveColors.primary.withValues(alpha: 0.1),
            ),
          if (_dateRange != null)
            Chip(
              label: Text(
                '${_dateRange!.start.day}/${_dateRange!.start.month} - ${_dateRange!.end.day}/${_dateRange!.end.month}',
              ),
              onDeleted: () => setState(() => _dateRange = null),
              backgroundColor: WaveColors.primary.withValues(alpha: 0.1),
            ),
        ],
      ),
    );
  }

  void _showFilterSheet() {
    final clients = ref.read(appStateProvider).clients;
    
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
              initialValue: _selectedType,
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
                setState(() => _selectedType = v);
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 16),
            const Text('Client', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            DropdownButtonFormField<Client?>(
              initialValue: _selectedClient,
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
                setState(() => _selectedClient = v);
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
