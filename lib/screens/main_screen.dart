import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/providers.dart';
import '../utils/constants.dart';
import 'home_screen.dart';
import 'operations_screen.dart';
import 'clients_screen.dart';
import 'settings_screen.dart';

/// Écran principal avec navigation BottomNav réelle
class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  int _currentIndex = 0;

  // Liste des écrans (lazy loading avec IndexedStack)
  final List<Widget> _screens = const [
    HomeTab(),
    OperationsScreen(),
    ClientsScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final capitalState = ref.watch(capitalStateProvider);
    final needsSetup = capitalState.needsCapitalSetup;

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: WaveColors.primary,
        unselectedItemColor: WaveColors.greyDark,
        items: [
          const BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Accueil'),
          const BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Opérations'),
          const BottomNavigationBarItem(icon: Icon(Icons.people), label: 'Clients'),
          BottomNavigationBarItem(
            icon: _buildSettingsIcon(needsSetup),
            label: 'Paramètres',
          ),
        ],
      ),
    );
  }

  /// Icône Paramètres avec badge orange si capital non défini
  Widget _buildSettingsIcon(bool showBadge) {
    if (!showBadge) return const Icon(Icons.settings);

    return Badge(
      backgroundColor: WaveColors.warning,
      smallSize: 8,
      child: const Icon(Icons.settings),
    );
  }
}
