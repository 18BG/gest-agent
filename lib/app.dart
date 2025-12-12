import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/providers.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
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

    // Charger le capital si connecté
    if (sessionStatus == SessionStatus.valid) {
      // ref.read() pour les actions (pas de rebuild)
      await ref.read(capitalStateProvider.notifier).load();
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
        return const HomeScreen();
      case SessionStatus.validOffline:
        return _OfflineHomeWrapper(onRetry: _retryConnection);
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
