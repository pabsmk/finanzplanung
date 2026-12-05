import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../data/db/datenbank.dart';

/// Umgebungsvariable, die einen anderen Datenordner erzwingt – etwa um die App
/// mit Beispieldaten auszuprobieren, ohne die eigenen Daten anzufassen. Sie
/// geht dem in den Einstellungen gewählten Ordner vor.
const datenordnerVariable = 'FINANZPLANUNG_DATEN';

/// Name der Datenbankdatei im Datenordner.
const datenbankdatei = 'finanzplanung.sqlite';

/// Datei im Standardordner, die sich den gewählten Datenordner merkt. Sie
/// liegt neben und nicht in der Datenbank, weil sie sagt, wo diese zu finden ist.
const merkdatei = 'speicherort.txt';

/// Wodurch der Datenordner festgelegt ist.
enum Speicherortquelle {
  /// Der Anwendungsdaten-Ordner des Benutzers.
  standard,

  /// In den Einstellungen gewählt.
  gewaehlt,

  /// Durch [datenordnerVariable] vorgegeben; in der App nicht änderbar.
  umgebung,
}

/// Der Ordner, in dem die Datenbank liegt.
class Speicherort {
  const Speicherort({required this.ordner, required this.quelle, this.fehlt = false});

  final String ordner;
  final Speicherortquelle quelle;

  /// Im gewählten Ordner liegt keine Datenbank – etwa weil das Laufwerk oder
  /// der Cloud-Ordner nicht verbunden ist. Die App legt dann nicht von selbst
  /// eine neue, leere Datenbank an.
  final bool fehlt;
}

/// Was die App in einem Ordner vorfindet, der Datenordner werden soll.
enum Zielzustand {
  /// Der Ordner ist schon der Datenordner.
  aktuell,

  /// Im Ordner liegt noch keine Datenbank.
  leer,

  /// Im Ordner liegt schon eine Datenbank der App.
  vorhanden,

  /// [datenbankdatei] im Ordner ist keine Datenbank der App.
  fremd,

  /// Die Datenbank im Ordner stammt von einer neueren Version der App.
  zuNeu,

  /// In den Ordner lässt sich nicht schreiben.
  gesperrt,
}

/// Ergebnis von [Speicherortdienst.pruefe].
class Zielordner {
  const Zielordner({required this.ordner, required this.zustand, this.geaendert});

  final String ordner;
  final Zielzustand zustand;

  /// Wann die vorhandene Datenbank zuletzt geändert wurde.
  final DateTime? geaendert;
}

/// Wie der Datenordner gewechselt wird.
enum Umzugsart {
  /// Die jetzigen Daten in den leeren Ordner kopieren.
  kopieren,

  /// Mit der Datenbank weiterarbeiten, die schon im Ordner liegt.
  verwenden,

  /// Die Datenbank im Ordner beiseitelegen und die jetzigen Daten hineinkopieren.
  ersetzen,
}

/// Kennt den Datenordner der App, merkt sich einen gewählten Ordner und zieht
/// die Datenbank dorthin um. Die bisherigen Dateien bleiben dabei immer liegen.
class Speicherortdienst {
  Speicherortdienst({
    Future<String> Function()? standardordner,
    Map<String, String>? umgebung,
    DateTime Function()? uhr,
  })  : _standardordner = standardordner ?? _anwendungsdaten,
        _umgebung = umgebung ?? Platform.environment,
        _uhr = uhr ?? DateTime.now;

  final Future<String> Function() _standardordner;
  final Map<String, String> _umgebung;
  final DateTime Function() _uhr;

  static Future<String> _anwendungsdaten() async => (await getApplicationSupportDirectory()).path;

  static final _archivmuster = RegExp(r'^finanzplanung-archiv-.*\.sqlite$');

  /// Begleitdateien, die SQLite neben einer geöffneten Datenbank anlegt.
  static const _begleiter = ['-journal', '-wal', '-shm'];

  static String _in(String ordner, String name) {
    final trenner = Platform.pathSeparator;
    final offen = ordner.endsWith(trenner) || ordner.endsWith('/');
    return offen ? '$ordner$name' : '$ordner$trenner$name';
  }

  /// Vergleichbare Schreibweise eines Ordners.
  static String _normal(String ordner) {
    final trenner = Platform.pathSeparator;
    var pfad = Directory(ordner).absolute.path.replaceAll('/', trenner);
    while (pfad.length > 3 && pfad.endsWith(trenner)) {
      pfad = pfad.substring(0, pfad.length - 1);
    }
    return Platform.isWindows ? pfad.toLowerCase() : pfad;
  }

  /// Der Datenordner: die Umgebungsvariable geht vor, dann der gemerkte
  /// Ordner, sonst der Standardordner.
  Future<Speicherort> aktuell() async {
    final vorgabe = _umgebung[datenordnerVariable]?.trim() ?? '';
    if (vorgabe.isNotEmpty) {
      return Speicherort(ordner: vorgabe, quelle: Speicherortquelle.umgebung);
    }
    final standard = await _standardordner();
    final gemerkt = _gemerkt(standard);
    if (gemerkt == null || _normal(gemerkt) == _normal(standard)) {
      return Speicherort(ordner: standard, quelle: Speicherortquelle.standard);
    }
    return Speicherort(
      ordner: gemerkt,
      quelle: Speicherortquelle.gewaehlt,
      fehlt: !File(_in(gemerkt, datenbankdatei)).existsSync(),
    );
  }

