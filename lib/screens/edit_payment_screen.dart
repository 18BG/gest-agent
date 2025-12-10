import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/operation.dart';
import '../models/client.dart';
import '../services/database_service.dart';
import '../providers/app_state.dart';
import '../utils/constants.dart';

/// Écran de modification d'un paiement client
/// Séparé de EditOperationScreen pour simplifier la logique
/// 
/// Un paiement client:
/// - Est toujours marqué comme "payé" (isPaid = true)
/// - Augmente les espèces de l'agent
/// - Réduit la dette du client (ou augmente son crédit)
class EditPaymentScreen extends StatefulWidget {
  final Operation payment;

  const EditPaymentScreen({super.key, required this.payment});

  @override
  State<EditPaymentScreen> createState() => _EditPaymentScreenState();
}

class _EditPaymentScreenState extends State<EditPaymentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();

  Client? _selectedClient;
  bool _isLoading = false;
  bool _isLoadingClients = true;
  List<Client> _clients = [];

  @override
  void initState() {
    super.initState();
    _amountController.text = widget.payment.amount.toStringAsFixed(0);
    _loadClients();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _loadClients() async {
    try {
      final clients = await DatabaseService.instance.getClients();
      if (mounted) {
        setState(() {
          _clients = clients;
          _isLoadingClients = false;
          if (widget.payment.clientId != null) {
            _selectedClient = clients
                .where((c) => c.id == widget.payment.clientId)
                .firstOrNull;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingClients = false);
    }
  }


  /// Enregistre les modifications du paiement
  /// Logique:
  /// - Si montant change: ajuster le solde client (différence)
  /// - Si client change: annuler sur ancien, appliquer sur nouveau
  Future<void> _savePayment() async {
    if (!_formKey.currentState!.validate()) return;
    
    if (_selectedClient == null) {
      _showError('Veuillez sélectionner un client');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final newAmount = double.parse(_amountController.text.replaceAll(' ', ''));
      final oldAmount = widget.payment.amount;
      final oldClientId = widget.payment.clientId;
      final newClientId = _selectedClient!.id;

      // Ajuster les soldes clients
      await _adjustClientBalances(
        oldClientId: oldClientId,
        newClientId: newClientId,
        oldAmount: oldAmount,
        newAmount: newAmount,
      );

      // Mettre à jour l'opération
      final updatedPayment = widget.payment.copyWith(
        amount: newAmount,
        clientId: newClientId,
      );

      await DatabaseService.instance.updateOperation(updatedPayment);
      
      // Mettre à jour le provider
      AppState.instance.updateOperation(updatedPayment);

      if (mounted) {
        _showSuccess('Paiement modifié');
        Navigator.pop(context, true);
      }
    } on DatabaseException catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError(e.userMessage);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError('Erreur lors de la modification');
      }
    }
  }

  /// Ajuste les soldes clients lors de la modification d'un paiement
  /// 
  /// Rappel: Un paiement RÉDUIT le solde du client (dette diminue ou crédit augmente)
  /// Donc:
  /// - Annuler ancien paiement = ajouter l'ancien montant au solde
  /// - Appliquer nouveau paiement = soustraire le nouveau montant du solde
  Future<void> _adjustClientBalances({
    required String? oldClientId,
    required String newClientId,
    required double oldAmount,
    required double newAmount,
  }) async {
    // Cas 1: Même client, montant différent
    if (oldClientId == newClientId) {
      if (oldAmount != newAmount) {
        final client = await DatabaseService.instance.getClient(newClientId);
        if (client != null) {
          // Annuler ancien paiement (+oldAmount) puis appliquer nouveau (-newAmount)
          // = client.balance + oldAmount - newAmount
          final newBalance = client.balance + oldAmount - newAmount;
          await DatabaseService.instance.updateClientBalance(newClientId, newBalance);
          AppState.instance.updateClient(client.copyWith(balance: newBalance));
        }
      }
      return;
    }

    // Cas 2: Client change
    // Annuler le paiement sur l'ancien client (ajouter le montant)
    if (oldClientId != null) {
      final oldClient = await DatabaseService.instance.getClient(oldClientId);
      if (oldClient != null) {
        final newBalance = oldClient.balance + oldAmount;
        await DatabaseService.instance.updateClientBalance(oldClientId, newBalance);
        AppState.instance.updateClient(oldClient.copyWith(balance: newBalance));
      }
    }

    // Appliquer le paiement sur le nouveau client (soustraire le montant)
    final newClient = await DatabaseService.instance.getClient(newClientId);
    if (newClient != null) {
      final newBalance = newClient.balance - newAmount;
      await DatabaseService.instance.updateClientBalance(newClientId, newBalance);
      AppState.instance.updateClient(newClient.copyWith(balance: newBalance));
    }
  }

  Future<void> _deletePayment() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ce paiement ?'),
        content: const Text('Le solde du client sera restauré.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: WaveColors.error),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isLoading = true);

    try {
      // Annuler l'effet du paiement sur le client (ajouter le montant au solde)
      if (widget.payment.clientId != null) {
        final client = await DatabaseService.instance.getClient(widget.payment.clientId!);
        if (client != null) {
          final newBalance = client.balance + widget.payment.amount;
          await DatabaseService.instance.updateClientBalance(widget.payment.clientId!, newBalance);
          AppState.instance.updateClient(client.copyWith(balance: newBalance));
        }
      }

      await DatabaseService.instance.deleteOperation(widget.payment.id);
      AppState.instance.removeOperation(widget.payment.id);

      if (mounted) {
        _showSuccess('Paiement supprimé');
        Navigator.pop(context, true);
      }
    } on DatabaseException catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError(e.userMessage);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError('Erreur lors de la suppression');
      }
    }
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: WaveColors.success),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: WaveColors.error),
    );
  }

  String? _validateAmount(String? value) {
    if (value == null || value.isEmpty) return 'Veuillez entrer un montant';
    final amount = double.tryParse(value.replaceAll(' ', ''));
    if (amount == null || amount <= 0) return 'Montant invalide';
    return null;
  }

  String _getClientBalanceText(Client client) {
    if (client.hasDebt) {
      return '${client.name} (Dette: ${client.debtAmount.toStringAsFixed(0)} FCFA)';
    } else if (client.hasCredit) {
      return '${client.name} (Crédit: ${client.creditAmount.toStringAsFixed(0)} FCFA)';
    }
    return '${client.name} (Solde: 0 FCFA)';
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WaveColors.greyLight,
      appBar: AppBar(
        title: const Text('Modifier le paiement'),
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: _isLoading ? null : _deletePayment,
            tooltip: 'Supprimer',
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Info paiement
              _buildPaymentInfo(),
              const SizedBox(height: 20),
              // Montant
              _buildAmountField(),
              const SizedBox(height: 20),
              // Client
              _buildClientDropdown(),
              const SizedBox(height: 32),
              // Bouton enregistrer
              _buildSaveButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentInfo() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WaveColors.success.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WaveColors.success.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.payments, color: WaveColors.success, size: 32),
          const SizedBox(width: 16),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Paiement Client',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                SizedBox(height: 4),
                Text(
                  'Réduit la dette du client',
                  style: TextStyle(fontSize: 12, color: WaveColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAmountField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Montant (FCFA)',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: WaveColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Container(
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
          child: TextFormField(
            controller: _amountController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              hintText: '0',
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              border: InputBorder.none,
              suffixText: 'FCFA',
            ),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            validator: _validateAmount,
          ),
        ),
      ],
    );
  }

  Widget _buildClientDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Client',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: WaveColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Container(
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
          child: _isLoadingClients
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              : DropdownButtonFormField<Client?>(
                  value: _selectedClient,
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: InputBorder.none,
                    hintText: 'Sélectionner un client...',
                  ),
                  items: _clients.map((client) {
                    return DropdownMenuItem(
                      value: client,
                      child: Text(
                        _getClientBalanceText(client),
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (value) => setState(() => _selectedClient = value),
                ),
        ),
      ],
    );
  }

  Widget _buildSaveButton() {
    return SizedBox(
      height: 54,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _savePayment,
        style: ElevatedButton.styleFrom(
          backgroundColor: WaveColors.primary,
          foregroundColor: WaveColors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: _isLoading
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(color: WaveColors.white, strokeWidth: 2),
              )
            : const Text(
                'Enregistrer',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
      ),
    );
  }
}
