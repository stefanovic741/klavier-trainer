// Übungsbildschirm: Notenblatt, Steuerleiste, Tempoanzeige, Klaviatur.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/following/score_follower.dart';
import '../../core/models/score.dart';
import '../../core/recognition/audio_input.dart';
import '../library/library_providers.dart';
import '../settings/app_settings.dart';
import '../settings/settings_screen.dart';
import 'falling_notes_view.dart';
import 'piano_keyboard.dart';
import 'practice_controller.dart';
import 'result_sheet.dart';
import 'sheet_view.dart';

class PracticeScreen extends ConsumerWidget {
  final String stueckId;
  final String titel;

  const PracticeScreen({super.key, required this.stueckId, required this.titel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scoreAsync = ref.watch(scoreProvider(stueckId));
    final einst = ref.watch(einstellungenProvider);
    final animation = einst.ansicht == Ansicht.animation;
    return Scaffold(
      appBar: AppBar(
        title: Text(titel, overflow: TextOverflow.ellipsis),
        actions: [
          // Umschalten zwischen Klavier-Animation und Notenblatt.
          IconButton(
            tooltip: animation ? 'Notenblatt zeigen' : 'Klavier-Animation zeigen',
            icon: Icon(animation ? Icons.library_music_outlined : Icons.piano),
            onPressed: () => ref.read(einstellungenProvider.notifier).aendern(
                einst.copyWith(ansicht: animation ? Ansicht.noten : Ansicht.animation)),
          ),
          IconButton(
            tooltip: 'Einstellungen',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: scoreAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Das Stück konnte nicht geladen werden:\n$e', textAlign: TextAlign.center),
          ),
        ),
        data: (score) => _UebAnsicht(stueckId: stueckId, score: score),
      ),
    );
  }
}

class _UebAnsicht extends ConsumerStatefulWidget {
  final String stueckId;
  final Score score;
  const _UebAnsicht({required this.stueckId, required this.score});

  @override
  ConsumerState<_UebAnsicht> createState() => _UebAnsichtState();
}

class _UebAnsichtState extends ConsumerState<_UebAnsicht> {
  PracticeController get _ctrl => ref.read(practiceProvider(widget.stueckId).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ctrl.setzeScore(widget.score));
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(practiceProvider(widget.stueckId));
    final einst = ref.watch(einstellungenProvider);
    final score = widget.score;

    // Auswertung als Bottom Sheet zeigen, sobald ein Durchgang endet.
    ref.listen(practiceProvider(widget.stueckId).select((s) => s.auswertung), (alt, neu) {
      if (neu != null && alt == null) _zeigeAuswertung();
    });

    final (lo, hi) = score.tonumfang;
    final (von, bis) = PianoKeyboard.bereich(lo, hi);
    final laeuft = st.status == UebStatus.laeuft;
    final animation = einst.ansicht == Ansicht.animation;

    // Erwartete Töne nach Hand aufteilen (Tasten leuchten in der Handfarbe).
    // Vor dem Start leuchtet der erste Akkord als Vorschau: So siehst du,
    // wo du die Hände hinlegen musst.
    ScoreStep? schritt;
    var erwartet = st.erwartet;
    if (laeuft && st.schrittIndex != null) {
      schritt = score.steps[st.schrittIndex!];
    } else if (!laeuft) {
      final start = _ctrl.beatJetzt();
      schritt = score.steps
          .where((s) => s.beat >= start - 1e-6 && s.erwarteteToene(st.haende).isNotEmpty)
          .firstOrNull;
      erwartet = schritt?.erwarteteToene(st.haende) ?? const {};
    }
    final erwartetLinks = {
      if (schritt != null)
        for (final n in schritt.notes)
          if (n.hand == Hand.links && erwartet.contains(n.midi)) n.midi,
    };
    final erwartetRechts = erwartet.difference(erwartetLinks);

    final klaviatur = PianoKeyboard(
      vonMidi: von,
      bisMidi: bis,
      erwartet: erwartetRechts,
      erwartetLinks: erwartetLinks,
      erkannt: st.erkannt,
      falsch: st.falsch,
    );

