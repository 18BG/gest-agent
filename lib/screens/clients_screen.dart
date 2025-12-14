import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/client.dart';
import '../providers/providers.dart';
import '../services/auth_service.dart';
import '../utils/constants.dart';
import '../widgets/client_tile.dart';
import '../widgets/sync_indicator.dart';
import 'add_client_screen.dart';
import 'client_detail_screen.dart';

export '../services/database_service.dart' show DatabaseException;

/// Écran liste des clients - triés par dette décroissante
class ClientsScreen extends ConsumerStatefulWidget {
  const ClientsScreen({super.key});

  @override
  ConsumerState<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends ConsumerState<ClientsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _loadClients());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Loads clients from local database (offline-first)
  /// Requirements: 6.2 - Read clients from local database
  Future<void> _loadClients() async {
    try {
      final userId = AuthService.instance.currentUser?.id;
      final localDataService = ref.read(localDataServiceProvider);
      final clients = await localDataService.getClients(userId: userId);
      
      // Update the app state with local clients
      ref.read(appStateProvider.notifier).setClients(clients);
    } catch (e) {
      if (mounted) _showError('Erreur de chargement des clients');
    }
  }

  /// Filtre et trie les clients
  List<Client> _getFilteredClients(List<Client> allClients) {
    List<Client> filtered;
    
    if (_searchQuery.isEmpty) {
      filtered = List.from(allClients);
    } else {
      final lowerQuery = _searchQuery.toLowerCase();
      filtered = allClients.where((client) {
        return client.name.toLowerCase().contains(lowerQuery) ||
            client.phone.contains(_searchQuery);
      }).toList();
    }
    
    // Trier par balance décroissante
    filtered.sort((a, b) => b.balance.compareTo(a.balance));
    return filtered;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: WaveColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _navigateToAddClient() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AddClientScreen()),
    );
    
    if (result == true) {
      _loadClients();
    }
  }

  void _navigateToClientDetail(Client client) async {
    final updatedClient = await Navigator.push<Client?>(
      context,
      MaterialPageRoute(
        builder: (_) => ClientDetailScreen(client: client),
      ),
    );

    if (updatedClient != null) {
      ref.read(appStateProvider.notifier).updateClient(updatedClient);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watch le provider - le widget se reconstruit automatiquement
    final appState = ref.watch(appStateProvider);
    final filteredClients = _getFilteredClients(appState.clients);
    final isLoading = appState.isLoadingClients && appState.clients.isEmpty;

    return Scaffold(
      backgroundColor: WaveColors.greyLight,
      appBar: _buildAppBar(),
      body: isLoading ? _buildLoadingState() : _buildBody(appState, filteredClients),
      floatingActionButton: _buildFAB(),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: const Text('Clients'),
      backgroundColor: WaveColors.primary,
      foregroundColor: WaveColors.white,
      elevation: 0,
      actions: [
        // Indicateur de synchronisation (Requirements 11.3)
        const SyncIndicator(),
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: _loadClients,
          tooltip: 'Actualiser',
        ),
      ],
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: CircularProgressIndicator(color: WaveColors.primary),
    );
  }

  Widget _buildBody(AppStateData appState, List<Client> filteredClients) {
    return RefreshIndicator(
      onRefresh: _loadClients,
      color: WaveColors.primary,
      child: Column(
        children: [
          _buildSearchBar(),
          Expanded(
            child: filteredClients.isEmpty
                ? _buildEmptyState()
                : _buildClientsList(appState, filteredClients),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      color: WaveColors.white,
      child: TextField(
        controller: _searchController,
        onChanged: (query) => setState(() => _searchQuery = query),
        decoration: InputDecoration(
          hintText: 'Rechercher un client...',
          prefixIcon: const Icon(Icons.search, color: WaveColors.greyDark),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, color: WaveColors.greyDark),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          filled: true,
          fillColor: WaveColors.greyLight,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final isSearching = _searchQuery.isNotEmpty;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isSearching ? Icons.search_off : Icons.people_outline,
            size: 64,
            color: WaveColors.grey,
          ),
          const SizedBox(height: 16),
          Text(
            isSearching ? 'Aucun client trouvé' : 'Aucun client',
            style: const TextStyle(
              fontSize: 16,
              color: WaveColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isSearching
                ? 'Essayez une autre recherche'
                : 'Ajoutez votre premier client',
            style: const TextStyle(fontSize: 14, color: WaveColors.grey),
          ),
        ],
      ),
    );
  }

  Widget _buildClientsList(AppStateData appState, List<Client> filteredClients) {
    final hasMore = appState.hasMoreClients && _searchQuery.isEmpty;
    final isLoadingMore = appState.isLoadingClients;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification && _searchQuery.isEmpty) {
          final maxScroll = notification.metrics.maxScrollExtent;
          final currentScroll = notification.metrics.pixels;
          if (currentScroll >= maxScroll * 0.8) {
            _loadMore();
          }
        }
        return false;
      },
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: filteredClients.length + (hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= filteredClients.length) {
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

          final client = filteredClients[index];
          return ClientTile(
            client: client,
            onTap: () => _navigateToClientDetail(client),
          );
        },
      ),
    );
  }

  Future<void> _loadMore() async {
    final appState = ref.read(appStateProvider);
    if (!appState.hasMoreClients || appState.isLoadingClients) return;
    await ref.read(appStateProvider.notifier).loadMoreClients();
  }

  Widget _buildFAB() {
    return FloatingActionButton(
      heroTag: 'clients_fab',
      onPressed: _navigateToAddClient,
      backgroundColor: WaveColors.primary,
      foregroundColor: WaveColors.white,
      child: const Icon(Icons.add),
    );
  }
}
