# Klavier-Trainer

Flutter-App (iOS und Android) zum Üben eigener, gekaufter Klavierstücke.
Du importierst deine Noten als MusicXML oder MIDI. Die App zeigt das Notenblatt
mit beiden Systemen, hört über das Mikrofon zu (auch Akkorde beider Hände) und
folgt deinem Spiel.

Alles läuft **offline auf dem Gerät**. Es werden keine Noten mitgeliefert oder
heruntergeladen, und das Mikrofonsignal wird weder gespeichert noch übertragen.

---

## Funktionen

| Bereich | Was die App kann |
|---|---|
| **Import** | MusicXML (`.xml`, `.musicxml`), komprimiertes MusicXML (`.mxl`), MIDI (`.mid`). Die Stücke landen in einer lokalen Bibliothek mit Titel, Importdatum, zuletzt geübt, Stand und Bestwert. |
| **Klavier-Animation** (Standard) | Kein Notenlesen nötig: Die Töne fallen als Balken von oben auf die Tasten. Wenn ein Balken die Tastatur berührt, ist die Taste dran, und die Balkenlänge entspricht der Tondauer. Rechte Hand **blau**, linke Hand **orange**, die nicht geübte Hand blass. Auf den Balken stehen die Notennamen (C, Cis, D …), dazu kommen Taktlinien mit Nummern. Die Tasten des nächsten Akkords leuchten in der Handfarbe, auch schon vor dem Start. Ohne laufenden Durchgang kannst du mit dem Finger vorblättern. |
| **Notenblatt** (umschaltbar) | OpenSheetMusicDisplay in einer WebView: Violin- und Bassschlüssel, Cursor auf der aktuellen Stelle, automatisches Mitscrollen. MIDI-Dateien wandelt die App dafür automatisch in Noten um. |
| **Klaviatur** | Optional unten: erwartete Tasten **blau**, richtig gespielte **grün**, falsche **rot**. |
| **Erkennung** | *Basic Pitch* (Spotify, TensorFlow Lite) für polyphone Erkennung. Als Fallback eine *FFT/Chroma*-Akkorderkennung mit sehr geringer Latenz. Ein Akkord gilt als richtig ab 80 % erkannter Töne (einstellbar 50–100 %). |
| **Score Following** | **Warten**: Der Cursor geht erst weiter, wenn du richtig gespielt hast. **Mitlaufen**: Der Cursor läuft im Tempo weiter und bewertet nur. Dein aktuelles Tempo wird in BPM angezeigt. |
| **Üben** | Linke, rechte oder beide Hände. Takte als Schleife mit Tempostufen (z. B. 60 % → 80 % → 100 %, die nächste Stufe ab 90 % Treffern). |
| **Farben** (Animation und Notenblatt) | Richtig **grün**, verpasst **gelb**. **Rot**, wenn du an dieser Stelle danebengegriffen hast (statt des Tons kam ein falscher). |
| **Auswertung** | Nach jedem Durchgang: Trefferquote, Zahl richtiger/falscher/verpasster Töne, schwierigste Takte (antippen, um sie direkt als Schleife zu üben) und Tempo-Verlauf als Diagramm. |
| **Fortschritt** | Wird pro Stück gespeichert (Menü ⋮ → *Fortschritt*). |

---

## Projekt starten (Windows-PC)

Flutter ist bereits unter `C:\src\flutter` installiert und im Benutzer-PATH
eingetragen. Öffne eine **neue** PowerShell im Projektordner (`C:\Klavier app`):

```powershell
flutter pub get
```

```powershell
flutter test
```

Die Tests (69 Stück) prüfen ohne Gerät: Import von MusicXML/MXL/MIDI,
Bibliothek, Notenvergleich, Akkorderkennung mit künstlichen Klaviertönen,
Score Following in beiden Modi, Tempomessung, Auswertung, Klavier-Animation
und weitere Oberflächenteile.

Bilder der Klavier-Animation zur Sichtprüfung erzeugen:

```powershell
$env:KLAVIER_SCREENSHOTS = "$PWD\screenshots"; flutter test test/animation_test.dart
```

### Notenblatt im Browser ausprobieren

Die Notenblatt-Seite lässt sich ohne Handy testen:

```powershell
dart run tool/serve_assets.dart
```

Danach `http://localhost:8765/sheet.html` im Browser öffnen. In der
Entwicklerkonsole kannst du z. B. `klavier.laden(xmlText, 1.0)`,
`klavier.cursorAufBeat(4)` oder `klavier.faerbeAktuelle({"60": "#2E7D32"})`
aufrufen.

---

## Auf das iPhone bringen

iOS-Apps können nur auf einem **Mac mit Xcode** gebaut werden, nicht unter
Windows. Ohne eigenen Mac übernimmt das ein Cloud-Dienst. Es gibt drei Wege:

