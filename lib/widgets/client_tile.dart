import 'package:flutter/material.dart';
import '../models/client.dart';
import '../utils/constants.dart';
import 'sync_status_badge.dart';

/// Widget réutilisable pour afficher une ligne de client dans une liste
/// Affiche dette (rouge), crédit (bleu) ou à jour (vert)
/// Requirements: 6.5 - Shows sync status badge for pending items
class ClientTile extends StatelessWidget {
  final Client client;
  final VoidCallback? onTap;
  /// Whether to show the sync status badge (default: true)
  final bool showSyncBadge;

  const ClientTile({
    super.key,
    required this.client,
    this.onTap,
    this.showSyncBadge = true,
  });

  /// Formate un montant en FCFA
  String _formatAmount(double amount) {
    final formatted = amount.abs().toStringAsFixed(0).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]} ',
        );
    return '$formatted FCFA';
  }

  @override
  Widget build(BuildContext context) {
    // Déterminer le statut et les couleurs
    final Color statusColor;
    final Color bgColor;
    final String statusText;

    if (client.hasDebt) {
      // Client doit de l'argent
      statusColor = WaveColors.error;
      bgColor = Colors.red.shade100;
      statusText = 'Dette: ${_formatAmount(client.debtAmount)}';
    } else if (client.hasCredit) {
      // Client a un crédit (argent chez l'agent)
      statusColor = WaveColors.primary;
      bgColor = Colors.blue.shade100;
      statusText = 'Crédit: ${_formatAmount(client.creditAmount)}';
    } else {
      // Client à jour
      statusColor = WaveColors.success;
      bgColor = Colors.green.shade100;
      statusText = 'À jour';
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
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
            // Avatar avec initiale
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Center(
                child: Text(
                  client.name.isNotEmpty
                      ? client.name[0].toUpperCase()
                      : '?',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: statusColor,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Infos client
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    client.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    client.phone,
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            // Statut (dette/crédit/à jour)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Sync status badge (Requirements 6.5, 11.1)
                    if (showSyncBadge && client.syncStatus != 'synced') ...[
                      SyncStatusBadge(syncStatus: client.syncStatus),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      statusText,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(width: 8),
            // Flèche
            Icon(
              Icons.chevron_right,
              color: Colors.grey.shade400,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
