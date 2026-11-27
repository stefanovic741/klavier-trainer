// Startbildschirm: Bibliothek der eigenen Stücke.

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/import/score_importer.dart';
import '../../core/models/score.dart';
import '../practice/practice_screen.dart';
import '../settings/settings_screen.dart';
import 'library_entry.dart';
import 'library_providers.dart';

String datum(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  bool _importiert = false;

  @override
  Widget build(BuildContext context) {
    final bibliothek = ref.watch(libraryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Klavier-Trainer'),
        actions: [
          IconButton(
            tooltip: 'Einstellungen',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importiert ? null : _importieren,
        icon: _importiert
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.library_add),
        label: const Text('Noten importieren'),
      ),
      body: bibliothek.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Bibliothek konnte nicht geladen werden: $e')),
        data: (eintraege) => eintraege.isEmpty
            ? const _LeereBibliothek()
            : ListView.separated(
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: eintraege.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => _StueckKachel(eintrag: eintraege[i]),
              ),
      ),
    );
  }

  /// Öffnet die Dateiauswahl. Erlaubt sind nur MusicXML und MIDI – es wird
  /// nichts aus dem Internet geladen.
  Future<void> _importieren() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _importiert = true);
    try {
      // FileType.any, weil iOS für .mxl/.musicxml oft keinen Dateityp kennt;
      // die Endung wird unten selbst geprüft.
      final dateien = await FilePicker.pickFiles(type: FileType.any, dialogTitle: 'Noten auswählen');
      var ok = 0;
      final fehler = <String>[];
      for (final d in dateien) {
        final endung = p.extension(d.name).toLowerCase().replaceFirst('.', '');
        if (!ScoreImporter.erlaubteEndungen.contains(endung)) {
          fehler.add('${d.name}: nur MusicXML (.xml, .musicxml, .mxl) und MIDI (.mid)');
          continue;
        }
        try {
          await ref.read(libraryProvider.notifier).importieren(d.name, await d.readAsBytes());
          ok++;
        } on ImportException catch (e) {
          fehler.add('${d.name}: ${e.message}');
        }
      }
      if (ok > 0) {
        messenger.showSnackBar(SnackBar(content: Text(ok == 1 ? 'Stück importiert.' : '$ok Stücke importiert.')));
      }
      if (fehler.isNotEmpty && mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Import fehlgeschlagen'),
            content: Text(fehler.join('\n\n')),
            actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _importiert = false);
    }
  }
}

class _LeereBibliothek extends StatelessWidget {
  const _LeereBibliothek();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.piano, size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text('Noch keine Stücke', style: t.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Importiere deine gekauften Noten als MusicXML (.xml, .musicxml, .mxl) '
              'oder MIDI (.mid). Sie werden nur auf diesem Gerät gespeichert.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _StueckKachel extends ConsumerWidget {
  final LibraryEntry eintrag;
  const _StueckKachel({required this.eintrag});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final beste = eintrag.besteTrefferquote;
    final teile = [
      'Importiert ${datum(eintrag.importiertAm)}',
      if (eintrag.zuletztGeuebt != null) 'zuletzt geübt ${datum(eintrag.zuletztGeuebt!)}',
    ];
    return ListTile(
      leading: CircleAvatar(
        child: beste == null ? const Icon(Icons.music_note) : Text('${(beste * 100).round()}'),
      ),
      title: Text(eintrag.titel),
      subtitle: Text([
        teile.join(' · '),
        if (eintrag.sitzungen.isNotEmpty)
          'Stand: Takt ${eintrag.letzterTakt + 1} · ${eintrag.sitzungen.length} Durchgänge · Bestwert ${(beste! * 100).round()} %',
      ].join('\n')),
      isThreeLine: eintrag.sitzungen.isNotEmpty,
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PracticeScreen(stueckId: eintrag.id, titel: eintrag.titel),
      )),
      trailing: PopupMenuButton<String>(
        onSelected: (aktion) => switch (aktion) {
          'fortschritt' => _fortschritt(context),
          'umbenennen' => _umbenennen(context, ref),
          'loeschen' => _loeschen(context, ref),
          _ => null,
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'fortschritt', child: Text('Fortschritt')),
          PopupMenuItem(value: 'umbenennen', child: Text('Umbenennen')),
          PopupMenuItem(value: 'loeschen', child: Text('Löschen')),
        ],
      ),
    );
  }

  Future<void> _fortschritt(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _FortschrittSheet(eintrag: eintrag),
      );

  Future<void> _umbenennen(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController(text: eintrag.titel);
    final neu = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Umbenennen'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(labelText: 'Titel')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text), child: const Text('Speichern')),
        ],
      ),
    );
    if (neu != null) await ref.read(libraryProvider.notifier).umbenennen(eintrag.id, neu);
  }

  Future<void> _loeschen(BuildContext context, WidgetRef ref) async {
    final ja = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stück löschen?'),
        content: Text('„${eintrag.titel}“ und der gespeicherte Übungsfortschritt werden von diesem '
            'Gerät entfernt. Deine Originaldatei bleibt unverändert.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ja == true) await ref.read(libraryProvider.notifier).loeschen(eintrag.id);
  }
}

/// Übersicht aller Durchgänge eines Stücks.
class _FortschrittSheet extends StatelessWidget {
  final LibraryEntry eintrag;
  const _FortschrittSheet({required this.eintrag});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final sitzungen = eintrag.sitzungen.reversed.toList();
    const haende = {'beide': 'beide Hände', 'rechts': 'rechte Hand', 'links': 'linke Hand'};
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Fortschritt: ${eintrag.titel}', style: t.titleLarge),
            ),
            if (sitzungen.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Noch keine Durchgänge.'),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SizedBox(height: 80, child: _Verlaufslinie(werte: [for (final s in eintrag.sitzungen) s.trefferquote])),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: sitzungen.length,
                  itemBuilder: (_, i) {
                    final s = sitzungen[i];
                    return ListTile(
                      dense: true,
                      title: Text('${(s.trefferquote * 100).round()} % · ${datum(s.datum)}'),
                      subtitle: Text([
                        haende[s.haende] ?? s.haende,
                        s.modus == 'mitlaufen' ? 'Mitlaufen' : 'Warten',
                        'Tempo ${(s.tempoFaktor * 100).round()} %',
                        if (s.durchschnittBpm > 0) '${s.durchschnittBpm.round()} BPM',
                        if (s.schwierigsteTakte.isNotEmpty) 'schwer: Takt ${s.schwierigsteTakte.join(', ')}',
                      ].join(' · ')),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Kleine Linie der Trefferquoten (0–100 %) über alle Durchgänge.
class _Verlaufslinie extends StatelessWidget {
  final List<double> werte;
  const _Verlaufslinie({required this.werte});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _LinienMaler(werte, Theme.of(context).colorScheme.primary), size: Size.infinite);
}

class _LinienMaler extends CustomPainter {
  final List<double> w;
  final Color farbe;
  _LinienMaler(this.w, this.farbe);

  @override
  void paint(Canvas canvas, Size size) {
    if (w.isEmpty) return;
    final pfad = Path();
    for (var i = 0; i < w.length; i++) {
      final x = w.length == 1 ? size.width / 2 : i / (w.length - 1) * size.width;
      final y = size.height - w[i].clamp(0, 1) * size.height;
      i == 0 ? pfad.moveTo(x, y) : pfad.lineTo(x, y);
      canvas.drawCircle(Offset(x, y), 3, Paint()..color = farbe);
    }
    canvas.drawPath(pfad, Paint()
      ..color = farbe
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_LinienMaler alt) => alt.w != w;
}
