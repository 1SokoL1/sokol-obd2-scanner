import 'package:material_ui/material_ui.dart';
import 'ui/screens/first_run_screen.dart';

void main() => runApp(const SokolApp());

class SokolApp extends StatelessWidget {
  const SokolApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'SOKOL OBD2',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF176B52)),
          useMaterial3: true,
        ),
        home: const FirstRunScreen(),
      );
}
