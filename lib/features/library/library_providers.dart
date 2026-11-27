// Riverpod-Provider für die Bibliothek.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/score.dart';
import 'library_entry.dart';
import 'library_repository.dart';

/// App-Datenverzeichnis. Wird in main() mit dem echten Verzeichnis
/// überschrieben (und in Tests mit einem temporären).
final appVerzeichnisProvider = Provider<Directory>(
  (ref) => throw UnimplementedError('appVerzeichnisProvider muss überschrieben werden'),
);

final libraryRepositoryProvider =
    Provider<LibraryRepository>((ref) => LibraryRepository(ref.watch(appVerzeichnisProvider)));

/// Liste aller Stücke inkl. Fortschritt.
class LibraryNotifier extends AsyncNotifier<List<LibraryEntry>> {
  LibraryRepository get _repo => ref.read(libraryRepositoryProvider);

  @override
  Future<List<LibraryEntry>> build() => ref.watch(libraryRepositoryProvider).ladeAlle();

  Future<void> neuLaden() async {
    state = AsyncData(await _repo.ladeAlle());
  }

  /// Importiert eine Datei. Wirft [ImportException] bei ungültigen Dateien,
  /// damit die Oberfläche eine verständliche Meldung zeigen kann.
  Future<LibraryEntry> importieren(String name, Uint8List bytes) async {
    final eintrag = await _repo.importiere(name, bytes);
    await neuLaden();
    return eintrag;
  }

  Future<void> loeschen(String id) async {
    await _repo.loesche(id);
    await neuLaden();
  }

  Future<void> umbenennen(String id, String titel) async {
    if (titel.trim().isEmpty) return;
    await _repo.benenneUm(id, titel);
    await neuLaden();
  }
}

final libraryProvider =
    AsyncNotifierProvider<LibraryNotifier, List<LibraryEntry>>(LibraryNotifier.new);

/// Lädt das Notenmodell eines Eintrags.
final scoreProvider = FutureProvider.autoDispose.family<Score, String>((ref, id) async {
  final repo = ref.watch(libraryRepositoryProvider);
  final eintraege = await repo.ladeAlle();
  final eintrag = eintraege.where((e) => e.id == id).firstOrNull;
  if (eintrag == null) throw const ImportException('Stück nicht gefunden.');
  return repo.ladeScore(eintrag);
});
