import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../data/db/datenbank.dart';
import 'datendateien.dart';

/// Umgebungsvariable, die einen anderen Datenordner erzwingt – etwa um die App
/// mit Beispieldaten auszuprobieren, ohne die eigenen Daten anzufassen. Sie
/// geht dem in den Einstellungen gewählten Ordner vor.
const datenordnerVariable = 'FINANZPLANUNG_DATEN';

/// Name der Datenbankdatei im Datenordner.
const datenbankdatei = Datendateien.datenbank;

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
  const Speicherort({
    required this.ordner,
    required this.quelle,
    this.fehlt = false,
    this.sicherungen = false,
    this.stand,
  });

  final String ordner;
  final Speicherortquelle quelle;

  /// Im Ordner liegt keine Datenbank, und die App legt dort nicht von selbst
  /// eine neue, leere an: im gewählten Ordner nie – etwa weil das Laufwerk
  /// oder der Cloud-Ordner nicht verbunden ist –, sonst nur dann nicht, wenn
  /// dort [sicherungen] liegen.
  final bool fehlt;

  /// Die Datenbank fehlt, aber im Ordner liegen Dateien, aus denen sich ein
  /// Stand zurückholen lässt – Sicherungen, Stände vor einer Wiederherstellung
  /// oder Kopien vor Updates. Dann ist die Datei wohl verschoben oder gelöscht.
  final bool sicherungen;

  /// Stand des Schemas, wie er im Kopf der Datenbankdatei steht; `null`, wenn
  /// es die Datei nicht gibt, sie leer ist oder keine SQLite-Datenbank.
  final int? stand;

  /// Die Datenbank stammt aus einer neueren Version der App. Öffnete diese
  /// Version sie, setzte sie den Stand zurück, ohne den Aufbau zu kennen.
  bool get zuNeu => (stand ?? 0) > AppDatenbank.schema;

  /// Die Datenbank ist älter als die App und wird beim Öffnen umgestellt.
  bool get wirdUmgestellt => (stand ?? 0) > 0 && stand! < AppDatenbank.schema;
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
  late final _dateien = Datendateien(uhr: _uhr);

  static Future<String> _anwendungsdaten() async => (await getApplicationSupportDirectory()).path;

  /// Was beim Wechsel des Datenordners mit der Datenbank umzieht – sonst lägen
  /// die früheren Stände unsichtbar am alten Ort.
  static const ziehtMit = [
    Dateiart.jahresarchiv,
    Dateiart.jahresende,
    Dateiart.sicherung,
    Dateiart.vorUpdate,
    Dateiart.vorWiederherstellung,
  ];

  /// Woraus sich ein verlorener Stand zurückholen lässt. Liegt davon etwas im
  /// Ordner, fehlt die Datenbank dort nicht zum ersten Mal.
  static const _zurueckholbar = {
    Dateiart.sicherung,
    Dateiart.vorWiederherstellung,
    Dateiart.vorUpdate,
  };

  /// Pfad der Datei [name] in [ordner].
  static String pfad(String ordner, String name) {
    final trenner = Platform.pathSeparator;
    final offen = ordner.endsWith(trenner) || ordner.endsWith('/');
    return offen ? '$ordner$name' : '$ordner$trenner$name';
  }

  /// Vergleichbare Schreibweise eines Ordners: Zwei Angaben, die denselben
  /// Ordner meinen, ergeben denselben Text.
  static String normal(String ordner) {
    final trenner = Platform.pathSeparator;
    var pfad = Directory(ordner).absolute.path.replaceAll('/', trenner);
    while (pfad.length > 3 && pfad.endsWith(trenner)) {
      pfad = pfad.substring(0, pfad.length - 1);
    }
    return Platform.isWindows ? pfad.toLowerCase() : pfad;
  }

  /// Der Ordner aus [datenordnerVariable]; leer, wenn sie nicht gesetzt ist.
  String get _vorgabe => _umgebung[datenordnerVariable]?.trim() ?? '';

  /// Ob der Datenordner über [datenordnerVariable] fest vorgegeben ist
  /// ([Speicherortquelle.umgebung]) – ohne dafür auf die Platte zu sehen.
  bool get festVorgegeben => _vorgabe.isNotEmpty;

  /// Der Datenordner: die Umgebungsvariable geht vor, dann der gemerkte
  /// Ordner, sonst der Standardordner.
  ///
  /// Fehlt die Datenbank im Standardordner oder im vorgegebenen Ordner, legt
  /// die App sie beim Öffnen leer an – wie beim ersten Start. Liegen dort aber
  /// Sicherungen, gilt sie als fehlend: Sonst entstünde still eine leere
  /// Datenbank neben den Ständen, die zurückgeholt werden wollen.
  Future<Speicherort> aktuell() async {
    final vorgabe = _vorgabe;
    final standard = vorgabe.isNotEmpty ? null : await _standardordner();
    final gemerkt = standard == null ? null : _gemerkt(standard);
    final (ordner, quelle) = switch ((standard, gemerkt)) {
      (null, _) => (vorgabe, Speicherortquelle.umgebung),
      (final standard?, final gemerkt?) when normal(gemerkt) != normal(standard) =>
        (gemerkt, Speicherortquelle.gewaehlt),
      (final standard?, _) => (standard, Speicherortquelle.standard),
    };
    final ohneDatei = !File(pfad(ordner, datenbankdatei)).existsSync();
    final sicherungen = ohneDatei &&
        _dateien.liste(ordner).any((datei) => _zurueckholbar.contains(datei.art));
    return Speicherort(
      ordner: ordner,
      quelle: quelle,
      fehlt: quelle == Speicherortquelle.gewaehlt ? ohneDatei : sicherungen,
      sicherungen: sicherungen,
      stand: _stand(ordner),
    );
  }

  /// Legt im Datenordner bewusst eine neue, leere Datenbank an, obwohl dort
  /// Sicherungen liegen: eine leere Datei, die die App beim nächsten Öffnen
  /// einrichtet. Eine vorhandene Datei bleibt, wie sie ist.
  Future<void> leereDatenbankAnlegen() async {
    final datei = File(pfad((await aktuell()).ordner, datenbankdatei));
    if (!datei.existsSync()) datei.createSync(recursive: true);
  }

  /// Stand des Schemas der Datenbank in [ordner], ohne sie zu öffnen; `null`,
  /// wenn dort keine liegt.
  static int? _stand(String ordner) => AppDatenbank.standImKopf(pfad(ordner, datenbankdatei));

  String? _gemerkt(String standard) {
    try {
      final datei = File(pfad(standard, merkdatei));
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
    final datei = File(pfad(standard, merkdatei));
    if (ordner == null || normal(ordner) == normal(standard)) {
      if (datei.existsSync()) datei.deleteSync();
      return;
    }
    Directory(standard).createSync(recursive: true);
    datei.writeAsStringSync(Directory(ordner).absolute.path, flush: true);
  }

  /// Der Standardordner, in den „Standardordner verwenden“ zurückführt.
  Future<String> standardordner() => _standardordner();

  /// Die Kopien aus dem Jahresabschluss im Datenordner.
  Future<int> archivanzahl() => anzahl(Dateiart.jahresarchiv);

  /// Die Kopien, die vor Updates entstanden sind, im Datenordner.
  Future<int> kopienanzahl() => anzahl(Dateiart.vorUpdate);

  /// Die Dateien der Art [art] im Datenordner.
  Future<int> anzahl(Dateiart art) async =>
      _dateien.liste((await aktuell()).ordner, art: art).length;

  /// Räumt in [ordner] auf: Von den Kopien vor Updates bleiben die neuesten
  /// und die Dateien aus [behalte]; liegen gebliebene Reste angefangener
  /// Kopien verschwinden (siehe [Datendateien.raeumeAuf]).
  void raeumeAuf(String ordner, {Set<String> behalte = const {}}) =>
      _dateien.raeumeAuf(ordner, geschuetzt: behalte);

  /// Sieht nach, was in [ordner] liegt und ob er Datenordner werden kann.
  Future<Zielordner> pruefe(String ordner) async {
    Zielordner ergebnis(Zielzustand zustand, [DateTime? geaendert]) =>
        Zielordner(ordner: ordner, zustand: zustand, geaendert: geaendert);

    final jetzt = await aktuell();
    if (!jetzt.fehlt && normal(ordner) == normal(jetzt.ordner)) {
      return ergebnis(Zielzustand.aktuell);
    }
    if (!beschreibbar(ordner)) return ergebnis(Zielzustand.gesperrt);

    final datei = File(pfad(ordner, datenbankdatei));
    if (!datei.existsSync() || datei.lengthSync() == 0) return ergebnis(Zielzustand.leer);
    final version = _stand(ordner);
    if (version == null || version == 0) return ergebnis(Zielzustand.fremd);
    if (version > AppDatenbank.schema) return ergebnis(Zielzustand.zuNeu);
    return ergebnis(Zielzustand.vorhanden, datei.lastModifiedSync());
  }

  /// Ob die App in [ordner] Dateien anlegen kann. Einen Ordner, den es noch
  /// nicht gibt, legt die Probe an.
  static bool beschreibbar(String ordner) {
    try {
      Directory(ordner).createSync(recursive: true);
      final probe = File(pfad(ordner, '.finanzplanung-schreibtest'));
      probe.writeAsStringSync('');
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Name, unter dem [Umzugsart.ersetzen] die vorhandene Datenbank in
  /// [ordner] beiseitelegt.
  String ersetztName(String ordner) {
    final heute = _uhr();
    String zwei(int n) => n.toString().padLeft(2, '0');
    final stamm = 'finanzplanung-ersetzt-${heute.year}-${zwei(heute.month)}-${zwei(heute.day)}';
    var name = '$stamm.sqlite';
    for (var nr = 2; File(pfad(ordner, name)).existsSync(); nr++) {
      name = '$stamm-$nr.sqlite';
    }
    return name;
  }

  /// Macht [ziel] zum Datenordner. Außer bei [Umzugsart.verwenden] entsteht
  /// dort eine vollständige Kopie von [db] samt den Dateien aus [ziehtMit] –
  /// Jahresarchiven, Ständen zum Jahresende, Sicherungen, Kopien vor Updates
  /// und Ständen vor einer Wiederherstellung; angefangene Kopien ziehen nicht mit. Am alten Ort
  /// wird nichts gelöscht; danach muss die App die Datenbank neu öffnen.
  Future<void> umziehen(AppDatenbank db, String ziel, Umzugsart art) async {
    if (art != Umzugsart.verwenden) {
      final bisher = await aktuell();
      Directory(ziel).createSync(recursive: true);
      final zieldatei = File(pfad(ziel, datenbankdatei));
      if (zieldatei.existsSync() && zieldatei.lengthSync() > 0) {
        if (art != Umzugsart.ersetzen) {
          throw StateError('Im Ordner $ziel liegt schon eine Datenbank.');
        }
        final ersatz = pfad(ziel, ersetztName(ziel));
        for (final endung in Datendateien.begleiter) {
          final begleiter = File('${zieldatei.path}$endung');
          if (begleiter.existsSync()) begleiter.renameSync('$ersatz$endung');
        }
        zieldatei.renameSync(ersatz);
      }
      // Eine leere Datei macht Platz; sonst ersetzt die Kopie nichts.
      if (zieldatei.existsSync() && zieldatei.lengthSync() == 0) zieldatei.deleteSync();
      await db.schreibeKopie(() => zieldatei.path);
      for (final datei in _dateien.liste(bisher.ordner)) {
        if (!ziehtMit.contains(datei.art)) continue;
        // Was im Ziel schon so heißt, bleibt, wie es ist.
        final kopie = File(pfad(ziel, datei.name));
        if (!kopie.existsSync()) datei.datei.copySync(kopie.path);
      }
    }
    await merke(ziel);
  }
}