| Weg | Mac nötig? | Kosten | Laufzeit auf dem Gerät |
|---|---|---|---|
| **C: GitHub + Sideloadly** (empfohlen) | nein | 0 € | 7 Tage, dann neu aufspielen |
| A: eigener Mac + Xcode | ja | 0 € | 7 Tage, dann neu aufspielen |
| B: Codemagic + TestFlight | nein | 99 €/Jahr | 90 Tage pro Build |

### Weg C: ohne Mac und kostenlos (GitHub + Sideloadly)

GitHub baut die App kostenlos auf einem Mac in der Cloud, allerdings ohne
Signatur. Das Windows-Programm **Sideloadly** signiert sie mit deiner
**normalen Apple-ID** und spielt sie per USB-Kabel aufs iPhone oder iPad.

**Einmalig einrichten**

1. **GitHub-Konto anlegen:** <https://github.com/signup> (kostenlos).
2. **Leeres, privates Repository anlegen:** Oben rechts auf **+** →
   **New repository** → Name z. B. `klavier-trainer` → **Private** wählen →
   *keine* README, .gitignore oder Lizenz hinzufügen → **Create repository**.
3. **Projekt hochladen:** In PowerShell im Projektordner (`C:\Klavier app`),
   dabei `DEIN-NAME` durch deinen GitHub-Benutzernamen ersetzen:
   ```powershell
   git remote add origin https://github.com/DEIN-NAME/klavier-trainer.git
   ```
   ```powershell
   git push -u origin main
   ```
   Beim ersten Mal öffnet sich ein Browserfenster zur GitHub-Anmeldung
   (Git Credential Manager, ist bei Git für Windows dabei).
4. **iTunes und iCloud für Windows** von apple.com installieren. Sideloadly
   empfiehlt die Versionen *direkt von Apple*, nicht die aus dem Microsoft
   Store.
5. **Sideloadly** von <https://sideloadly.io> installieren.
6. Auf dem iPhone/iPad den **Entwicklermodus** einschalten:
   *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus* (danach
   Neustart). Falls der Punkt fehlt: Er erscheint nach dem ersten
   Installationsversuch mit Sideloadly.

**App bauen (dauert etwa 10–15 Minuten)**

7. Auf GitHub im Repository den Reiter **Actions** öffnen →
   links **iOS-App bauen (unsigniert)** → **Run workflow** → **Run workflow**.
8. Warten, bis der Lauf einen grünen Haken hat. Dann den Lauf anklicken und
   unten unter **Artifacts** die Datei **Klavier-Trainer-ipa** herunterladen
   und entpacken. Darin liegt `Klavier-Trainer.ipa`.

**Aufs Gerät installieren**

9. iPhone/iPad per USB-Kabel anschließen, entsperren und auf
   **Diesem Computer vertrauen** tippen.
10. Sideloadly starten, oben dein Gerät auswählen, `Klavier-Trainer.ipa` in
    das Fenster ziehen, deine **Apple-ID** eintragen und **Start** klicken.
    Das Passwort gibst du nur in Sideloadly ein, es wird direkt an Apple
    gesendet. Am besten eine Apple-ID mit Zwei-Faktor-Code nutzen, den
    Sideloadly dann abfragt.
11. Auf dem Gerät: *Einstellungen → Allgemein → VPN & Geräteverwaltung* →
    deine Apple-ID antippen → **Vertrauen**.
12. Fertig! Die App „Klavier-Trainer“ liegt auf dem Home-Bildschirm.

**Wichtig zu wissen**

- Mit einer kostenlosen Apple-ID läuft die App **7 Tage**. Danach startet sie
  nicht mehr. Dann einfach Schritte 9–10 wiederholen (dieselbe `.ipa` geht).
  **Deine Stücke und dein Fortschritt bleiben erhalten**, solange du die App
  nicht löschst.
- Bequemer: In Sideloadly unter *Advanced Options* die automatische
  Erneuerung (Auto-Refresh) einschalten. Dann erneuert Sideloadly die App im
  Hintergrund, wenn PC und Gerät im selben WLAN sind.
- Höchstens **3 selbst installierte Apps** gleichzeitig pro Gerät.
- Die heruntergeladene `.ipa` bleibt auf GitHub 14 Tage abrufbar. Speichere
  sie dir lokal, dann brauchst du für das Erneuern keinen neuen Build.
- GitHub schenkt privaten Repositorys monatlich Gratis-Minuten. Mac-Minuten
  zählen dabei zehnfach, es reicht trotzdem für viele Builds pro Monat. Neu
  bauen musst du nur, wenn sich der Code ändert. Alternative: Der Workflow
  **ios-unsigniert** in [`codemagic.yaml`](codemagic.yaml) macht dasselbe bei
  Codemagic (500 Gratis-Minuten pro Monat).
