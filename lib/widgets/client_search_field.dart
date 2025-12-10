import 'package:flutter/material.dart';
import '../models/client.dart';
import '../utils/constants.dart';

/// Champ de sélection de client avec recherche
/// Affiche un bottom sheet avec liste filtrable
class ClientSearchField extends StatelessWidget {
  final Client? selectedClient;
  final List<Client> clients;
  final bool isLoading;
  final ValueChanged<Client?> onChanged;
  final bool allowNull;
  final String? label;

  const ClientSearchField({
    super.key,
    required this.selectedClient,
    required this.clients,
    required this.onChanged,
    this.isLoading = false,
    this.allowNull = true,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(
            label!,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: WaveColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
        ],
        InkWell(
          onTap: isLoading ? null : () => _showClientPicker(context),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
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
            child: Row(
              children: [
                Expanded(
                  child: isLoading
                      ? const Row(
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 12),
                            Text('Chargement...'),
                          ],
                        )
                      : Text(
                          selectedClient != null
                              ? _getClientDisplayText(selectedClient!)
                              : 'Sélectionner un client...',
                          style: TextStyle(
                            color: selectedClient != null
                                ? WaveColors.textPrimary
                                : WaveColors.textSecondary,
                          ),
                        ),
                ),
                const Icon(Icons.arrow_drop_down, color: WaveColors.greyDark),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _getClientDisplayText(Client client) {
    if (client.hasDebt) {
      return '${client.name} (Dette: ${client.debtAmount.toStringAsFixed(0)} F)';
    } else if (client.hasCredit) {
      return '${client.name} (Crédit: ${client.creditAmount.toStringAsFixed(0)} F)';
    }
    return client.name;
  }

  void _showClientPicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ClientPickerSheet(
        clients: clients,
        selectedClient: selectedClient,
        onSelected: (client) {
          onChanged(client);
          Navigator.pop(ctx);
        },
        allowNull: allowNull,
      ),
    );
  }
}

class _ClientPickerSheet extends StatefulWidget {
  final List<Client> clients;
  final Client? selectedClient;
  final ValueChanged<Client?> onSelected;
  final bool allowNull;

  const _ClientPickerSheet({
    required this.clients,
    required this.selectedClient,
    required this.onSelected,
    required this.allowNull,
  });

  @override
  State<_ClientPickerSheet> createState() => _ClientPickerSheetState();
}

class _ClientPickerSheetState extends State<_ClientPickerSheet> {
  final _searchController = TextEditingController();
  List<Client> _filteredClients = [];

  @override
  void initState() {
    super.initState();
    _filteredClients = widget.clients;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _filterClients(String query) {
    if (query.isEmpty) {
      setState(() => _filteredClients = widget.clients);
      return;
    }
    final lower = query.toLowerCase();
    setState(() {
      _filteredClients = widget.clients.where((c) {
        return c.name.toLowerCase().contains(lower) ||
            c.phone.contains(query);
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).viewInsets.bottom;
    
    return Container(
      height: MediaQuery.of(context).size.height * 0.7,
      padding: EdgeInsets.only(bottom: bottomPadding),
      decoration: const BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: WaveColors.grey,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // Titre
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Sélectionner un client',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          // Recherche
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchController,
              onChanged: _filterClients,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Rechercher par nom ou téléphone...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _filterClients('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: WaveColors.greyLight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Liste
          Expanded(
            child: ListView(
              children: [
                // Option "Aucun client"
                if (widget.allowNull)
                  ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: WaveColors.greyLight,
                      child: Icon(Icons.person_off, color: WaveColors.greyDark),
                    ),
                    title: const Text('Aucun client'),
                    selected: widget.selectedClient == null,
                    onTap: () => widget.onSelected(null),
                  ),
                // Clients filtrés
                ..._filteredClients.map((client) => ListTile(
                      leading: CircleAvatar(
                        backgroundColor: client.hasDebt
                            ? WaveColors.warning.withValues(alpha: 0.2)
                            : client.hasCredit
                                ? WaveColors.primary.withValues(alpha: 0.2)
                                : WaveColors.greyLight,
                        child: Text(
                          client.name.isNotEmpty
                              ? client.name[0].toUpperCase()
                              : '?',
                          style: TextStyle(
                            color: client.hasDebt
                                ? WaveColors.warning
                                : client.hasCredit
                                    ? WaveColors.primary
                                    : WaveColors.greyDark,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      title: Text(client.name),
                      subtitle: Text(client.phone),
                      trailing: client.balance != 0
                          ? Text(
                              client.hasDebt
                                  ? '-${client.debtAmount.toStringAsFixed(0)} F'
                                  : '+${client.creditAmount.toStringAsFixed(0)} F',
                              style: TextStyle(
                                color: client.hasDebt
                                    ? WaveColors.error
                                    : WaveColors.success,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : null,
                      selected: widget.selectedClient?.id == client.id,
                      onTap: () => widget.onSelected(client),
                    )),
                // Message si vide
                if (_filteredClients.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        'Aucun client trouvé',
                        style: TextStyle(color: WaveColors.textSecondary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
