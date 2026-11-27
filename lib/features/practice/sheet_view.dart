// Notenblatt-Anzeige: OpenSheetMusicDisplay in einer WebView.
//
// Die HTML-Seite (assets/osmd/sheet.html) und OSMD selbst sind in der App
// gebündelt, es wird also nichts aus dem Internet geladen.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/models/score.dart';
import 'practice_controller.dart';

class SheetView extends StatefulWidget {
  final Score score;
  final Stream<SheetBefehl> befehle;
  final double zoom;

  const SheetView({super.key, required this.score, required this.befehle, this.zoom = 1.0});

  @override
  State<SheetView> createState() => _SheetViewState();
}

class _SheetViewState extends State<SheetView> {
  late final WebViewController _controller;
  StreamSubscription<SheetBefehl>? _sub;
  bool _geladen = false;
  String? _fehler;

  /// Befehle, die vor dem Laden ankommen, werden gesammelt.
  final List<SheetBefehl> _warteschlange = [];

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..addJavaScriptChannel('KlavierBridge', onMessageReceived: _nachricht)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) => _ladeNoten(),
        // Keine Navigation weg von der lokalen Seite zulassen.
        onNavigationRequest: (r) =>
            r.url.startsWith('file:') || r.url.startsWith('about:') || r.url.contains('flutter_assets')
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
      ))
      ..loadFlutterAsset('assets/osmd/sheet.html');
    _sub = widget.befehle.listen(_ausfuehren);
  }

  @override
  void didUpdateWidget(SheetView alt) {
    super.didUpdateWidget(alt);
    if (alt.zoom != widget.zoom && _geladen) {
      _controller.runJavaScript('klavier.zoom(${widget.zoom});');
    }
    if (!identical(alt.score, widget.score)) {
      _geladen = false;
      _ladeNoten();
    }
  }

  void _ladeNoten() {
    final xml = jsonEncode(widget.score.musicXml);
    _controller.runJavaScript('klavier.laden($xml, ${widget.zoom});');
  }

  void _nachricht(JavaScriptMessage m) {
    final Map<String, dynamic> daten;
    try {
      daten = jsonDecode(m.message) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (daten['typ']) {
      case 'geladen':
        setState(() {
          _geladen = true;
          _fehler = null;
        });
        // Cursor auf den ersten Schritt setzen und gesammelte Befehle abarbeiten.
        if (widget.score.steps.isNotEmpty) {
          _ausfuehren(CursorBefehl(widget.score.steps.first.beat));
        }
        for (final b in _warteschlange) {
          _ausfuehren(b);
        }
        _warteschlange.clear();
      case 'fehler':
        setState(() => _fehler = daten['text'] as String?);
    }
  }

  void _ausfuehren(SheetBefehl b) {
    if (!_geladen) {
      _warteschlange.add(b);
      return;
    }
    final js = switch (b) {
      CursorBefehl(:final beat) => 'klavier.cursorAufBeat($beat, true);',
      FarbBefehl(:final beat, :final farben) => 'klavier.faerbeBeiBeat($beat, ${jsonEncode(farben)});',
      FarbenZuruecksetzenBefehl() => 'klavier.farbenZuruecksetzen();',
    };
    _controller.runJavaScript(js);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (!_geladen && _fehler == null) const Center(child: CircularProgressIndicator()),
        if (_fehler != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Das Notenblatt konnte nicht angezeigt werden.\n$_fehler',
                  textAlign: TextAlign.center),
            ),
          ),
      ],
    );
  }
}
