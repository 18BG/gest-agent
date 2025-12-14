import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/providers.dart';
import '../services/auth_service.dart';
import '../services/local_database.dart';
import '../services/local_data_service.dart';
import '../models/operation.dart';
import '../utils/constants.dart';
import '../widgets/sync_indicator.dart';
import 'add_operation_screen.dart';
import 'main_screen.dart';

export '../services/database_service.dart' show DatabaseException, DatabaseErrorType;

/// Écran d'accueil complet (avec navigation)
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const MainScreen();
  }
}

/// Tab Accueil - Dashboard principal
class HomeTab extends ConsumerStatefulWidget {
  const HomeTab({super.key});

  @override
  ConsumerState<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends ConsumerState<HomeTab> {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    // Différer l'appel pour éviter de modifier le provider pendant le build
    Future.microtask(() => _loadData());
  }

  /// Loads data from local database (offline-first)
  /// Requirements: 8.1 - Read balances from local database
  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final userId = AuthService.instance.currentUser?.id;
      
      // Load balances from local database
      final balances = await LocalDatabase.instance.getBalances();
      ref.read(appStateProvider.notifier).setBalances(
        uvBalance: balances.uvBalance,
        cashBalance: balances.cashBalance,
        totalDebts: balances.totalDebts,
      );
      
      // Load operations from local database
      final operations = await LocalDataService.instance.getOperations(userId: userId);
      ref.read(appStateProvider.notifier).setOperations(operations);
      
      // Load clients from local database
      final clients = await LocalDataService.instance.getClients(userId: userId);
      ref.read(appStateProvider.notifier).setClients(clients);
      
      // Calculate total debts from clients (sum of positive balances)
      final totalDebts = clients
          .where((c) => c.balance > 0)
          .fold(0.0, (sum, c) => sum + c.balance);
      ref.read(appStateProvider.notifier).setBalances(totalDebts: totalDebts);
      
