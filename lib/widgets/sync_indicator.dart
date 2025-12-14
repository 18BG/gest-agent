import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/sync_status.dart';
import '../providers/sync_status_provider.dart';
import '../utils/constants.dart';

/// Widget indicateur de synchronisation pour l'AppBar
/// Affiche l'état de synchronisation selon les Requirements 11.3, 11.4, 11.5:
/// - Vert cloud: tout est synchronisé
/// - Orange badge avec compteur: éléments en attente
/// - Spinner: synchronisation en cours
/// - Rouge: erreur de synchronisation
class SyncIndicator extends ConsumerWidget {
  const SyncIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncStatusAsync = ref.watch(syncStatusProvider);

    return syncStatusAsync.when(
      data: (status) => _buildIndicator(context, status, ref),
      loading: () => _buildLoadingIndicator(),
      error: (_, __) => _buildErrorIndicator(context, ref),
    );
  }

  Widget _buildIndicator(BuildContext context, SyncStatus status, WidgetRef ref) {
    // Erreur ou arrêté avec token invalide
    if (status.hasError || (status.isStopped && !status.tokenValid)) {
      return _buildErrorIndicator(context, ref, status: status);
    }

    // Synchronisation en cours
    if (status.isSyncing) {
      return _buildSyncingIndicator(status);
    }

    // Éléments en attente
    if (status.pendingCount > 0) {
      return _buildPendingIndicator(status.pendingCount);
    }

    // Tout est synchronisé
    return _buildSyncedIndicator();
  }

  /// Indicateur vert: tout est synchronisé
  Widget _buildSyncedIndicator() {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 8),
      child: Icon(
        Icons.cloud_done,
        color: WaveColors.success,
        size: 24,
      ),
    );
  }


  /// Indicateur orange avec badge: éléments en attente
  Widget _buildPendingIndicator(int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Badge(
        label: Text(
          count > 99 ? '99+' : count.toString(),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: WaveColors.warning,
        child: const Icon(
          Icons.cloud_upload,
          color: WaveColors.warning,
          size: 24,
        ),
      ),
    );
  }

  /// Indicateur spinner: synchronisation en cours
  Widget _buildSyncingIndicator(SyncStatus status) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(WaveColors.primary),
            ),
          ),
          if (status.totalItems > 0) ...[
            const SizedBox(width: 6),
            Text(
              '${status.currentItem}/${status.totalItems}',
              style: const TextStyle(
                fontSize: 12,
                color: WaveColors.greyDark,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Indicateur rouge: erreur
  Widget _buildErrorIndicator(BuildContext context, WidgetRef ref, {SyncStatus? status}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: GestureDetector(
        onTap: () => _showErrorDialog(context, ref, status),
        child: const Icon(
          Icons.cloud_off,
          color: WaveColors.error,
          size: 24,
        ),
      ),
    );
  }

  /// Indicateur de chargement initial
  Widget _buildLoadingIndicator() {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation<Color>(WaveColors.grey),
        ),
      ),
    );
  }

  /// Affiche un dialogue d'erreur avec option de réessayer
  void _showErrorDialog(BuildContext context, WidgetRef ref, SyncStatus? status) {
    final errorMessage = status?.lastError ?? 'Erreur de synchronisation';
    final needsRelogin = status?.needsRelogin ?? false;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.error_outline, color: WaveColors.error),
            const SizedBox(width: 8),
            Text(needsRelogin ? 'Session expirée' : 'Erreur de sync'),
          ],
        ),
        content: Text(
          needsRelogin
              ? 'Votre session a expiré. Veuillez vous reconnecter pour synchroniser vos données.'
              : errorMessage,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Fermer'),
          ),
          if (!needsRelogin)
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(syncStatusProvider.notifier).refresh();
              },
              child: const Text('Réessayer'),
            ),
        ],
      ),
    );
  }
}
