import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/providers.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../utils/constants.dart';
import 'login_screen.dart';

/// Écran des paramètres
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _isResetting = false;
  bool _isLoggingOut = false;

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final capitalState = ref.watch(capitalStateProvider);
    final appState = ref.watch(appStateProvider);

    return Scaffold(
      backgroundColor: WaveColors.greyLight,
      appBar: AppBar(
        title: const Text('Paramètres'),
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildUserCard(user?.name ?? 'Agent', user?.email ?? ''),
          const SizedBox(height: 24),
          _buildSectionTitle('Mon Capital'),
          _buildCapitalCard(capitalState, appState),
          const SizedBox(height: 24),
          _buildSectionTitle('Compte'),
          _buildMenuItem(
            icon: Icons.logout,
            title: 'Déconnexion',
            isLoading: _isLoggingOut,
            onTap: _isLoggingOut ? null : _logout,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('Données'),
          _buildMenuItem(
            icon: Icons.delete_sweep,
            title: 'Réinitialiser les données',
            subtitle: 'Supprimer toutes les opérations et clients',
            color: WaveColors.warning,
            isLoading: _isResetting,
            onTap: _isResetting ? null : _resetData,
          ),
          _buildMenuItem(
            icon: Icons.delete_forever,
            title: 'Supprimer mon compte',
            subtitle: 'Action irréversible',
            color: WaveColors.error,
            onTap: _deleteAccount,
          ),
          const SizedBox(height: 24),
          _buildSectionTitle('À propos'),
          _buildMenuItem(
            icon: Icons.info_outline,
            title: 'Version',
            subtitle: '1.0.0',
            onTap: null,
          ),
          _buildMenuItem(
            icon: Icons.date_range,
            title: 'Derniere mise a jour',
            subtitle: '12/12/2025',
            onTap: null,
          ),
        ],
      ),
    );
  }

  Widget _buildUserCard(String name, String email) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: WaveColors.primary.withValues(alpha: 0.1),
            child: Text(
              name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: WaveColors.primary,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  email,
                  style: const TextStyle(fontSize: 14, color: WaveColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCapitalCard(CapitalStateData capitalState, AppStateData appState) {
    final hasMismatch = ref.watch(hasCapitalMismatchProvider);
    final capitalDiff = ref.watch(capitalDifferenceProvider);
    final needsSetup = capitalState.needsCapitalSetup;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
        border: hasMismatch
            ? Border.all(color: WaveColors.error.withValues(alpha: 0.5), width: 1)
            : needsSetup
                ? Border.all(color: WaveColors.warning.withValues(alpha: 0.5), width: 1)
                : null,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                needsSetup
                    ? Icons.warning_amber
                    : hasMismatch
                        ? Icons.error_outline
                        : Icons.check_circle,
                color: needsSetup
                    ? WaveColors.warning
                    : hasMismatch
                        ? WaveColors.error
                        : WaveColors.success,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                needsSetup
                    ? 'Capital non défini'
                    : hasMismatch
                        ? 'Écart détecté'
                        : 'Capital synchronisé',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: needsSetup
                      ? WaveColors.warning
                      : hasMismatch
                          ? WaveColors.error
                          : WaveColors.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (!needsSetup) ...[
            _buildCapitalRow('Capital déclaré', capitalState.declaredCapital!),
            const SizedBox(height: 8),
            _buildCapitalRow('Capital calculé', appState.totalCapital),
            if (hasMismatch) ...[
              const SizedBox(height: 8),
              _buildCapitalRow(
                'Écart',
                capitalDiff,
                isHighlighted: true,
                color: WaveColors.error,
              ),
            ],
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _showSetCapitalDialog,
                  icon: const Icon(Icons.edit, size: 18),
                  label: Text(needsSetup ? 'Définir' : 'Modifier'),
                  style: OutlinedButton.styleFrom(foregroundColor: WaveColors.primary),
                ),
              ),
              if (!needsSetup) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _recalibrateCapital,
                    icon: const Icon(Icons.sync, size: 18),
                    label: const Text('Recalibrer'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: WaveColors.primary,
                      foregroundColor: WaveColors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (!needsSetup) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: _syncCapitalToCloud,
                icon: const Icon(Icons.cloud_upload, size: 16),
                label: const Text('Sauvegarder sur le cloud', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(foregroundColor: WaveColors.textSecondary),
              ),
            ),
          ],
          if (capitalState.lastCalibrationDate != null) ...[
            const SizedBox(height: 4),
            Text(
              'Dernière mise à jour: ${_formatDate(capitalState.lastCalibrationDate!)}',
              style: const TextStyle(fontSize: 11, color: WaveColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _syncCapitalToCloud() async {
    final success = await ref.read(capitalStateProvider.notifier).syncToPocketBase();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Capital synchronisé sur le cloud' : 'Erreur de synchronisation'),
          backgroundColor: success ? WaveColors.success : WaveColors.error,
        ),
      );
    }
  }

  Widget _buildCapitalRow(String label, double amount, {bool isHighlighted = false, Color? color}) {
    final formatted = _formatAmount(amount);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: WaveColors.textSecondary)),
        Text(
          formatted,
          style: TextStyle(
            fontWeight: isHighlighted ? FontWeight.bold : FontWeight.w600,
            color: color ?? WaveColors.textPrimary,
          ),
        ),
      ],
    );
  }

  String _formatAmount(double amount) {
    final sign = amount < 0 ? '-' : '';
    final formatted = amount.abs().toStringAsFixed(0).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]} ',
        );
    return '$sign$formatted FCFA';
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} à ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }

  void _showSetCapitalDialog() {
    final capitalState = ref.read(capitalStateProvider);
    final controller = TextEditingController(
      text: capitalState.declaredCapital?.toStringAsFixed(0) ?? '',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Définir mon capital'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Entrez le montant total que vous avez réellement (UV + Espèces - Dettes)',
              style: TextStyle(fontSize: 13, color: WaveColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Capital (FCFA)',
                border: OutlineInputBorder(),
                suffixText: 'FCFA',
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(controller.text);
              if (value != null) {
                ref.read(capitalStateProvider.notifier).setDeclaredCapital(value);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Capital enregistré'),
                    backgroundColor: WaveColors.success,
                  ),
                );
              }
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
  }

  Future<void> _recalibrateCapital() async {
    final appState = ref.read(appStateProvider);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Recalibrer le capital ?'),
        content: Text(
          'Votre capital déclaré sera mis à ${_formatAmount(appState.totalCapital)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Recalibrer'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ref.read(capitalStateProvider.notifier).recalibrate();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Capital recalibré'),
            backgroundColor: WaveColors.success,
          ),
        );
      }
    }
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: WaveColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildMenuItem({
    required IconData icon,
    required String title,
    String? subtitle,
    Color? color,
    bool isLoading = false,
    VoidCallback? onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: WaveColors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        leading: isLoading
            ? SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: color ?? WaveColors.primary,
                ),
              )
            : Icon(icon, color: color ?? WaveColors.textPrimary),
        title: Text(
          title,
          style: TextStyle(
            color: isLoading
                ? WaveColors.textSecondary
                : (color ?? WaveColors.textPrimary),
          ),
        ),
        subtitle: subtitle != null
            ? Text(subtitle, style: const TextStyle(fontSize: 12))
            : null,
        trailing: onTap != null && !isLoading
            ? const Icon(Icons.chevron_right, color: WaveColors.grey)
            : null,
        onTap: isLoading ? null : onTap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Déconnexion'),
        content: const Text('Voulez-vous vraiment vous déconnecter ?\n\nVos données locales seront supprimées.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Déconnexion'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      setState(() => _isLoggingOut = true);
      
      // Logout from auth service (handles SyncEngine.stop() and LocalDatabase.clearAll())
      // Requirements: 1.4, 1.5, 4.1
      await AuthService.instance.logout();
      
      // Clear app state
      ref.read(appStateProvider.notifier).clear();
      ref.read(capitalStateProvider.notifier).clear();
      
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    }
  }

  Future<void> _resetData() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Réinitialiser les données ?'),
        content: const Text(
          'Toutes vos opérations et clients seront supprimés.\n\nCette action est irréversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: WaveColors.error),
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      setState(() => _isResetting = true);

      try {
        final operations = await DatabaseService.instance.getOperations(limit: 1000);
        for (final op in operations) {
          await DatabaseService.instance.deleteOperation(op.id);
        }

        final clients = await DatabaseService.instance.getClients();
        for (final client in clients) {
          await DatabaseService.instance.deleteClient(client.id);
        }

        ref.read(appStateProvider.notifier).clear();
        ref.read(capitalStateProvider.notifier).clear();
        await ref.read(appStateProvider.notifier).loadBalances(force: true);

        if (mounted) {
          setState(() => _isResetting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Données réinitialisées'),
              backgroundColor: WaveColors.success,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          setState(() => _isResetting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Erreur lors de la réinitialisation'),
              backgroundColor: WaveColors.error,
            ),
          );
        }
      }
    }
  }

  Future<void> _deleteAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer le compte ?'),
        content: const Text(
          'Votre compte et toutes vos données seront définitivement supprimés.\n\nCette action est IRRÉVERSIBLE.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: WaveColors.error),
            child: const Text('Supprimer définitivement'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Contactez l\'administrateur pour supprimer votre compte'),
          backgroundColor: WaveColors.warning,
        ),
      );
    }
  }
}
