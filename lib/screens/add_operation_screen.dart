import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/operation.dart';
import '../models/client.dart';
import '../services/database_service.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';
import '../utils/constants.dart';

export '../services/database_service.dart' show DatabaseException;

/// Écran d'ajout d'opération
/// Gère la déduction automatique du crédit client si non payé
class AddOperationScreen extends StatefulWidget {
  const AddOperationScreen({super.key});

  @override
  State<AddOperationScreen> createState() => _AddOperationScreenState();
}

class _AddOperationScreenState extends State<AddOperationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();

  OperationType _selectedType = OperationType.depotUv;
  Client? _selectedClient;
  bool _isPaid = true;
  bool _isLoading = false;
  bool _isLoadingClients = true;

  List<Client> _clients = [];

  @override
  void initState() {
    super.initState();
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
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingClients = false);
      }
    }
  }

  /// Enregistre l'opération
  /// Si non payé et client a un crédit → déduit du crédit
  /// Si non payé et pas de crédit → ajoute à la dette
  Future<void> _saveOperation() async {
    if (!_formKey.currentState!.validate()) return;
    final isAppro = _selectedType.isApprovisionnement;
    if (!isAppro && _selectedClient == null && !_isPaid) {
      _showError('Client obligatoire pour une opération non payer');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final amount = double.parse(_amountController.text.replaceAll(' ', ''));
      final userId = AuthService.instance.currentUser?.id ?? '';

      
      
      final operation = Operation(
        id: '',
        clientId: isAppro ? null : _selectedClient?.id,
        type: _selectedType,
        amount: amount,
        isPaid: isAppro ? true : _isPaid,
        userId: userId,
        createdAt: DateTime.now(),
      );

      await DatabaseService.instance.createOperation(operation);

      // Gestion du solde client si opération non payée
      if (!isAppro && !_isPaid && _selectedClient != null) {
        // Nouveau solde = ancien solde + montant de l'opération
        // Si client avait -1000 (crédit) et opération 500 → nouveau solde = -500 (encore du crédit)
        // Si client avait -500 (crédit) et opération 1000 → nouveau solde = +500 (dette)
        // Si client avait +500 (dette) et opération 1000 → nouveau solde = +1500 (plus de dette)
        final newBalance = _selectedClient!.balance + amount;
        await DatabaseService.instance.updateClientBalance(_selectedClient!.id, newBalance);

        // Vérifier le seuil de dette et notifier si nécessaire
        if (newBalance > 0) {
          final updatedClient = _selectedClient!.copyWith(balance: newBalance);
          await NotificationService.instance.checkDebtThreshold(updatedClient);
        }
      }

      await NotificationService.instance.showOperationConfirmation(
        operationType: _selectedType.label,
        amount: amount,
        clientName: isAppro ? null : _selectedClient?.name,
      );

      if (mounted) {
        _showSuccess('Opération enregistrée avec succès');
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
        _showError('Erreur lors de l\'enregistrement');
      }
    }
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: WaveColors.success, behavior: SnackBarBehavior.floating),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: WaveColors.error, behavior: SnackBarBehavior.floating),
    );
  }

  String? _validateAmount(String? value) {
    if (value == null || value.isEmpty) return 'Veuillez entrer un montant';
    final cleanValue = value.replaceAll(' ', '');
    final amount = double.tryParse(cleanValue);
    if (amount == null) return 'Montant invalide';
    if (amount <= 0) return 'Le montant doit être supérieur à 0';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WaveColors.greyLight,
      appBar: AppBar(
        title: const Text('Nouvelle opération'),
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTypeDropdown(),
              const SizedBox(height: 20),
              _buildAmountField(),
              const SizedBox(height: 20),
              if (!_selectedType.isApprovisionnement) ...[
                _buildClientDropdown(),
                const SizedBox(height: 20),
                _buildPaidCheckbox(),
                // Info crédit si client sélectionné avec crédit
                if (_selectedClient != null && _selectedClient!.hasCredit && !_isPaid) ...[
                  const SizedBox(height: 12),
                  _buildCreditInfo(),
                ],
                const SizedBox(height: 32),
              ] else ...[
                _buildApprovisionnementInfo(),
                const SizedBox(height: 32),
              ],
              _buildSaveButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Type d\'opération', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: WaveColors.textSecondary)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: WaveColors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 2))],
          ),
          child: DropdownButtonFormField<OperationType>(
            value: _selectedType,
            decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12), border: InputBorder.none),
            items: OperationType.values.map((type) {
              return DropdownMenuItem(
                value: type,
                child: Row(
                  children: [
                    Icon(_getTypeIcon(type), color: WaveColors.primary, size: 20),
                    const SizedBox(width: 12),
                    Text(type.label),
                  ],
                ),
              );
            }).toList(),
            onChanged: (value) {
              if (value != null) setState(() => _selectedType = value);
            },
          ),
        ),
      ],
    );
  }

  IconData _getTypeIcon(OperationType type) {
    switch (type) {
      case OperationType.depotUv: return Icons.arrow_downward;
      case OperationType.retraitUv: return Icons.arrow_upward;
      case OperationType.transfert: return Icons.swap_horiz;
      case OperationType.venteCredit: return Icons.phone_android;
      case OperationType.approvisionnementUv: return Icons.add_card;
      case OperationType.approvisionnementEspece: return Icons.account_balance_wallet;
      case OperationType.paiementClient: return Icons.payments;
    }
  }

  Widget _buildAmountField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Montant (FCFA)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: WaveColors.textSecondary)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: WaveColors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 2))],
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

  /// Affiche le solde du client (dette ou crédit)
  String _getClientBalanceText(Client client) {
    if (client.hasDebt) {
      return '${client.name} (Dette: ${client.debtAmount.toStringAsFixed(0)} FCFA)';
    } else if (client.hasCredit) {
      return '${client.name} (Crédit: ${client.creditAmount.toStringAsFixed(0)} FCFA)';
    }
    return client.name;
  }

  Widget _buildClientDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Client (optionnel)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: WaveColors.textSecondary)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: WaveColors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 2))],
          ),
          child: _isLoadingClients
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                )
              : DropdownButtonFormField<Client?>(
                  value: _selectedClient,
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: InputBorder.none,
                    hintText: 'Sélectionner un client...',
                  ),
                  items: [
                    const DropdownMenuItem<Client?>(value: null, child: Text('Aucun client')),
                    ..._clients.map((client) {
                      return DropdownMenuItem(
                        value: client,
                        child: Text(_getClientBalanceText(client), overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (value) => setState(() => _selectedClient = value),
                ),
        ),
      ],
    );
  }

  Widget _buildPaidCheckbox() {
    // Message adapté selon le solde du client
    String subtitle;
    Color subtitleColor;
    
    if (_isPaid) {
      subtitle = 'Le client a payé immédiatement';
      subtitleColor = WaveColors.success;
    } else if (_selectedClient != null && _selectedClient!.hasCredit) {
      subtitle = 'Sera déduit du crédit du client';
      subtitleColor = WaveColors.primary;
    } else {
      subtitle = 'Cette opération sera ajoutée comme dette';
      subtitleColor = WaveColors.warning;
    }

    return Container(
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 2))],
      ),
      child: CheckboxListTile(
        value: _isPaid,
        onChanged: (value) => setState(() => _isPaid = value ?? true),
        title: const Text('Opération payée'),
        subtitle: Text(subtitle, style: TextStyle(fontSize: 12, color: subtitleColor)),
        activeColor: WaveColors.primary,
        controlAffinity: ListTileControlAffinity.leading,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  /// Info quand le client a un crédit et l'opération n'est pas payée
  Widget _buildCreditInfo() {
    final credit = _selectedClient!.creditAmount;
    final amountText = _amountController.text.replaceAll(' ', '');
    final amount = double.tryParse(amountText) ?? 0;
    
    String message;
    if (amount <= credit) {
      message = 'Ce montant sera entièrement déduit du crédit de ${credit.toStringAsFixed(0)} FCFA';
    } else {
      final remaining = amount - credit;
      message = '${credit.toStringAsFixed(0)} FCFA seront déduits du crédit, ${remaining.toStringAsFixed(0)} FCFA en dette';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WaveColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: WaveColors.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: WaveColors.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: const TextStyle(fontSize: 12, color: WaveColors.primary))),
        ],
      ),
    );
  }

  Widget _buildApprovisionnementInfo() {
    final isUv = _selectedType == OperationType.approvisionnementUv;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WaveColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WaveColors.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(isUv ? Icons.add_card : Icons.account_balance_wallet, color: WaveColors.primary, size: 32),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isUv ? 'Approvisionnement UV' : 'Approvisionnement Espèces', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 4),
                Text(
                  isUv ? 'Augmente votre solde UV disponible' : 'Augmente votre solde espèces disponible',
                  style: const TextStyle(fontSize: 12, color: WaveColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveButton() {
    return SizedBox(
      height: 54,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _saveOperation,
        style: ElevatedButton.styleFrom(
          backgroundColor: WaveColors.primary,
          foregroundColor: WaveColors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          elevation: 0,
        ),
        child: _isLoading
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: WaveColors.white, strokeWidth: 2))
            : const Text('Enregistrer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
