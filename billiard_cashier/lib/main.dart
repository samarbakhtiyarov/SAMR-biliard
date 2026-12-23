import 'package:flutter/material.dart';
import 'screens/pin_login_screen.dart';
import 'services/database_service.dart';
import 'services/sync_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DatabaseService.instance.db;
  await SyncService.instance.init();
  runApp(const BilliardCashierApp());
}

class BilliardCashierApp extends StatelessWidget {
  const BilliardCashierApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Billiard Pro — Kassir',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF070B09),
        cardColor: const Color(0xFF0F1814),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF22C55E),
          secondary: Color(0xFFF59E0B),
          surface: Color(0xFF0F1814),
          error: Color(0xFFEF4444),
        ),
      ),
      home: const PinLoginScreen(),
    );
  }
}
