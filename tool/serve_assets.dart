// Kleiner statischer Webserver für Entwicklungstests der Notenblatt-Seite
// (assets/osmd/sheet.html) im normalen Browser.
//
// Aufruf: dart run tool/serve_assets.dart [port]
// Danach im Browser öffnen: http://localhost:8765/sheet.html

import 'dart:io';

Future<void> main(List<String> args) async {
  final port = args.isNotEmpty ? int.parse(args.first) : 8765;
  final wurzel = Directory('assets/osmd').absolute;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('Server läuft: http://localhost:$port/sheet.html');
  await for (final req in server) {
    final pfad = req.uri.path == '/' ? '/sheet.html' : req.uri.path;
    final datei = File('${wurzel.path}${Uri.decodeComponent(pfad)}');
    // Nur Dateien innerhalb des Asset-Ordners ausliefern.
    if (!datei.absolute.path.startsWith(wurzel.path) || !await datei.exists()) {
      req.response.statusCode = 404;
      await req.response.close();
      continue;
    }
    final typ = switch (datei.path.split('.').last) {
      'html' => 'text/html; charset=utf-8',
      'js' => 'application/javascript; charset=utf-8',
      'xml' || 'musicxml' => 'application/xml; charset=utf-8',
      _ => 'application/octet-stream',
    };
    req.response.headers.set('Content-Type', typ);
    await req.response.addStream(datei.openRead());
    await req.response.close();
  }
}
