import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gest_agent/app.dart';
import '../services/auth_service.dart';
import '../services/initial_sync_service.dart';
import '../services/local_database.dart';
import '../services/sync_engine.dart';
import '../utils/constants.dart';
import 'signup_screen.dart';

/// Écran de connexion avec téléphone + PIN
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _pinController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePin = true;
  String? _syncStatus; // Status message during sync

  @override
  void dispose() {
    _phoneController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _syncStatus = 'Connexion...';
    });

    final result = await AuthService.instance.login(
      _phoneController.text.trim(),
      _pinController.text,
    );

    if (!mounted) return;

    if (!result.success) {
      setState(() {
        _isLoading = false;
        _syncStatus = null;
      });
      _showError(result.userMessage);
      return;
    }

    // Login successful, now perform initial sync
    await _performInitialSync();
  }

  /// Performs initial data sync after successful login.
  /// Requirements: 9.1, 9.2, 9.3, 9.4, 4.1
  Future<void> _performInitialSync() async {
    setState(() => _syncStatus = 'Synchronisation des données...');

    // Initialize local database (should already be initialized in main.dart,
    // but ensure it's ready)
    await LocalDatabase.instance.init();

    // Perform initial sync
    final syncResult = await InitialSyncService.instance.performInitialSync();

    if (!mounted) return;

    if (syncResult.success) {
      // Start SyncEngine after successful login and initial sync
      // Requirements: 4.1 - SyncEngine starts automatically after login
      SyncEngine.instance.start();
      
      setState(() {
        _isLoading = false;
        _syncStatus = null;
      });
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AgentApp()),
      );
    } else {
      // Show error with retry option
      _showSyncErrorDialog(syncResult.errorMessage ?? 'Erreur de synchronisation');
    }
  }

  /// Shows a dialog when initial sync fails, allowing retry.
  /// Requirements: 9.4
  void _showSyncErrorDialog(String errorMessage) {
    setState(() {
      _isLoading = false;
      _syncStatus = null;
    });

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Erreur de synchronisation'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(errorMessage),
            const SizedBox(height: 16),
            const Text(
              'Vérifiez votre connexion internet et réessayez.',
              style: TextStyle(
                fontSize: 14,
                color: WaveColors.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              // Logout and stay on login screen
              AuthService.instance.logout();
            },
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              // Retry sync
              setState(() {
                _isLoading = true;
                _syncStatus = 'Nouvelle tentative...';
              });
              _performInitialSync();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: WaveColors.primary,
              foregroundColor: WaveColors.white,
            ),
            child: const Text('Réessayer'),
          ),
        ],
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: WaveColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _navigateToSignup() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SignupScreen()),
    );
  }

  @override
  void initState() {
  if(kDebugMode){
      _phoneController.text = '60606060';
    _pinController.text = '12345';
  }
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildLogo(),
                  const SizedBox(height: 48),
                  _buildPhoneField(),
                  const SizedBox(height: 16),
                  _buildPinField(),
                  const SizedBox(height: 32),
                  _buildLoginButton(),
                  const SizedBox(height: 24),
                  _buildSignupLink(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogo() {
    return Column(
      children: [
        // Logo de l'app
        Image.asset(
          'assets/logo-gest.png',
          width: 100,
          height: 100,
        ),
        const SizedBox(height: 16),
        const Text(
          'Gest\'Agent',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: WaveColors.primary,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Connectez-vous pour continuer',
          style: TextStyle(
            fontSize: 14,
            color: WaveColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildPhoneField() {
    return TextFormField(
      controller: _phoneController,
      keyboardType: TextInputType.phone,
      textInputAction: TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9\s]')),
      ],
      decoration: InputDecoration(
        labelText: 'Numéro de téléphone',
        hintText: '77 123 45 67',
        prefixIcon: const Icon(Icons.phone_outlined),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        filled: true,
        fillColor: Colors.grey.shade50,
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
    );
  }

  Widget _buildPinField() {
    return TextFormField(
      controller: _pinController,
      obscureText: _obscurePin,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      maxLength: 5,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(5),
      ],
      onFieldSubmitted: (_) => _login(),
      decoration: InputDecoration(
        labelText: 'Code PIN',
        hintText: '•••••',
        prefixIcon: const Icon(Icons.lock_outlined),
        counterText: '',
        suffixIcon: IconButton(
          icon: Icon(_obscurePin ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _obscurePin = !_obscurePin),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        filled: true,
        fillColor: Colors.grey.shade50,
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
    );
  }

  Widget _buildLoginButton() {
    return Column(
      children: [
        SizedBox(
          height: 50,
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isLoading ? null : _login,
            style: ElevatedButton.styleFrom(
              backgroundColor: WaveColors.primary,
              foregroundColor: WaveColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            child: _isLoading
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(WaveColors.white),
                    ),
                  )
                : const Text(
                    'Se connecter',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
          ),
        ),
        // Show sync status message
        if (_syncStatus != null) ...[
          const SizedBox(height: 12),
          Text(
            _syncStatus!,
            style: const TextStyle(
              fontSize: 14,
              color: WaveColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSignupLink() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'Pas encore de compte ?',
          style: TextStyle(color: WaveColors.textSecondary),
        ),
        TextButton(
          onPressed: _navigateToSignup,
          child: const Text(
            'Créer un compte',
            style: TextStyle(
              color: WaveColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
