import 'package:flutter/material.dart';
import '../models/client.dart';
import '../models/operation.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../utils/constants.dart';
import '../widgets/operation_tile.dart';
import 'edit_operation_screen.dart';

export '../services/database_service.dart' show DatabaseException;

/// Écran détail client - affiche infos, solde (dette/crédit), historique
class ClientDetailScreen extends StatefulWidget {
  final Client client;

  const ClientDetailScreen({super.key, required this.client});

  @override
  State<ClientDetailScreen> createState() => _ClientDetailScreenState();
}

class _ClientDetailScreenState extends State<ClientDetailScreen> {
  late Client _client;
  List<Operation> _clientOperations = [];
  bool _isLoading = true;
  bool _isPaymentFormVisible = false;
  bool _isSubmittingPayment = false;
  bool _isDeletingOperation = false;
  final TextEditingController _paymentController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _client = widget.client;
    _loadClientData();
  }

  @override
  void dispose() {
    _paymentController.dispose();
    super.dispose();
  }

  Future<void> _loadClientData() async {
    setState(() => _isLoading = true);

    try {
      final updatedClient = await DatabaseService.instance.getClient(_client.id);
      if (updatedClient != null) {
        _client = updatedClient;
      }

      await _loadClientOperations();

      if (mounted) {
        setState(() => _isLoading = false);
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

  /// Charge uniquement les opérations du client (plus léger)
  Future<void> _loadClientOperations() async {
    try {
      final allOperations = await DatabaseService.instance.getOperations();
      final clientOps = allOperations
          .where((op) => op.clientId == _client.id)
          .toList();

      if (mounted) {
        setState(() => _clientOperations = clientOps);
      }
    } catch (e) {
      // Silencieux
    }
  }

  String _formatAmount(double amount) {
    final formatted = amount.abs().toStringAsFixed(0).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]} ',
        );
    return '$formatted FCFA';
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: WaveColors.error, behavior: SnackBarBehavior.floating),
    );
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: WaveColors.success, behavior: SnackBarBehavior.floating),
    );
  }

  void _togglePaymentForm() {
    setState(() {
      _isPaymentFormVisible = !_isPaymentFormVisible;
      if (!_isPaymentFormVisible) _paymentController.clear();
    });
  }

  /// Enregistre un paiement - peut créer un crédit si montant > dette
  Future<void> _submitPayment() async {
    if (_isSubmittingPayment) return; // Éviter les clics multiples
    if (!_formKey.currentState!.validate()) return;

    final amount = double.tryParse(_paymentController.text) ?? 0;
    if (amount <= 0) {
      _showError('Montant invalide');
      return;
    }

    setState(() => _isSubmittingPayment = true);

    try {
      // Créer une opération de type paiementClient
      final operation = Operation(
        id: '',
        clientId: _client.id,
        type: OperationType.paiementClient,
        amount: amount,
        isPaid: true,
        userId: DatabaseService.instance.currentUserId ?? '',
        createdAt: DateTime.now(),
      );

      await DatabaseService.instance.createOperation(operation);

      // Mettre à jour le solde: balance - paiement
      final newBalance = _client.balance - amount;
      await DatabaseService.instance.updateClientBalance(_client.id, newBalance);

      // Mettre à jour le client local
      _client = _client.copyWith(balance: newBalance);

      await NotificationService.instance.showOperationConfirmation(
        operationType: 'Paiement Client',
        amount: amount,
        clientName: _client.name,
      );

      _showSuccess('Paiement enregistré');
      _paymentController.clear();
      setState(() {
        _isPaymentFormVisible = false;
        _isSubmittingPayment = false;
      });

      // Recharger les opérations du client
      _loadClientOperations();
    } on DatabaseException catch (e) {
      if (mounted) {
        setState(() => _isSubmittingPayment = false);
        _showError(e.userMessage);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmittingPayment = false);
        _showError('Erreur lors de l\'enregistrement');
      }
    }
  }

  /// Retourne le client mis à jour à l'écran précédent
  void _goBack() {
    Navigator.pop(context, _client);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        backgroundColor: WaveColors.greyLight,
        appBar: AppBar(
          title: Text(_client.name),
          backgroundColor: WaveColors.primary,
          foregroundColor: WaveColors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _goBack,
          ),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loadClientData, tooltip: 'Actualiser'),
          ],
        ),
        body: _isLoading ? _buildLoadingState() : _buildBody(),
      ),
    );
  }

  Widget _buildLoadingState() {
    return const Center(child: CircularProgressIndicator(color: WaveColors.primary));
  }

  Widget _buildBody() {
    return RefreshIndicator(
      onRefresh: _loadClientData,
      color: WaveColors.primary,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildClientInfoCard(),
            const SizedBox(height: 16),
            _buildPaymentButton(),
            if (_isPaymentFormVisible) ...[
              const SizedBox(height: 16),
              _buildPaymentForm(),
            ],
            const SizedBox(height: 24),
            _buildOperationsHistory(),
          ],
        ),
      ),
    );
  }

  /// Card avec infos client et solde (dette/crédit/à jour)
  Widget _buildClientInfoCard() {
    // Déterminer le statut
    final Color statusColor;
    final Color bgColor;
    final IconData statusIcon;
    final String statusLabel;
    final String statusValue;

    if (_client.hasDebt) {
      statusColor = WaveColors.error;
      bgColor = WaveColors.error.withValues(alpha: 0.1);
      statusIcon = Icons.warning_amber;
      statusLabel = 'Dette';
      statusValue = _formatAmount(_client.debtAmount);
    } else if (_client.hasCredit) {
      statusColor = WaveColors.primary;
      bgColor = WaveColors.primary.withValues(alpha: 0.1);
      statusIcon = Icons.account_balance_wallet;
      statusLabel = 'Crédit disponible';
      statusValue = _formatAmount(_client.creditAmount);
    } else {
      statusColor = WaveColors.success;
      bgColor = WaveColors.success.withValues(alpha: 0.1);
      statusIcon = Icons.check_circle;
      statusLabel = 'Statut';
      statusValue = 'À jour';
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Avatar et nom
          Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: bgColor,
                child: Text(
                  _client.name.isNotEmpty ? _client.name[0].toUpperCase() : '?',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: statusColor),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_client.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.phone, size: 16, color: WaveColors.greyDark),
                        const SizedBox(width: 4),
                        Text(_client.phone, style: const TextStyle(fontSize: 14, color: WaveColors.textSecondary)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 16),
          // Solde (dette/crédit/à jour)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(statusIcon, color: statusColor, size: 20),
                  const SizedBox(width: 8),
                  Text(statusLabel, style: const TextStyle(fontSize: 16, color: WaveColors.textSecondary)),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: bgColor, borderRadius: BorderRadius.circular(8)),
                child: Text(
                  statusValue,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: statusColor),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Bouton pour enregistrer un paiement (toujours visible)
  Widget _buildPaymentButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: _togglePaymentForm,
        icon: Icon(_isPaymentFormVisible ? Icons.close : Icons.payment),
        label: Text(_isPaymentFormVisible ? 'Annuler' : 'Enregistrer paiement'),
        style: ElevatedButton.styleFrom(
          backgroundColor: _isPaymentFormVisible ? WaveColors.grey : WaveColors.primary,
          foregroundColor: WaveColors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }

  /// Formulaire de paiement - permet de payer plus que la dette (créer un crédit)
  Widget _buildPaymentForm() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WaveColors.primary.withValues(alpha: 0.3)),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Montant du paiement', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            TextFormField(
              controller: _paymentController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                hintText: 'Entrez le montant',
                suffixText: 'FCFA',
                filled: true,
                fillColor: WaveColors.greyLight,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: WaveColors.grey)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: WaveColors.primary, width: 2)),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) return 'Veuillez entrer un montant';
                final amount = double.tryParse(value);
                if (amount == null || amount <= 0) return 'Montant invalide';
                return null;
              },
            ),
            const SizedBox(height: 8),
            // Info sur le solde actuel
            if (_client.hasDebt)
              Text('Dette actuelle: ${_formatAmount(_client.debtAmount)}', style: const TextStyle(fontSize: 12, color: WaveColors.error))
            else if (_client.hasCredit)
              Text('Crédit actuel: ${_formatAmount(_client.creditAmount)}', style: const TextStyle(fontSize: 12, color: WaveColors.primary))
            else
              const Text('Client à jour', style: TextStyle(fontSize: 12, color: WaveColors.success)),
            const SizedBox(height: 4),
            Text(
              'Astuce: Si le paiement dépasse la dette, le surplus devient un crédit.',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSubmittingPayment ? null : _submitPayment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: WaveColors.success,
                  foregroundColor: WaveColors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  disabledBackgroundColor: WaveColors.success.withValues(alpha: 0.6),
                ),
                child: _isSubmittingPayment
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: WaveColors.white, strokeWidth: 2),
                      )
                    : const Text('Confirmer le paiement', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editOperation(Operation operation) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => EditOperationScreen(operation: operation)),
    );
    if (result == true) _loadClientData();
  }

  Future<void> _deleteOperation(Operation operation) async {
    if (_isDeletingOperation) return; // Éviter les clics multiples
    
    final isPaiement = operation.type.isPaiementClient;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer l\'opération ?'),
        content: Text(
          '${operation.type.label} - ${operation.amount.toStringAsFixed(0)} FCFA'
          '${isPaiement ? '\n\nLe solde du client sera réajusté.' : ''}'
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: WaveColors.error),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isDeletingOperation = true);

    try {
      await DatabaseService.instance.deleteOperation(operation.id);

      // Si c'était un paiement client, réajuster le solde
      if (isPaiement && operation.clientId != null) {
        final newBalance = _client.balance + operation.amount;
        await DatabaseService.instance.updateClientBalance(operation.clientId!, newBalance);
        _client = _client.copyWith(balance: newBalance);
      } else if (!operation.isPaid && operation.clientId != null) {
        // Si c'était une opération non payée, retirer la dette
        final newBalance = _client.balance - operation.amount;
        await DatabaseService.instance.updateClientBalance(operation.clientId!, newBalance);
        _client = _client.copyWith(balance: newBalance);
      }

      _showSuccess('Opération supprimée');
      _loadClientOperations();
    } on DatabaseException catch (e) {
      if (mounted) {
        setState(() => _isDeletingOperation = false);
        _showError(e.userMessage);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isDeletingOperation = false);
        _showError('Erreur lors de la suppression');
      }
    } finally {
      if (mounted) {
        setState(() => _isDeletingOperation = false);
      }
    }
  }

  Widget _buildOperationsHistory() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Historique des opérations', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('${_clientOperations.length} opération(s)', style: const TextStyle(fontSize: 14, color: WaveColors.textSecondary)),
          ],
        ),
        const SizedBox(height: 12),
        if (_clientOperations.isEmpty)
          _buildEmptyOperations()
        else
          ..._clientOperations.map((op) => OperationTile(
            operation: op,
            onEdit: () => _editOperation(op),
            onDelete: () => _deleteOperation(op),
          )),
      ],
    );
  }

  Widget _buildEmptyOperations() {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(color: WaveColors.white, borderRadius: BorderRadius.circular(12)),
      child: const Center(
        child: Column(
          children: [
            Icon(Icons.receipt_long_outlined, size: 48, color: WaveColors.grey),
            SizedBox(height: 12),
            Text('Aucune opération', style: TextStyle(fontSize: 14, color: WaveColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
