import 'package:flutter/material.dart';
import 'providers/capital_state.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'utils/constants.dart';

/// Main application widget - Simple MaterialApp
class WaveAgentApp extends StatefulWidget {
  const WaveAgentApp({super.key});

  @override
  State<WaveAgentApp> createState() => _WaveAgentAppState();
}

class _WaveAgentAppState extends State<WaveAgentApp> {
  bool _isInitialized = false;
  SessionStatus _sessionStatus = SessionStatus.noSession;

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    // Initialiser PocketBase avec l'URL depuis les constantes
    await DatabaseService.instance.init(AppConstants.pocketbaseUrl);

    // Vérifier si une session existe
    final sessionStatus = await AuthService.instance.checkSession();

    // Charger le capital déclaré (non-bloquant)
    CapitalState.instance.load();

    setState(() {
      _isInitialized = true;
      _sessionStatus = sessionStatus;
    });
  }

  /// Retry la connexion (appelé depuis l'écran offline)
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

  /// Construit le thème simple de l'application
  /// Design sobre: bleu Wave #00A8E8, gris, blanc
  ThemeData _buildTheme() {
    return ThemeData(
      // Utiliser Material 3
      useMaterial3: true,
      
      // Color scheme basé sur les couleurs Wave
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
      
      // Fond blanc propre
      scaffoldBackgroundColor: WaveColors.white,
      
      // AppBar simple - bleu Wave avec texte blanc
      appBarTheme: const AppBarTheme(
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
        elevation: 0,
        centerTitle: true,
      ),
      
      // Boutons élevés - bleu Wave
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: WaveColors.primary,
          foregroundColor: WaveColors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      
      // Boutons texte - bleu Wave
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: WaveColors.primary,
        ),
      ),
      
      // FAB - bleu Wave
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: WaveColors.primary,
        foregroundColor: WaveColors.white,
      ),
      
      // Cards simples - fond blanc, ombre subtile
      cardTheme: CardThemeData(
        color: WaveColors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      
      // Champs de saisie - bordure grise, focus bleu Wave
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
      
      // Dividers - gris clair
      dividerTheme: const DividerThemeData(
        color: WaveColors.greyLight,
        thickness: 1,
      ),
      
      // Bottom navigation - sobre
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: WaveColors.white,
        selectedItemColor: WaveColors.primary,
        unselectedItemColor: WaveColors.greyDark,
        elevation: 8,
      ),
      
      // SnackBar - sobre
      snackBarTheme: SnackBarThemeData(
        backgroundColor: WaveColors.textPrimary,
        contentTextStyle: const TextStyle(color: WaveColors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      
      // ListTile - sobre
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
    );
  }

  Widget _buildHome() {
    if (!_isInitialized) {
      // Écran de chargement pendant l'initialisation
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(
            color: WaveColors.primary,
          ),
        ),
      );
    }

    switch (_sessionStatus) {
      case SessionStatus.valid:
        return const HomeScreen();
      case SessionStatus.validOffline:
        // Session locale valide mais pas de connexion
        // Afficher le home avec un banner d'avertissement
        return _OfflineHomeWrapper(onRetry: _retryConnection);
      case SessionStatus.expired:
      case SessionStatus.noSession:
        return const LoginScreen();
    }
  }
}

/// Wrapper pour afficher le home en mode offline avec banner
class _OfflineHomeWrapper extends StatelessWidget {
  final VoidCallback onRetry;

  const _OfflineHomeWrapper({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Banner d'avertissement offline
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
        // Home screen
        const Expanded(child: HomeScreen()),
      ],
    );
  }
}