  String? _gemerkt(String standard) {
    try {
      final datei = File(_in(standard, merkdatei));
      if (!datei.existsSync()) return null;
      final ordner = datei.readAsStringSync().trim();
      return ordner.isEmpty ? null : ordner;
    } on FileSystemException {
      return null;
    }
  }

  /// Merkt sich [ordner] als Datenordner; `null` oder der Standardordner
  /// stellen den Standard wieder her. Dateien werden dabei nicht bewegt.
  Future<void> merke(String? ordner) async {
    final standard = await _standardordner();
    final datei = File(_in(standard, merkdatei));
    if (ordner == null || _normal(ordner) == _normal(standard)) {
      if (datei.existsSync()) datei.deleteSync();
      return;
    }
    Directory(standard).createSync(recursive: true);
    datei.writeAsStringSync(Directory(ordner).absolute.path, flush: true);
  }

  /// Der Standardordner, in den „Standardordner verwenden“ zurückführt.
  Future<String> standardordner() => _standardordner();

  /// Die Kopien aus dem Jahresabschluss im Datenordner.
  Future<int> archivanzahl() async => _archive((await aktuell()).ordner).length;

  List<File> _archive(String ordner) {
    final verzeichnis = Directory(ordner);
    if (!verzeichnis.existsSync()) return const [];
    return [
      for (final eintrag in verzeichnis.listSync())
        if (eintrag is File && _archivmuster.hasMatch(eintrag.uri.pathSegments.last)) eintrag,
    ];
  }

  /// Sieht nach, was in [ordner] liegt und ob er Datenordner werden kann.
  Future<Zielordner> pruefe(String ordner) async {
    Zielordner ergebnis(Zielzustand zustand, [DateTime? geaendert]) =>
        Zielordner(ordner: ordner, zustand: zustand, geaendert: geaendert);

    final jetzt = await aktuell();
    if (!jetzt.fehlt && _normal(ordner) == _normal(jetzt.ordner)) {
      return ergebnis(Zielzustand.aktuell);
    }
    if (!_beschreibbar(ordner)) return ergebnis(Zielzustand.gesperrt);

    final datei = File(_in(ordner, datenbankdatei));
    if (!datei.existsSync() || datei.lengthSync() == 0) return ergebnis(Zielzustand.leer);
    final version = _schemaversion(datei);
    if (version == null || version == 0) return ergebnis(Zielzustand.fremd);
    if (version > AppDatenbank.schema) return ergebnis(Zielzustand.zuNeu);
    return ergebnis(Zielzustand.vorhanden, datei.lastModifiedSync());
  }

  bool _beschreibbar(String ordner) {
    try {
      Directory(ordner).createSync(recursive: true);
      final probe = File(_in(ordner, '.finanzplanung-schreibtest'));
      probe.writeAsStringSync('');
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Liest die Schemaversion (`PRAGMA user_version`) aus dem Dateikopf, ohne
  /// die Datenbank zu öffnen; `null`, wenn die Datei keine SQLite-Datenbank ist.
  int? _schemaversion(File datei) {
    try {
      final zugriff = datei.openSync();
      try {
        final kopf = zugriff.readSync(100);
        const kennung = 'SQLite format 3';
        if (kopf.length < 100 || String.fromCharCodes(kopf.take(kennung.length)) != kennung) {
          return null;
        }
        return kopf[60] << 24 | kopf[61] << 16 | kopf[62] << 8 | kopf[63];
      } finally {
        zugriff.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  /// Name, unter dem [Umzugsart.ersetzen] die vorhandene Datenbank in
  /// [ordner] beiseitelegt.
  String ersetztName(String ordner) {
    final heute = _uhr();
    String zwei(int n) => n.toString().padLeft(2, '0');
    final stamm = 'finanzplanung-ersetzt-${heute.year}-${zwei(heute.month)}-${zwei(heute.day)}';
    var name = '$stamm.sqlite';
    for (var nr = 2; File(_in(ordner, name)).existsSync(); nr++) {
      name = '$stamm-$nr.sqlite';
    }
    return name;
  }

  /// Macht [ziel] zum Datenordner. Außer bei [Umzugsart.verwenden] entsteht
  /// dort eine vollständige Kopie von [db] samt den Jahresarchiven. Am alten
  /// Ort wird nichts gelöscht; danach muss die App die Datenbank neu öffnen.
  Future<void> umziehen(AppDatenbank db, String ziel, Umzugsart art) async {
    if (art != Umzugsart.verwenden) {
      final bisher = await aktuell();
      Directory(ziel).createSync(recursive: true);
      final zieldatei = File(_in(ziel, datenbankdatei));
      if (zieldatei.existsSync() && zieldatei.lengthSync() > 0) {
        if (art != Umzugsart.ersetzen) {
          throw StateError('Im Ordner $ziel liegt schon eine Datenbank.');
        }
        final ersatz = _in(ziel, ersetztName(ziel));
        for (final endung in _begleiter) {
          final begleiter = File('${zieldatei.path}$endung');
          if (begleiter.existsSync()) begleiter.renameSync('$ersatz$endung');
        }
        zieldatei.renameSync(ersatz);
      }
      await db.customStatement("VACUUM INTO '${zieldatei.path.replaceAll("'", "''")}'");
      for (final archiv in _archive(bisher.ordner)) {
        final kopie = File(_in(ziel, archiv.uri.pathSegments.last));
        if (!kopie.existsSync()) archiv.copySync(kopie.path);
      }
    }
    await merke(ziel);
  }
}
