// ============================================
// SYNC STATUS PROVIDER
// ============================================
//
// Ce provider expose le statut de synchronisation à l'UI.
// Il poll la table sync_status toutes les 2 secondes pour
// permettre la communication entre le SyncEngine isolé et l'UI.
//
// Requirements: 5.2

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/sync_status.dart';
import '../services/local_database.dart';

/// Notifier qui gère le polling du statut de synchronisation
class SyncStatusNotifier extends AsyncNotifier<SyncStatus> {
  Timer? _pollingTimer;
  static const Duration _pollingInterval = Duration(seconds: 2);

  @override
  Future<SyncStatus> build() async {
    // Start polling when the provider is first accessed
    _startPolling();
    
    // Clean up timer when provider is disposed
    ref.onDispose(() {
      _stopPolling();
    });
    
    // Return initial status
    return await _fetchSyncStatus();
  }

  /// Démarre le polling de la table sync_status
  void _startPolling() {
    _stopPolling(); // Ensure no duplicate timers
    
    _pollingTimer = Timer.periodic(_pollingInterval, (_) async {
      try {
        final status = await _fetchSyncStatus();
        state = AsyncData(status);
      } catch (e) {
        // Keep the last known state on error, don't update to error state
        // This prevents UI flickering on temporary DB access issues
      }
    });
  }

  /// Arrête le polling
  void _stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  /// Récupère le statut de synchronisation depuis la base locale
  Future<SyncStatus> _fetchSyncStatus() async {
    try {
      final db = await LocalDatabase.instance.database;
      final results = await db.query('sync_status', where: 'id = 1');
      
      if (results.isEmpty) {
        return SyncStatus.initial();
      }
      
      return SyncStatus.fromSQLite(results.first);
    } catch (e) {
      // Return initial status if database is not ready
      return SyncStatus.initial();
    }
  }

  /// Force une mise à jour immédiate du statut
  Future<void> refresh() async {
    state = const AsyncLoading();
    state = AsyncData(await _fetchSyncStatus());
  }
}

/// Provider principal pour le statut de synchronisation
/// Usage: 
///   - ref.watch(syncStatusProvider) pour écouter les changements
///   - ref.read(syncStatusProvider.notifier).refresh() pour forcer une mise à jour
final syncStatusProvider = AsyncNotifierProvider<SyncStatusNotifier, SyncStatus>(
  SyncStatusNotifier.new,
);

// ============================================
// PROVIDERS DÉRIVÉS (calculés automatiquement)
// ============================================

/// Provider pour savoir si des éléments sont en attente de sync
final hasPendingSyncProvider = Provider<bool>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.pendingCount > 0,
  ) ?? false;
});

/// Provider pour le nombre d'éléments en attente
final pendingSyncCountProvider = Provider<int>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.pendingCount,
  ) ?? 0;
});

/// Provider pour savoir si la synchronisation est en cours
final isSyncingProvider = Provider<bool>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.isSyncing,
  ) ?? false;
});

/// Provider pour savoir si le moteur est en erreur
final hasSyncErrorProvider = Provider<bool>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.hasError,
  ) ?? false;
});

/// Provider pour savoir si une reconnexion est nécessaire
final needsReloginProvider = Provider<bool>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.needsRelogin,
  ) ?? false;
});

/// Provider pour savoir si tout est synchronisé
final isFullySyncedProvider = Provider<bool>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.isFullySynced,
  ) ?? true;
});

/// Provider pour la progression de synchronisation (0.0 à 1.0)
final syncProgressProvider = Provider<double>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.progress,
  ) ?? 0.0;
});

/// Provider pour l'état du moteur de synchronisation
final engineStateProvider = Provider<EngineState>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.engineState,
  ) ?? EngineState.idle;
});

/// Provider pour savoir si l'appareil est en ligne
final isOnlineProvider = Provider<bool>((ref) {
  final syncStatus = ref.watch(syncStatusProvider);
  return syncStatus.whenOrNull(
    data: (status) => status.isOnline,
  ) ?? false;
});
