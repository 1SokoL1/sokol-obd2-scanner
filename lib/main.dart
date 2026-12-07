import 'package:material_ui/material_ui.dart';

import 'ui/screens/first_run_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SokolApp());
}

class SokolApp extends StatelessWidget {
  const SokolApp({super.key});

  static const _background = Color(0xFF0B1114);
  static const _surface = Color(0xFF131D21);
  static const _surfaceHigh = Color(0xFF1A282D);
  static const _accent = Color(0xFF35D39A);

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _accent,
      brightness: Brightness.dark,
      surface: _surface,
    ).copyWith(
      primary: _accent,
      onPrimary: const Color(0xFF062219),
      secondary: const Color(0xFF7BCFB0),
      error: const Color(0xFFFF646D),
      surface: _surface,
      onSurface: const Color(0xFFE8F0F1),
      outline: const Color(0xFF304147),
    );

    return MaterialApp(
      title: 'SOKOL OBD2',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: scheme,
        scaffoldBackgroundColor: _background,
        canvasColor: _background,
        cardColor: _surface,
        dividerColor: const Color(0xFF29383D),
        appBarTheme: const AppBarTheme(
          backgroundColor: _background,
          foregroundColor: Color(0xFFE8F0F1),
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            color: Color(0xFFE8F0F1),
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: _surfaceHigh,
          labelStyle: const TextStyle(color: Color(0xFF9AAEB3)),
          hintStyle: const TextStyle(color: Color(0xFF64777D)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFF304147)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFF304147)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: _accent, width: 1.5),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _accent,
            foregroundColor: const Color(0xFF062219),
            disabledBackgroundColor: const Color(0xFF263439),
            disabledForegroundColor: const Color(0xFF73858A),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
            textStyle: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFE8F0F1),
            side: const BorderSide(color: Color(0xFF40545B)),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          ),
        ),
        textTheme: const TextTheme(
          headlineMedium: TextStyle(color: Color(0xFFE8F0F1), fontWeight: FontWeight.w800),
          titleLarge: TextStyle(color: Color(0xFFE8F0F1), fontWeight: FontWeight.w800),
          titleMedium: TextStyle(color: Color(0xFFE8F0F1), fontWeight: FontWeight.w700),
          bodyLarge: TextStyle(color: Color(0xFFD7E1E3)),
          bodyMedium: TextStyle(color: Color(0xFFB4C2C5)),
          bodySmall: TextStyle(color: Color(0xFF84979C)),
        ),
      ),
      home: const FirstRunScreen(),
    );
  }
}
