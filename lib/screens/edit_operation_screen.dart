import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/operation.dart';
import '../models/client.dart';
import '../providers/providers.dart';
import '../services/local_data_service.dart';
import '../services/auth_service.dart';
import '../utils/constants.dart';
import '../widgets/client_search_field.dart';

/// Écran de modification d'une opération existante
class EditOperationScreen extends ConsumerStatefulWidget {
  final Operation operation;

  const EditOperationScreen({super.key, required this.operation});

  @override
  ConsumerState<EditOperationScreen> createState() => _EditOperationScreenState();
}

class _EditOperationScreenState extends ConsumerState<EditOperationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();

  late OperationType _selectedType;
  Client? _selectedClient;
  late bool _isPaid;
  bool _isLoading = false;
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.operation.type;
    _isPaid = widget.operation.isPaid;
    _amountController.text = widget.operation.amount.toStringAsFixed(0);
    
    // Load clients from local database and find associated client
    Future.microtask(() => _loadClients());
  }

  /// Loads clients from local database
  Future<void> _loadClients() async {
    final userId = AuthService.instance.currentUser?.id;
    final clients = await LocalDataService.instance.getClients(userId: userId);
    ref.read(appStateProvider.notifier).setClients(clients);
    
    // Find the associated client using localId or clientId
    if (mounted && (widget.operation.clientLocalId != null || widget.operation.clientId != null)) {
      final clientId = widget.operation.clientLocalId ?? widget.operation.clientId;
      final client = clients.where((c) => c.localId == clientId || c.id == clientId).firstOrNull;
      if (client != null) {
        setState(() => _selectedClient = client);
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  /// Saves operation using LocalDataService (offline-first)
  /// Requirements: 7.4 - Update operation with balance recalculation
  Future<void> _saveOperation() async {
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final newAmount = double.parse(_amountController.text.replaceAll(' ', ''));

      // Create updated operation with clientLocalId for offline reference
      final updatedOperation = widget.operation.copyWith(
        type: _selectedType,
        amount: newAmount,
        isPaid: _isPaid,
        clientId: _selectedClient?.id,
        clientLocalId: _selectedClient?.localId,
      );

      // Use LocalDataService for offline-first update
      // This handles balance recalculation and sync queue automatically
      final savedOperation = await LocalDataService.instance.updateOperation(updatedOperation);
      ref.read(appStateProvider.notifier).updateOperation(savedOperation);

      // Reload clients to get updated balances
      final userId = AuthService.instance.currentUser?.id;
      final clients = await LocalDataService.instance.getClients(userId: userId);
      ref.read(appStateProvider.notifier).setClients(clients);

      if (mounted) {
        _showSuccess('Opération modifiée');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showError('Erreur lors de la modification');
      }
    }
  }

  /// Deletes operation using LocalDataService (offline-first)
  /// Requirements: 7.5 - Delete operation with balance reversal
  Future<void> _deleteOperation() async {
    if (_isDeleting) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer l\'opération ?'),
        content: const Text('Cette action est irréversible.'),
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

    setState(() => _isDeleting = true);

    try {
      // Use LocalDataService for offline-first deletion
      // This handles balance reversal and sync queue automatically
      await LocalDataService.instance.deleteOperation(widget.operation.localId);
      ref.read(appStateProvider.notifier).removeOperation(widget.operation.localId);

      // Reload clients to get updated balances
      final userId = AuthService.instance.currentUser?.id;
      final clients = await LocalDataService.instance.getClients(userId: userId);
      ref.read(appStateProvider.notifier).setClients(clients);

      if (mounted) {
        _showSuccess('Opération supprimée');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isDeleting = false);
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

  IconData _getTypeIcon(OperationType type) {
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

  @override
  Widget build(BuildContext context) {
    final isProcessing = _isLoading || _isDeleting;
    
    return Scaffold(
      backgroundColor: WaveColors.greyLight,
      appBar: AppBar(
        title: const Text('Modifier l\'opération'),
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        actions: [
          IconButton(
            icon: _isDeleting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: WaveColors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.delete),
            onPressed: isProcessing ? null : _deleteOperation,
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
              _buildTypeSelector(),
              const SizedBox(height: 20),
              _buildAmountField(),
              const SizedBox(height: 20),
              if (!_selectedType.isApprovisionnement) ...[
                _buildClientField(),
                const SizedBox(height: 20),
                _buildPaidCheckbox(),
                const SizedBox(height: 32),
              ] else
                const SizedBox(height: 12),
              _buildSaveButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Type d\'opération',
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
          child: DropdownButtonFormField<OperationType>(
            initialValue: _selectedType,
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              border: InputBorder.none,
            ),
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

  Widget _buildClientField() {
    final appState = ref.watch(appStateProvider);
    return ClientSearchField(
      label: 'Client (optionnel)',
      selectedClient: _selectedClient,
      clients: appState.clients,
      isLoading: appState.isLoadingClients,
      onChanged: (client) => setState(() => _selectedClient = client),
    );
  }

  Widget _buildPaidCheckbox() {
    return Container(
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
      child: CheckboxListTile(
        value: _isPaid,
        onChanged: (value) => setState(() => _isPaid = value ?? true),
        title: const Text('Opération payée'),
        subtitle: Text(
          _isPaid ? 'Le client a payé' : 'Dette',
          style: TextStyle(
            fontSize: 12,
            color: _isPaid ? WaveColors.success : WaveColors.warning,
          ),
        ),
        activeColor: WaveColors.primary,
        controlAffinity: ListTileControlAffinity.leading,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
          disabledBackgroundColor: WaveColors.primary.withValues(alpha: 0.6),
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