    final schleife = st.schleifeAktiv
        ? (score.measures[st.vonTakt!].startBeat, score.measures[st.bisTakt!].endBeat)
        : null;

    return Column(
      children: [
        _Steuerleiste(stueckId: widget.stueckId, score: score),
        if (st.hinweis != null)
          MaterialBanner(
            content: Text(st.hinweis!),
            actions: [
              if (st.mikrofonDauerhaftVerweigert)
                TextButton(
                  onPressed: MikrofonBerechtigung.einstellungenOeffnen,
                  child: const Text('Einstellungen öffnen'),
                ),
              TextButton(onPressed: _ctrl.hinweisSchliessen, child: const Text('OK')),
            ],
          ),
        if (animation) ...[
          // Klavier-Animation: Noten fallen direkt auf die Tasten darunter.
          _Statuszeile(stueckId: widget.stueckId, st: st, score: score),
          Expanded(
            child: FallingNotesView(
              score: score,
              vonMidi: von,
              bisMidi: bis,
              haende: st.haende,
              zielBeat: _ctrl.beatJetzt,
              gleichmaessig: st.modus == FolgeModus.mitlaufen,
              laeuft: laeuft,
              schrittFarben: st.schrittFarben,
              aktuellerSchritt: laeuft ? st.schrittIndex : null,
              schleife: schleife,
              sichtBeats: 8 / einst.zoom,
            ),
          ),
          SizedBox(height: 110, child: klaviatur),
        ] else ...[
          Expanded(
            child: SheetView(score: score, befehle: _ctrl.befehle, zoom: einst.zoom),
          ),
          _Statuszeile(stueckId: widget.stueckId, st: st, score: score),
          if (einst.klaviaturAnzeigen) SizedBox(height: 90, child: klaviatur),
        ],
      ],
    );
  }

  void _zeigeAuswertung() {
    final st = ref.read(practiceProvider(widget.stueckId));
    final erg = st.auswertung;
    if (erg == null || !mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => ResultSheet(
        ergebnis: erg,
        zielBpm: widget.score.bpm * erg.tempoFaktor,
        stufeAufgestiegen: st.stufeAufgestiegen,
        naechsterFaktor: st.tempoFaktor,
        nochmal: () => Navigator.of(ctx).pop(),
        taktUeben: (nr) {
          final idx = widget.score.measures.indexWhere((m) => m.number == nr);
          if (idx >= 0) {
            _ctrl.auswertungSchliessen();
            _ctrl.setzeSchleife(idx, idx);
          }
          Navigator.of(ctx).pop();
        },
      ),
    ).whenComplete(() {
      if (mounted) _ctrl.auswertungSchliessen();
    });
  }
}

/// Modus, Hände, Schleife und Tempostufe.
class _Steuerleiste extends ConsumerWidget {
  final String stueckId;
  final Score score;
  const _Steuerleiste({required this.stueckId, required this.score});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(practiceProvider(stueckId));
    final ctrl = ref.read(practiceProvider(stueckId).notifier);
    final gesperrt = st.status == UebStatus.laeuft || st.status == UebStatus.startet;

