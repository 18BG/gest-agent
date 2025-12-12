import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize date formatting for French locale
  await initializeDateFormatting('fr_FR', null);
  
  // Initialize notification service
  await NotificationService.instance.init();
  
  // ProviderScope est le "conteneur" qui stocke tous les états Riverpod
  // Il doit envelopper toute l'application
  runApp(
    const ProviderScope(
      child: AgentApp(),
    ),
  );
}
