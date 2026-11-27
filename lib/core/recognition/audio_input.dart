// Mikrofon-Eingang mit niedriger Latenz.
//
// * Rohes PCM (16 Bit, mono, 22 050 Hz) wird als Stream gelesen – keine
//   Zwischendatei, keine Kompression.
// * Automatische Verstärkung, Echo- und Rauschunterdrückung sind
//   ausgeschaltet: Sie sind für Sprache gedacht und verfälschen Musik.
// * Ein Ringpuffer hält die letzten Sekunden für die Analyse bereit.

import 'dart:async';
import 'dart:typed_data';

import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

/// Ergebnis der Berechtigungsabfrage.
enum MikrofonStatus { erlaubt, abgelehnt, dauerhaftAbgelehnt }

class MikrofonBerechtigung {
  /// Fragt die Mikrofonberechtigung an (iOS: Systemdialog mit dem Text aus
  /// Info.plist; Android: Laufzeitberechtigung RECORD_AUDIO).
  static Future<MikrofonStatus> anfragen() async {
    var status = await Permission.microphone.status;
    if (status.isGranted) return MikrofonStatus.erlaubt;
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MikrofonStatus.dauerhaftAbgelehnt;
    }
    status = await Permission.microphone.request();
    if (status.isGranted) return MikrofonStatus.erlaubt;
    return status.isPermanentlyDenied
        ? MikrofonStatus.dauerhaftAbgelehnt
        : MikrofonStatus.abgelehnt;
  }

  /// Öffnet die App-Einstellungen, damit der Nutzer die Berechtigung
  /// nachträglich erteilen kann.
  static Future<void> einstellungenOeffnen() => openAppSettings();
}

/// Ringpuffer für Float-Samples.
class RingPuffer {
  final Float64List _daten;
  int _schreibPos = 0;
  int _gesamt = 0;

  RingPuffer(int kapazitaet) : _daten = Float64List(kapazitaet);

  int get kapazitaet => _daten.length;

  /// Anzahl aller jemals geschriebenen Samples.
  int get gesamt => _gesamt;

  void schreibe(Float64List samples) {
    for (final s in samples) {
      _daten[_schreibPos] = s;
      _schreibPos = (_schreibPos + 1) % _daten.length;
    }
    _gesamt += samples.length;
  }

  /// Kopiert die neuesten [anzahl] Samples (älteste zuerst). Fehlende
  /// Samples am Anfang sind 0 (Stille).
  Float64List letzte(int anzahl, [Float64List? ziel]) {
    final out = ziel ?? Float64List(anzahl);
    final vorhanden = _gesamt < _daten.length ? _gesamt : _daten.length;
    final cap = _daten.length;
    final start = _schreibPos - anzahl;
    for (var i = 0; i < anzahl; i++) {
      if (anzahl - i > vorhanden) {
        out[i] = 0; // noch nicht aufgenommen → Stille
        continue;
      }
      out[i] = _daten[((start + i) % cap + cap) % cap];
    }
    return out;
  }
}

/// Wandelt 16-Bit-PCM (Little Endian) in Floats im Bereich [-1, 1].
Float64List pcm16ZuFloat(Uint8List bytes) {
  final anzahl = bytes.length ~/ 2;
  final daten = ByteData.sublistView(bytes);
  final out = Float64List(anzahl);
  for (var i = 0; i < anzahl; i++) {
    out[i] = daten.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// Liefert das Mikrofonsignal als Stream von Float-Blöcken.
class AudioInput {
  static const sampleRate = 22050;

  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;
  final _controller = StreamController<Float64List>.broadcast();

  Stream<Float64List> get bloecke => _controller.stream;

  Future<void> start() async {
    final stream = await _recorder.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: sampleRate,
      numChannels: 1,
      autoGain: false,
      echoCancel: false,
      noiseSuppress: false,
      // Kleine Blöcke = geringe Latenz (~23 ms).
      streamBufferSize: 1024,
    ));
    Uint8List? rest;
    _sub = stream.listen((bytes) {
      // Ungerade Bytezahlen zusammensetzen, damit kein Sample zerfällt.
      if (rest != null) {
        bytes = Uint8List.fromList([...rest!, ...bytes]);
        rest = null;
      }
      if (bytes.length.isOdd) {
        rest = Uint8List.fromList([bytes.last]);
        bytes = Uint8List.sublistView(bytes, 0, bytes.length - 1);
      }
      _controller.add(pcm16ZuFloat(bytes));
    });
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    await _recorder.stop();
  }

  Future<void> dispose() async {
    await stop();
    await _recorder.dispose();
    await _controller.close();
  }
}
