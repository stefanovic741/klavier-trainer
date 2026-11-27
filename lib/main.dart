// Einstiegspunkt des Klavier-Trainers.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'features/library/library_providers.dart';
import 'features/library/library_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Alle Daten liegen im privaten Dokumentenordner der App.
  final verzeichnis = await getApplicationDocumentsDirectory();
  runApp(ProviderScope(
    overrides: [appVerzeichnisProvider.overrideWithValue(verzeichnis)],
    child: const KlavierTrainerApp(),
  ));
}

class KlavierTrainerApp extends StatelessWidget {
  const KlavierTrainerApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF3949AB);
    return MaterialApp(
      title: 'Klavier-Trainer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: .fromSeed(seedColor: seed)),
      darkTheme: ThemeData(colorScheme: .fromSeed(seedColor: seed, brightness: Brightness.dark)),
      home: const LibraryScreen(),
    );
  }
}
