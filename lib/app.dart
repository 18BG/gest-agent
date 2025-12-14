import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/providers.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'services/sync_engine.dart';
import 'utils/constants.dart';

/// Main application widget
/// ConsumerStatefulWidget = StatefulWidget qui peut accéder aux providers Riverpod
class AgentApp extends ConsumerStatefulWidget {
  const AgentApp({super.key});

  @override
  ConsumerState<AgentApp> createState() => _AgentAppState();
}

class _AgentAppState extends ConsumerState<AgentApp> {
  bool _isInitialized = false;
  SessionStatus _sessionStatus = SessionStatus.noSession;

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    // Initialiser PocketBase
    await DatabaseService.instance.init(AppConstants.pocketbaseUrl);

    // Vérifier la session
    final sessionStatus = await AuthService.instance.checkSession();

    // Charger le capital et démarrer SyncEngine si connecté
    if (sessionStatus == SessionStatus.valid || sessionStatus == SessionStatus.validOffline) {
      // ref.read() pour les actions (pas de rebuild)
      await ref.read(capitalStateProvider.notifier).load();
      
      // Start SyncEngine for existing valid sessions
      // Requirements: 4.1 - SyncEngine starts automatically when app starts with valid session
      SyncEngine.instance.start();
    }

    setState(() {
      _isInitialized = true;
      _sessionStatus = sessionStatus;
    });
  }

  Future<void> _retryConnection() async {
    setState(() => _isInitialized = false);
    
    final success = await AuthService.instance.refreshSession();
    
    setState(() {
      _isInitialized = true;
      if (success) {
        _sessionStatus = SessionStatus.valid;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gest\'Agent',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      home: _buildHome(),
    );
  }

  ThemeData _buildTheme() {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.light(
        primary: WaveColors.primary,
        onPrimary: WaveColors.white,
        secondary: WaveColors.primaryDark,
        onSecondary: WaveColors.white,
        surface: WaveColors.white,
        onSurface: WaveColors.textPrimary,
        error: WaveColors.error,
        onError: WaveColors.white,
      ),
      scaffoldBackgroundColor: WaveColors.white,
      appBarTheme: const AppBarTheme(
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        elevation: 0,
        centerTitle: true,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: WaveColors.primary,
          foregroundColor: WaveColors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: WaveColors.primary),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
      ),
      cardTheme: CardThemeData(
        color: WaveColors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: WaveColors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: WaveColors.grey),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: WaveColors.grey),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: WaveColors.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: WaveColors.error),
        ),
        labelStyle: const TextStyle(color: WaveColors.textSecondary),
      ),
      dividerTheme: const DividerThemeData(color: WaveColors.greyLight, thickness: 1),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: WaveColors.white,
        selectedItemColor: WaveColors.primary,
        unselectedItemColor: WaveColors.greyDark,
        elevation: 8,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: WaveColors.textPrimary,
        contentTextStyle: const TextStyle(color: WaveColors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        behavior: SnackBarBehavior.floating,
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
    );
  }

  Widget _buildHome() {
    if (!_isInitialized) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: WaveColors.primary),
        ),
      );
    }

    switch (_sessionStatus) {
      case SessionStatus.valid:
        return const _TokenExpirationWrapper(child: HomeScreen());
      case SessionStatus.validOffline:
        return _TokenExpirationWrapper(child: _OfflineHomeWrapper(onRetry: _retryConnection));
      case SessionStatus.expired:
      case SessionStatus.noSession:
        return const LoginScreen();
    }
  }
}

/// Wrapper pour le mode offline
class _OfflineHomeWrapper extends StatelessWidget {
  final VoidCallback onRetry;

  const _OfflineHomeWrapper({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: WaveColors.warning,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.wifi_off, color: WaveColors.white, size: 20),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Mode hors ligne',
                      style: TextStyle(color: WaveColors.white, fontWeight: FontWeight.w500),
                    ),
                  ),
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: WaveColors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Text('Réessayer'),
                  ),
                ],
              ),
            ),
          ),
        ),
        const Expanded(child: HomeScreen()),
      ],
    );
  }
}

/// Wrapper qui surveille l'expiration du token et affiche le dialogue de re-connexion
/// Requirements: 10.3
class _TokenExpirationWrapper extends ConsumerStatefulWidget {
  final Widget child;

  const _TokenExpirationWrapper({required this.child});

  @override
  ConsumerState<_TokenExpirationWrapper> createState() => _TokenExpirationWrapperState();
}

class _TokenExpirationWrapperState extends ConsumerState<_TokenExpirationWrapper> {
  bool _isDialogShowing = false;

