import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/aktualisierung/aktualisierung.dart';
import 'version.dart';

/// Die Suche nach einer neuen Version oder das Herunterladen ist gescheitert;
/// [meldung] ist für den Nutzer geschrieben.
class Aktualisierungsfehler implements Exception {
  const Aktualisierungsfehler(this.meldung);

  final String meldung;

  @override
  String toString() => meldung;
}

/// Das Herunterladen wurde über [Abbruch] beendet.
class Aktualisierungsabbruch implements Exception {
  const Aktualisierungsabbruch();
}

/// Schalter, mit dem ein laufendes Herunterladen endet.
class Abbruch {
  bool gewuenscht = false;
}

/// Fragt bei GitHub nach der neuesten Veröffentlichung, lädt deren
/// Installationsprogramm und startet es. Die App überträgt dabei nichts außer
/// der Anfrage selbst – keine Daten des Nutzers.
class Aktualisierungsdienst {
  Aktualisierungsdienst({
    Uri? abfrage,
    bool Function(Uri adresse)? erlaubt,
    HttpClient Function()? client,
    Future<String> Function()? ablage,
  })  : _abfrage = abfrage ?? githubAbfrage,
        _erlaubt = erlaubt ?? vonGithub,
        _client = client ?? HttpClient.new,
        _ablage = ablage ?? _zwischenablage;

  /// Die neueste Veröffentlichung des Projekts, ohne Entwürfe und Vorabversionen.
  static final githubAbfrage =
      Uri.parse('https://api.github.com/repos/$githubProjekt/releases/latest');

  /// Ob [adresse] ein Anhang einer Veröffentlichung dieses Projekts ist – von
  /// woanders lädt die App kein Installationsprogramm.
  static bool vonGithub(Uri adresse) =>
      adresse.scheme == 'https' &&
      adresse.host == 'github.com' &&
      adresse.path.startsWith('/$githubProjekt/releases/download/');

  static Future<String> _zwischenablage() async =>
      '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}finanzplanung-update';

  static const _wartezeit = Duration(seconds: 20);

  final Uri _abfrage;
  final bool Function(Uri adresse) _erlaubt;
  final HttpClient Function() _client;
  final Future<String> Function() _ablage;

  HttpClient _verbindung() => _client()
    ..connectionTimeout = const Duration(seconds: 10)
    ..userAgent = '$appName/$appVersion';