    String schleifenText() {
      if (!st.schleifeAktiv) return 'Ganzes Stück';
      final a = score.measures[st.vonTakt!].number, b = score.measures[st.bisTakt!].number;
      return a == b ? 'Takt $a' : 'Takt $a–$b';
    }

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            SegmentedButton<FolgeModus>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: FolgeModus.warten, label: Text('Warten'), icon: Icon(Icons.pause_circle_outline)),
                ButtonSegment(value: FolgeModus.mitlaufen, label: Text('Mitlaufen'), icon: Icon(Icons.play_circle_outline)),
              ],
              selected: {st.modus},
              onSelectionChanged: gesperrt ? null : (s) => ctrl.setzeModus(s.first),
            ),
            const SizedBox(width: 8),
            SegmentedButton<HandSelection>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: HandSelection.links, label: Text('Links')),
                ButtonSegment(value: HandSelection.beide, label: Text('Beide')),
                ButtonSegment(value: HandSelection.rechts, label: Text('Rechts')),
              ],
              selected: {st.haende},
              onSelectionChanged: gesperrt ? null : (s) => ctrl.setzeHaende(s.first),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: Icon(st.schleifeAktiv ? Icons.repeat_on : Icons.repeat, size: 18),
              label: Text(schleifenText()),
              onPressed: gesperrt ? null : () => _schleifeWaehlen(context, ref),
            ),
            const SizedBox(width: 8),
            for (var i = 0; i < st.stufen.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ChoiceChip(
                  label: Text('${(st.stufen[i] * 100).round()} %'),
                  selected: st.stufenIndex == i,
                  onSelected: gesperrt ? null : (_) => ctrl.setzeStufe(i),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _schleifeWaehlen(BuildContext context, WidgetRef ref) async {
    final st = ref.read(practiceProvider(stueckId));
    final ctrl = ref.read(practiceProvider(stueckId).notifier);
    final letzter = (score.measures.length - 1).toDouble();
    var bereich = RangeValues(
      (st.vonTakt ?? 0).toDouble(),
      (st.bisTakt ?? (score.measures.length - 1).clamp(0, 3)).toDouble(),
    );
    final ergebnis = await showDialog<RangeValues?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final a = score.measures[bereich.start.round()].number;
          final b = score.measures[bereich.end.round()].number;
          return AlertDialog(
            title: const Text('Takte in Schleife üben'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(a == b ? 'Takt $a' : 'Takt $a bis $b', style: Theme.of(ctx).textTheme.titleMedium),
                if (letzter > 0)
                  RangeSlider(
                    values: bereich,
                    min: 0,
                    max: letzter,
                    divisions: letzter.round(),
                    labels: RangeLabels('$a', '$b'),
                    onChanged: (v) => setState(() => bereich = v),
                  ),
                Text(
                  'Die Schleife startet mit ${(st.stufen.first * 100).round()} % Tempo und wird '
                  'schneller, sobald du sie sicher spielst.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              if (st.schleifeAktiv)
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(const RangeValues(-1, -1)),
                  child: const Text('Schleife aufheben'),
                ),
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Abbrechen')),
              FilledButton(onPressed: () => Navigator.of(ctx).pop(bereich), child: const Text('Übernehmen')),
            ],
          );
        },
      ),
    );
    if (ergebnis == null) return;
    if (ergebnis.start < 0) {
      ctrl.setzeSchleife(null, null);
    } else {
      ctrl.setzeSchleife(ergebnis.start.round(), ergebnis.end.round());
    }
  }
}

/// Start/Stopp, gemessenes Tempo, Zieltempo, aktueller Takt.
class _Statuszeile extends ConsumerWidget {
  final String stueckId;
  final PracticeState st;
  final Score score;
  const _Statuszeile({required this.stueckId, required this.st, required this.score});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(practiceProvider(stueckId).notifier);
    final t = Theme.of(context).textTheme;
    final laeuft = st.status == UebStatus.laeuft;
    final takt = st.schrittIndex != null ? score.measures[score.steps[st.schrittIndex!].measureIndex].number : null;

    return Material(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            FilledButton.icon(
              onPressed: st.status == UebStatus.startet ? null : (laeuft ? ctrl.stoppen : ctrl.starten),
              icon: Icon(laeuft ? Icons.stop : Icons.mic),
              label: Text(laeuft ? 'Stopp' : 'Start'),
              style: laeuft ? FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error) : null,
            ),
            const SizedBox(width: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  st.gemessenBpm != null ? '${st.gemessenBpm!.round()} BPM' : '– BPM',
                  style: t.titleLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                Text('Ziel ${st.zielBpm.round()} BPM (${(st.tempoFaktor * 100).round()} %)', style: t.bodySmall),
              ],
            ),
            const Spacer(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (takt != null) Text('Takt $takt', style: t.titleMedium),
                if (laeuft) Text(st.detectorName, style: t.bodySmall),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