  @override
  Widget build(BuildContext context) {
    // Watch the needsRelogin provider
    final needsRelogin = ref.watch(needsReloginProvider);

    // Show dialog when token is invalid
    if (needsRelogin && !_isDialogShowing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showReloginDialog();
      });
    }

    return widget.child;
  }

  /// Affiche le dialogue de re-connexion
  /// Requirements: 10.3
  void _showReloginDialog() {
    if (_isDialogShowing) return;
    _isDialogShowing = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => _ReloginDialog(
        onReloginSuccess: () {
          _isDialogShowing = false;
          Navigator.of(context).pop();
          // Refresh sync status
          ref.read(syncStatusProvider.notifier).refresh();
        },
        onLogout: () {
          _isDialogShowing = false;
          Navigator.of(context).pop();
          _performLogout();
        },
      ),
    );
  }

  Future<void> _performLogout() async {
    // Logout handles SyncEngine.stop() and LocalDatabase.clearAll()
    // Requirements: 1.4, 1.5, 4.1
    await AuthService.instance.logout();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }
}

/// Dialogue de re-connexion
/// Requirements: 10.3, 10.4
class _ReloginDialog extends StatefulWidget {
  final VoidCallback onReloginSuccess;
  final VoidCallback onLogout;

  const _ReloginDialog({
    required this.onReloginSuccess,
    required this.onLogout,
  });

  @override
  State<_ReloginDialog> createState() => _ReloginDialogState();
}

class _ReloginDialogState extends State<_ReloginDialog> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _pinController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePin = true;
  String? _errorMessage;
  String? _originalPhone;
  bool _isDifferentUser = false;

  @override
  void initState() {
    super.initState();
    // Pre-fill phone number from current user if available
    final currentUser = AuthService.instance.currentUser;
    if (currentUser != null) {
      // Extract phone from email (format: phone@gestagent.com)
      final phone = currentUser.email.split('@').first;
      _phoneController.text = phone;
      _originalPhone = phone.replaceAll(' ', '');
    }
    
    // Listen for phone changes to detect different user
    _phoneController.addListener(_checkDifferentUser);
  }
  
  void _checkDifferentUser() {
    if (_originalPhone == null) return;
    final currentPhone = _phoneController.text.replaceAll(' ', '');
    final isDifferent = currentPhone != _originalPhone && currentPhone.length >= 8;
    if (isDifferent != _isDifferentUser) {
      setState(() => _isDifferentUser = isDifferent);
    }
  }

  @override
  void dispose() {
    _phoneController.removeListener(_checkDifferentUser);
    _phoneController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _relogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await AuthService.instance.relogin(
      _phoneController.text.trim(),
      _pinController.text,
    );

    if (!mounted) return;

    if (result.success) {
      widget.onReloginSuccess();
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage = result.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.lock_clock, color: WaveColors.warning, size: 28),
          const SizedBox(width: 12),
          const Text('Session expirée'),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Votre session a expiré. Veuillez vous reconnecter pour continuer la synchronisation.',
                style: TextStyle(color: WaveColors.textSecondary),
              ),
              const SizedBox(height: 8),
              if (!_isDifferentUser)
                const Text(
                  'Vos données locales seront préservées.',
                  style: TextStyle(
                    color: WaveColors.success,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              if (_isDifferentUser)
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: WaveColors.warning.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber, color: WaveColors.warning, size: 16),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Connexion avec un autre compte effacera les données locales non synchronisées.',
                          style: TextStyle(color: WaveColors.warning, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9\s]')),
                ],
                decoration: InputDecoration(
                  labelText: 'Numéro de téléphone',
                  prefixIcon: const Icon(Icons.phone_outlined),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Veuillez entrer votre numéro';
                  }
                  final digits = value.replaceAll(' ', '');
                  if (digits.length < 8) {
                    return 'Numéro invalide';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _pinController,
                obscureText: _obscurePin,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                maxLength: 5,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(5),
                ],
                onFieldSubmitted: (_) => _relogin(),
                decoration: InputDecoration(
                  labelText: 'Code PIN',
                  prefixIcon: const Icon(Icons.lock_outlined),
                  counterText: '',
                  suffixIcon: IconButton(
                    icon: Icon(_obscurePin ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscurePin = !_obscurePin),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Veuillez entrer votre code PIN';
                  }
                  if (value.length != 5) {
                    return 'Le code PIN doit contenir 5 chiffres';
                  }
                  return null;
                },
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: WaveColors.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: WaveColors.error, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(color: WaveColors.error, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : widget.onLogout,
          child: const Text('Déconnexion'),
        ),
        ElevatedButton(
          onPressed: _isLoading ? null : _relogin,
          style: ElevatedButton.styleFrom(
            backgroundColor: WaveColors.primary,
            foregroundColor: WaveColors.white,
          ),
          child: _isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(WaveColors.white),
                  ),
                )
              : const Text('Se reconnecter'),
        ),
      ],
    );
  }
}
