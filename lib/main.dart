import 'package:flutter/material.dart';
import 'services/services.dart';
import 'screens/home.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(const ManicureNotebookApp());
}

class ManicureNotebookApp extends StatefulWidget {
  const ManicureNotebookApp({super.key});
  static ManicureNotebookAppState? of(BuildContext context) =>
      context.findAncestorStateOfType<ManicureNotebookAppState>();
  @override
  State<ManicureNotebookApp> createState() => ManicureNotebookAppState();
}

class ManicureNotebookAppState extends State<ManicureNotebookApp> {
  ThemeMode _themeMode = ThemeMode.light;
  void setDarkMode(bool dark) => setState(() => _themeMode = dark ? ThemeMode.dark : ThemeMode.light);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Блокнот мастера',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true, brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF2D55), brightness: Brightness.light, surface: const Color(0xFFFFFFFF)),
        scaffoldBackgroundColor: const Color(0xFFF5F5F7)),
      darkTheme: ThemeData(
        useMaterial3: true, brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF2D55), brightness: Brightness.dark, surface: const Color(0xFF1C1C1E)),
        scaffoldBackgroundColor: const Color(0xFF000000)),
      home: const MasterHomeScreen(),
    );
  }
}
