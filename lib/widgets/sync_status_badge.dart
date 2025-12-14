import 'package:flutter/material.dart';
import '../utils/constants.dart';

/// Badge de statut de synchronisation pour les éléments individuels
/// Affiche un point orange pour les éléments en attente de synchronisation
/// Requirements: 11.1, 11.2
class SyncStatusBadge extends StatelessWidget {
  /// Statut de synchronisation: 'synced', 'pending', 'failed'
  final String syncStatus;
  
  /// Taille du badge (par défaut 8)
  final double size;

  const SyncStatusBadge({
    super.key,
    required this.syncStatus,
    this.size = 8,
  });

  @override
  Widget build(BuildContext context) {
    // Ne rien afficher si synchronisé
    if (syncStatus == 'synced') {
      return const SizedBox.shrink();
    }

    // Point orange pour pending, rouge pour failed
    final color = syncStatus == 'failed' ? WaveColors.error : WaveColors.warning;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
    );
  }
}

/// Widget wrapper qui ajoute un badge de sync à n'importe quel widget enfant
/// Positionne le badge en haut à droite
class SyncStatusBadgeWrapper extends StatelessWidget {
  final Widget child;
  final String syncStatus;
  final double badgeSize;

  const SyncStatusBadgeWrapper({
    super.key,
    required this.child,
    required this.syncStatus,
    this.badgeSize = 8,
  });

  @override
  Widget build(BuildContext context) {
    // Ne pas wrapper si synchronisé
    if (syncStatus == 'synced') {
      return child;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: -2,
          right: -2,
          child: SyncStatusBadge(
            syncStatus: syncStatus,
            size: badgeSize,
          ),
        ),
      ],
    );
  }
}