- **Nach Code-Änderungen:** im Projektordner `git add -A`,
  `git commit -m "Beschreibung"`, `git push`, dann Schritt 7–10.

### Weg A: mit einem Mac (kostenlos)

Du brauchst einen Mac (eigener, geliehener oder ein Mac-Mietdienst), Xcode aus
dem App Store und eine normale Apple-ID. Ein bezahltes Entwicklerkonto ist
nicht nötig.

1. Projektordner auf den Mac kopieren (USB-Stick, Cloud oder Git).
2. Flutter installieren: <https://docs.flutter.dev/get-started/install/macos>,
   dann im Terminal `flutter doctor` ausführen und den Hinweisen folgen
   (Xcode, CocoaPods).
3. Im Projektordner:
   ```bash
   flutter pub get
   cd ios && pod install && cd ..
   open ios/Runner.xcworkspace
   ```
4. In Xcode: links **Runner** wählen → Reiter **Signing & Capabilities** →
   bei **Team** deine Apple-ID hinzufügen und auswählen. Falls die Bundle-ID
   `de.klaviertrainer.klavierTrainer` schon vergeben ist, hänge etwas Eigenes an.
5. iPhone per Kabel anschließen und entsperren. Auf dem iPhone den
   **Entwicklermodus** aktivieren (*Einstellungen → Datenschutz & Sicherheit →
   Entwicklermodus*, danach Neustart).
6. Am Mac:
   ```bash
   flutter run --release
   ```
7. Beim ersten Start auf dem iPhone: *Einstellungen → Allgemein →
   VPN & Geräteverwaltung* → deinem Entwicklerzertifikat vertrauen.

> Mit einer kostenlosen Apple-ID läuft die App **7 Tage**. Danach einfach
> erneut `flutter run --release` ausführen. Deine Bibliothek bleibt erhalten.

### Weg B: ohne Mac über Codemagic (Cloud-Build)

Dafür brauchst du ein **Apple-Developer-Konto (99 €/Jahr)**. Die App kommt dann
über TestFlight aufs iPhone und läuft 90 Tage pro Build.

1. Projekt in ein privates Git-Repository legen (z. B. GitHub).
2. In App Store Connect eine App mit der Bundle-ID
   `de.klaviertrainer.klavierTrainer` anlegen und einen **API-Schlüssel**
   erstellen (*Benutzer und Zugriff → Integrationen*).
3. Bei <https://codemagic.io> anmelden, das Repository verbinden und unter
   *Teams → Integrations* den API-Schlüssel mit dem Namen `KLAVIER_ASC_KEY`
   hinterlegen.
4. Den Workflow **iOS → TestFlight** aus der mitgelieferten
   [`codemagic.yaml`](codemagic.yaml) starten.
5. Auf dem iPhone die App **TestFlight** installieren und den Build dort
   installieren.

### Android (zusätzlich, optional)

Für Android braucht es das Android-SDK (z. B. über Android Studio). Danach am
PC:

```powershell
flutter build apk --release
```

Die Datei `build\app\outputs\flutter-apk\app-release.apk` aufs Handy kopieren
und installieren (Installation aus unbekannten Quellen erlauben).

---

## Noten aufs Handy bringen und importieren

- **iPhone:** Die MusicXML- oder MIDI-Dateien in der App **Dateien** ablegen,
  z. B. per AirDrop, iCloud Drive oder als E-Mail-Anhang („In Dateien sichern“).
- In der App: **Noten importieren** → Datei(en) wählen. Die App legt eine
  Kopie im privaten App-Ordner ab, deine Originaldatei bleibt unverändert.
- Tipp: Die meisten Notenverlage und Programme (MuseScore, Sibelius, Finale,
  Dorico) können MusicXML exportieren. MusicXML liefert ein schöneres
  Notenblatt als MIDI, weil MIDI keine Notenschrift enthält.

## Bedienung

1. Stück in der Bibliothek antippen.
2. Oben rechts zwischen **Klavier-Animation** (🎹) und **Notenblatt** (♫)
   umschalten. Die Wahl wird gespeichert.
3. Oben einstellen: **Warten/Mitlaufen**, **Links/Beide/Rechts**, optional
   **Schleife** (Takte wählen) und die **Tempostufe**.
4. **Start** antippen. Beim ersten Mal fragt iOS nach dem Mikrofon. Das Handy
   am besten auf das Notenpult oder nahe ans Klavier legen. Tipp: Im
   Querformat werden die Balken breiter.
5. Spielen.
   - **Warten:** Die Balken laufen bis zur Tastatur und bleiben stehen, bis
     du die leuchtenden Tasten richtig gespielt hast.
   - **Mitlaufen:** Nach einem Takt Einzählzeit fallen die Balken im
     eingestellten Tempo. Spiele, wenn sie die Tastatur berühren.