      if (mounted) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError('Erreur de chargement des données');
      }
    }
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

  String _formatAmount(double amount) {
    final formatted = amount.abs().toStringAsFixed(0).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]} ',
        );
    return '$formatted FCFA';
  }

  @override
  Widget build(BuildContext context) {
    final hasMismatch = ref.watch(hasCapitalMismatchProvider);
    
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: _buildAppBar(hasMismatch),
      body: _isLoading ? _buildLoadingState() : _buildBody(),
      floatingActionButton: _buildFAB(),
    );
  }

  PreferredSizeWidget _buildAppBar(bool hasMismatch) {
    final userName = AuthService.instance.currentUser?.name ?? 'Agent';

    return AppBar(
      title: Text('Bonjour, $userName'),
      backgroundColor: WaveColors.primary,
      foregroundColor: WaveColors.white,
      elevation: 0,
      actions: [
        // Indicateur de synchronisation (Requirements 11.3)
        const SyncIndicator(),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Badge(
            isLabelVisible: hasMismatch,
            backgroundColor: WaveColors.error,
            smallSize: 8,
            child: ActionChip(
              avatar: const Icon(Icons.account_balance, size: 16, color: WaveColors.primary),
              label: const Text('Bilan', style: TextStyle(fontSize: 12, color: WaveColors.primary)),
              backgroundColor: WaveColors.white,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              onPressed: _showBilanSheet,
            ),
          ),
        ),
      ],
    );
  }

  void _showBilanSheet() {
    final hasMismatch = ref.read(hasCapitalMismatchProvider);
    final capitalDiff = ref.read(capitalDifferenceProvider);
    final data = ref.read(appStateProvider);

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: WaveColors.grey,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Text(
              'Bilan',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),
            _buildBilanRow(
              label: 'Total disponible',
              sublabel: 'UV + Espèces',
              amount: data.totalBalance,
              icon: Icons.account_balance_wallet,
              color: WaveColors.primary,
            ),
            const Divider(height: 24),
            _buildBilanRow(
              label: 'Dettes clients',
              sublabel: 'À récupérer',
              amount: data.totalDebts,
              icon: Icons.warning_amber,
              color: WaveColors.warning,
              isNegative: true,
            ),
            const Divider(height: 24),
            _buildBilanRow(
              label: 'Capital net',
              sublabel: 'Disponible - Dettes',
              amount: data.totalCapital,
              icon: Icons.savings,
              color: data.totalCapital >= 0 ? WaveColors.success : WaveColors.error,
              isBold: true,
            ),
            if (hasMismatch) ...[
              const SizedBox(height: 16),
              _buildMismatchAlert(capitalDiff),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildMismatchAlert(double capitalDiff) {
    final isPositive = capitalDiff > 0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WaveColors.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: WaveColors.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: WaveColors.error, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Écart détecté',
                  style: TextStyle(fontWeight: FontWeight.bold, color: WaveColors.error),
                ),
                Text(
                  isPositive
                      ? 'Il manque ${_formatAmount(capitalDiff)} dans vos comptes'
                      : 'Vous avez ${_formatAmount(capitalDiff.abs())} de plus que prévu',
                  style: const TextStyle(fontSize: 12, color: WaveColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBilanRow({
    required String label,
    required String sublabel,
    required double amount,
    required IconData icon,
    required Color color,
    bool isNegative = false,
    bool isBold = false,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: isBold ? 16 : 14,
                  fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
                ),
              ),
              Text(
                sublabel,
                style: const TextStyle(fontSize: 12, color: WaveColors.textSecondary),
              ),
            ],
          ),
        ),
        Text(
          '${isNegative ? "- " : ""}${_formatAmount(amount.abs())}',
          style: TextStyle(
            fontSize: isBold ? 18 : 16,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: isBold ? color : WaveColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: CircularProgressIndicator(color: WaveColors.primary),
    );
  }

  Widget _buildBody() {
    final data = ref.watch(appStateProvider);
    final recentOperations = data.operations.take(5).toList();

    return RefreshIndicator(
      onRefresh: _loadData,
      color: WaveColors.primary,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBalanceCards(data.uvBalance, data.cashBalance),
            const SizedBox(height: 16),
            _buildDebtsCard(data.totalDebts),
            const SizedBox(height: 24),
            _buildRecentOperations(recentOperations),
          ],
        ),
      ),
    );
  }

  Widget _buildBalanceCards(double uvBalance, double cashBalance) {
    return Row(
      children: [
        Expanded(
          child: _buildBalanceCard(
            title: 'UV',
            amount: uvBalance,
            icon: Icons.account_balance_wallet,
            color: WaveColors.primary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildBalanceCard(
            title: 'Espèces',
            amount: cashBalance,
            icon: Icons.payments,
            color: WaveColors.success,
          ),
        ),
      ],
    );
  }

  Widget _buildBalanceCard({
    required String title,
    required double amount,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  color: WaveColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _formatAmount(amount),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: amount < 0 ? WaveColors.error : WaveColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDebtsCard(double totalDebts) {
    final hasDebts = totalDebts > 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
        border: hasDebts
            ? Border.all(color: WaveColors.warning.withValues(alpha: 0.3), width: 1)
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: hasDebts
                  ? WaveColors.warning.withValues(alpha: 0.1)
                  : WaveColors.success.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              hasDebts ? Icons.warning_amber : Icons.check_circle,
              color: hasDebts ? WaveColors.warning : WaveColors.success,
              size: 24,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Dettes clients',
                  style: TextStyle(fontSize: 14, color: WaveColors.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  hasDebts ? _formatAmount(totalDebts) : 'Aucune dette',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: hasDebts ? WaveColors.warning : WaveColors.success,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentOperations(List<Operation> operations) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Dernières opérations',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
        ),
        const SizedBox(height: 8),
        if (operations.isEmpty)
          _buildEmptyOperations()
        else
          ...operations.map(_buildOperationTile),
      ],
    );
  }

  Widget _buildEmptyOperations() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Column(
        children: [
          Icon(Icons.receipt_long, size: 48, color: WaveColors.grey),
          SizedBox(height: 12),
          Text(
            'Aucune opération',
            style: TextStyle(color: WaveColors.textSecondary, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildOperationTile(Operation operation) {
    final isPositive = operation.type == OperationType.retraitUv ||
        (operation.isPaid && operation.type != OperationType.depotUv);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 5,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: WaveColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              _getOperationIcon(operation.type),
              color: WaveColors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  operation.type.label,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDateTime(operation.createdAt),
                  style: const TextStyle(color: WaveColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _formatAmount(operation.amount),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: isPositive ? WaveColors.success : WaveColors.textPrimary,
                ),
              ),
              if (!operation.isPaid)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: WaveColors.warning.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'Dette',
                    style: TextStyle(
                      fontSize: 10,
                      color: WaveColors.warning,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _getOperationIcon(OperationType type) {
    switch (type) {
      case OperationType.depotUv:
        return Icons.arrow_downward;
      case OperationType.retraitUv:
        return Icons.arrow_upward;
      case OperationType.transfert:
        return Icons.swap_horiz;
      case OperationType.venteCredit:
        return Icons.phone_android;
      case OperationType.approvisionnementUv:
        return Icons.add_card;
      case OperationType.approvisionnementEspece:
        return Icons.account_balance_wallet;
      case OperationType.paiementClient:
        return Icons.payments;
    }
  }

  String _formatDateTime(DateTime dateTime) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dateTime.year, dateTime.month, dateTime.day);

    final time =
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';

    if (date == today) {
      return 'Aujourd\'hui, $time';
    } else if (date == today.subtract(const Duration(days: 1))) {
      return 'Hier, $time';
    } else {
      return '${dateTime.day}/${dateTime.month}/${dateTime.year}, $time';
    }
  }

  Widget _buildFAB() {
    return FloatingActionButton.extended(
      heroTag: 'home_fab',
      onPressed: () async {
        final result = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => const AddOperationScreen()),
        );
        if (result == true) {
          // Les données sont déjà mises à jour via le provider
        }
      },
      backgroundColor: WaveColors.primary,
      foregroundColor: WaveColors.white,
      icon: const Icon(Icons.add),
      label: const Text('Nouvelle opération'),
    );
  }
}