  /// Die neueste Veröffentlichung; `null`, solange es keine gibt.
  Future<Veroeffentlichung?> neueste() async {
    final client = _verbindung();
    try {
      final anfrage = await client.getUrl(_abfrage);
      anfrage.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final antwort = await anfrage.close().timeout(_wartezeit);
      if (antwort.statusCode == HttpStatus.notFound) {
        await antwort.drain<void>();
        return null;
      }
      if (antwort.statusCode != HttpStatus.ok) {
        await antwort.drain<void>();
        throw Aktualisierungsfehler(
          antwort.statusCode == HttpStatus.forbidden ||
                  antwort.statusCode == HttpStatus.tooManyRequests
              ? 'GitHub nimmt gerade keine weiteren Anfragen an. Bitte versuche es später noch '
                  'einmal.'
              : 'GitHub hat mit dem Fehler ${antwort.statusCode} geantwortet.',
        );
      }
      final json = jsonDecode(await utf8.decodeStream(antwort).timeout(_wartezeit));
      if (json is! Map<String, Object?>) {
        throw const Aktualisierungsfehler('Die Antwort von GitHub ist nicht lesbar.');
      }
      return Veroeffentlichung.ausGithub(json);
    } on Aktualisierungsfehler {
      rethrow;
    } on FormatException {
      throw const Aktualisierungsfehler('Die Antwort von GitHub ist nicht lesbar.');
    } on Exception {
      // Kein Netz, Zeitüberschreitung, abgelehnte Verbindung …
      throw const Aktualisierungsfehler(
        'GitHub ist nicht erreichbar. Bitte prüfe die Internetverbindung.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Lädt das Installationsprogramm in die Zwischenablage und prüft Größe und
  /// Prüfsumme. Erst die geprüfte Datei bekommt ihren endgültigen Namen.
  Future<File> lade(
    Installerdatei datei, {
    void Function(int geladen, int gesamt)? fortschritt,
    Abbruch? abbruch,
  }) async {
    final soll = datei.sha256;
    if (soll == null) {
      throw const Aktualisierungsfehler(
        'Zu dieser Version liegt keine Prüfsumme vor. Bitte lade das Installationsprogramm '
        'im Browser.',
      );
    }
    if (!Installerdatei.namensmuster.hasMatch(datei.name) || !_erlaubt(datei.adresse)) {
      throw const Aktualisierungsfehler(
        'Das Installationsprogramm stammt nicht aus dem Projekt auf GitHub.',
      );
    }
    final ordner = Directory(await _ablage());
    final ziel = File('${ordner.path}${Platform.pathSeparator}${datei.name}');
    final teil = File('${ziel.path}.teil');
    final client = _verbindung();
    IOSink? senke;
    var fertig = false;
    try {
      await ordner.create(recursive: true);
      // Reste früherer Versuche brauchen nur Platz.
      await for (final alt in ordner.list()) {
        if (alt is File) await alt.delete();
      }
      final anfrage = await client.getUrl(datei.adresse);
      final antwort = await anfrage.close().timeout(_wartezeit);
      if (antwort.statusCode != HttpStatus.ok) {
        await antwort.drain<void>();
        throw Aktualisierungsfehler(
          'Das Herunterladen ist mit dem Fehler ${antwort.statusCode} gescheitert.',
        );
      }
      final summe = _Summe();
      final rechner = sha256.startChunkedConversion(summe);
      senke = teil.openWrite();
      var geladen = 0;
      await for (final block in antwort.timeout(_wartezeit)) {
        if (abbruch?.gewuenscht ?? false) throw const Aktualisierungsabbruch();
        geladen += block.length;
        if (geladen > datei.groesse) break;
        rechner.add(block);
        senke.add(block);
        fortschritt?.call(geladen, datei.groesse);
      }
      if (abbruch?.gewuenscht ?? false) throw const Aktualisierungsabbruch();
      rechner.close();
      await senke.flush();
      await senke.close();
      senke = null;
      if (geladen != datei.groesse) {
        throw const Aktualisierungsfehler(
          'Die geladene Datei ist nicht so groß wie angegeben. Bitte versuche es noch einmal.',
        );
      }
      if ('${summe.wert}' != soll.toLowerCase()) {
        throw const Aktualisierungsfehler(
          'Die Prüfsumme der geladenen Datei stimmt nicht – sie wird nicht gestartet.',
        );
      }
      final geprueft = await teil.rename(ziel.path);
      fertig = true;
      return geprueft;
    } on Aktualisierungsfehler {
      rethrow;
    } on Aktualisierungsabbruch {
      rethrow;
    } on Exception {
      throw const Aktualisierungsfehler(
        'Das Herunterladen ist gescheitert. Bitte prüfe die Internetverbindung.',
      );
    } finally {
      client.close(force: true);
      try {
        await senke?.close();
        if (!fertig && await teil.exists()) await teil.delete();
      } on Exception {
        // Ein Rest in der Zwischenablage stört nicht; der nächste Versuch räumt ihn ab.
      }
    }
  }

  /// Startet das geprüfte Installationsprogramm. [still]: ohne Rückfragen über
  /// die vorhandene Installation, danach startet es die App neu.
  Future<void> starte(File installer, {required bool still}) async {
    await Process.start(
      installer.path,
      still ? const ['/SILENT', '/NEUSTART'] : const [],
      mode: ProcessStartMode.detached,
    );
  }
}

class _Summe implements Sink<Digest> {
  late Digest wert;

  @override
  void add(Digest data) => wert = data;

  @override
  void close() {}
}

/// Sucht nach Updates und lädt sie; in Tests durch einen Dienst ohne Netz ersetzt.
final aktualisierungsdienstProvider =
    Provider<Aktualisierungsdienst>((ref) => Aktualisierungsdienst());