6. **Stopp** beendet den Durchgang vorzeitig, am Ende des Stücks oder der
   Schleife erscheint automatisch die Auswertung.

Einstellungen (Zahnrad): Erkennungsmethode, Akkord-Schwelle, Tempostufen,
Schwelle für die nächste Tempostufe, Klaviatur ein/aus, Notengröße.

---

## Technik

```
lib/
├── core/
│   ├── models/score.dart                  Notenmodell (Noten, Schritte, Takte, Hände)
│   ├── import/                            MusicXML-, MXL- und MIDI-Parser, MIDI→MusicXML
│   ├── recognition/
│   │   ├── detection.dart                 Gemeinsame Schnittstelle aller Erkenner
│   │   ├── fft_chord_analyzer.dart        FFT/Chroma mit Obertonunterdrückung
│   │   ├── basic_pitch_postprocessor.dart Auswertung der Basic-Pitch-Ausgaben
│   │   ├── mic_detectors.dart             Live-Erkenner (Mikrofon → Frames)
│   │   └── audio_input.dart               PCM-Stream, Ringpuffer, Berechtigung
│   └── following/
│       ├── note_matcher.dart              Vergleich erwartet ↔ erkannt (80-%-Regel)
│       ├── score_follower.dart            Warten/Mitlaufen, Hände, Schleifen, Tempostufen
│       ├── tempo_tracker.dart             BPM-Messung
│       └── practice_result.dart           Auswertung, Farben
├── features/
│   ├── library/                           Bibliothek (Repository, Provider, Bildschirm)
│   ├── practice/                          Übungsbildschirm, Klavier-Animation (falling_notes_view.dart),
│   │                                      Notenblatt-WebView, Klaviatur, Auswertung
│   └── settings/                          Einstellungen
└── main.dart
assets/osmd/sheet.html                     Brücke Flutter ↔ OpenSheetMusicDisplay
```

- **Architektur:** Riverpod 3. Die Kernlogik (`core/`) ist reines Dart ohne
  Flutter, Audio oder Uhr. Dadurch ist sie vollständig testbar.
- **Latenz:** Rohes 16-Bit-PCM mit 22 050 Hz in kleinen Blöcken (~23 ms).
  Automatische Verstärkung, Echo- und Rauschunterdrückung sind aus, weil sie
  Musik verfälschen. FFT-Analyse alle 512 Samples. Basic Pitch läuft in einem
  eigenen Isolate alle ~93 ms. Ist das Modell noch beschäftigt, wird ein
  Durchlauf übersprungen statt sich aufzustauen. Die Verzögerung des Modells
  wird im Mitlauf-Modus herausgerechnet.
- **Mikrofonberechtigung:** iOS `NSMicrophoneUsageDescription` in
  `ios/Runner/Info.plist` und `PERMISSION_MICROPHONE=1` in `ios/Podfile`.
  Android `RECORD_AUDIO` im Manifest. Bei dauerhafter Ablehnung bietet die App
  an, die Systemeinstellungen zu öffnen.
- **Daten:** `library.json`, `settings.json` und `scores/` im privaten
  Dokumentenordner der App.

## Bekannte Grenzen

- **Basic Pitch** ist genauer, reagiert aber ~0,2 s verzögert. Für sehr
  schnelle Passagen im Warte-Modus ist **FFT/Chroma** oft angenehmer.
- **FFT/Chroma** vergleicht Tonklassen (c = C = c'), Oktavfehler bleiben also
  unbemerkt. Unterhalb von etwa C2 liegen Halbtöne enger als die
  Frequenzauflösung.
- **Wiederholungszeichen** (Da capo, Volta) werden nicht aufgelöst: Das Stück
  wird so geübt, wie es gedruckt ist.
- **MIDI-Import:** Quantisierung auf Sechzehntel (Triolen werden gerundet),
  alle Vorzeichen als Kreuz.
- **Getestet:** Die gesamte Logik ist automatisch getestet, und das Notenblatt
  wurde im Browser geprüft. Auf einem echten iPhone mit echtem Klavier
  wurde die App noch nicht ausprobiert, weil das unter Windows nicht möglich
  ist. Die Erkennungsschwellen (`relativeSchwelle`, `notenSchwelle` usw.)
  müssen dann eventuell an Raum und Instrument angepasst werden.
- **MIDI-Keyboard** (USB/Bluetooth) ist für eine spätere Version vorgesehen.
  Es kann als weiterer `NoteDetector` angebunden werden.

## Lizenzen

Siehe [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md): OpenSheetMusicDisplay
(BSD-3) und Basic Pitch (Apache 2.0).
