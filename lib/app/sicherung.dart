import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';

import '../data/db/datenbank.dart';
import 'datendateien.dart';
import 'speicherort.dart';

/// Ab diesem Stand kennt die Datenbank Konten. Ältere Sicherungen stehen
/// nach dem Wiederherstellen bei einem einzigen Konto.
const ersterStandMitKonten = 20;

/// Ab diesem Stand kennt die Datenbank erledigte Termine, Wiederholungen und
/// Notizen an eigenen Terminen. Ältere Sicherungen haben nach dem
/// Wiederherstellen nichts davon.
const ersterStandMitErledigtenTerminen = 21;

/// Ab diesem Stand kennt die Datenbank Abgabe und Bescheid je Steuererklärung
/// und Angaben je Steuerjahr. Ältere Sicherungen haben nach dem
/// Wiederherstellen nichts davon.
const ersterStandMitSteuererklaerungen = 22;

/// Ab diesem Stand kennt die Datenbank mehrere Wohnungen und Abrechnungen.
/// Ältere Sicherungen haben nach dem Wiederherstellen eine Wohnung und
/// höchstens eine Abrechnung.
const ersterStandMitWohnungen = 23;

/// Ob sich eine Sicherung mit dieser Version der App zurückholen lässt.
enum Eignung {
  /// Sie hat den Stand dieser Version.
  passend,

  /// Sie stammt aus einer älteren Version; beim Zurückholen stellt die App sie
  /// um.
  aelter,

  /// Sie stammt aus einer neueren Version, deren Aufbau diese nicht kennt.
  zuNeu,

  /// Die Datei ist keine Datenbank der App.
  unlesbar,
}

/// Eine Datei, aus der sich ein früherer Stand zurückholen lässt: eine
/// Sicherung oder eine der anderen Kopien, die die App neben die Datenbank
/// legt.
class Sicherung {
  const Sicherung({
    required this.pfad,
    required this.art,
    required this.zeitpunkt,
    required this.groesse,
    this.stand,
    this.fremd = false,
  });

  final String pfad;
  final Dateiart art;

  /// Wann sie entstanden ist (Ortszeit), so genau ihr Name es sagt – siehe
  /// [mitUhrzeit]. Bei einer Datei, die nicht die App benannt hat ([fremd]),
  /// die Zeit der letzten Änderung.
  final DateTime zeitpunkt;

  /// Größe der Datei in Bytes.
  final int groesse;

  /// Stand des Schemas aus dem Kopf der Datei; `null`, wenn sie keine
  /// SQLite-Datenbank ist.
  final int? stand;

  /// Die Datei trägt keinen Namen, den die App vergibt – etwa eine von Hand
  /// umbenannte Kopie. Sie gilt als Sicherung.
  final bool fremd;

  String get name => Datendateien.nameVon(pfad);

  /// Ob [zeitpunkt] außer dem Tag die Uhrzeit nennt.
  bool get mitUhrzeit =>
      fremd || art == Dateiart.sicherung || art == Dateiart.vorWiederherstellung;

  /// Das abgeschlossene Jahr – nur beim Jahresarchiv.
  int? get jahr => art == Dateiart.jahresarchiv ? zeitpunkt.year : null;

  /// Wie die App die Art nennt, etwa „Sicherung“ oder „Jahresarchiv 2025“.
  String get bezeichnung => switch (art) {
        Dateiart.sicherung => 'Sicherung',
        Dateiart.vorUpdate => 'Vor Update',
        Dateiart.jahresarchiv => 'Jahresarchiv ${zeitpunkt.year}',
        Dateiart.vorWiederherstellung => 'Vor Wiederherstellung',
        Dateiart.ersetzt => 'Beim Umzug ersetzt',
        Dateiart.jahresende => 'Jahresende ${zeitpunkt.year}',
      };

  Eignung get eignung {
    final stand = this.stand ?? 0;
    // Eine SQLite-Datei ohne Stand hat nicht die App angelegt.
    if (stand <= 0) return Eignung.unlesbar;
    if (stand > AppDatenbank.schema) return Eignung.zuNeu;
    return stand < AppDatenbank.schema ? Eignung.aelter : Eignung.passend;
  }
}

/// Was aus der Kopie einer Sicherung in den zweiten Ordner geworden ist.
enum Zweitkopie {
  /// Es ist kein zweiter Ordner gewählt.
  keinOrdner,

  /// Der zweite Ordner ist der Datenordner – eine zweite Kopie dort schützt
  /// vor nichts.
  gleicherOrdner,

  /// Die Sicherung liegt jetzt auch im zweiten Ordner.
  kopiert,

  /// Sie lag dort schon.
  schonDa,

  /// Den Ordner gibt es gerade nicht – etwa weil das Laufwerk nicht
  /// angeschlossen ist.
  nichtErreichbar,

  /// Das Kopieren ist gescheitert.
  gescheitert,

  /// Ein zweiter Ordner ist gewählt, aber der Datenordner ist fest
  /// vorgegeben: Dann benutzt die App den zweiten Ordner nicht.
  ausgesetzt,
}

/// Sichern oder Wiederherstellen ist gescheitert. [meldung] ist für den
/// Nutzer geschrieben.
class Sicherungsfehler implements Exception {
  const Sicherungsfehler(this.meldung);

  final String meldung;

  @override
  String toString() => meldung;
}

/// Pfad in [ordner], unter dem eine Datei der Art [art] vom Zeitpunkt [zeit]
/// entstehen kann: der erste Name, den dort noch nichts trägt.
String _freierPfad(String ordner, Dateiart art, DateTime zeit) {
  for (var nummer = 1;; nummer++) {
    final pfad = Speicherortdienst.pfad(ordner, Datendateien.zeitname(art, zeit, nummer: nummer));
    if (FileSystemEntity.typeSync(pfad) == FileSystemEntityType.notFound) return pfad;
  }
}

/// Entfernt, was SQLite neben die Datei [pfad] gelegt hat, und mit [selbst]
/// auch sie. Was sich nicht löschen lässt, bleibt liegen.
void _loescheBegleiter(String pfad, {bool selbst = false}) {
  for (final endung in [if (selbst) '', ...Datendateien.begleiter]) {
    try {
      final datei = File('$pfad$endung');
      if (datei.existsSync()) datei.deleteSync();
    } on FileSystemException {
      // Bleibt liegen.
    }
  }
}

void _loescheMitBegleitern(String pfad) => _loescheBegleiter(pfad, selbst: true);

/// Der vorbereitete Tausch der Datenbankdatei gegen einen früheren Stand. Die
/// Kopie der Sicherung liegt geprüft und im Stand dieser Version neben der
/// Datenbank; getauscht wird nur noch durch Umbenennen – und das lässt sich
/// vollständig zurücknehmen. Die Datenbank muss dabei geschlossen sein.
class Tausch {
  Tausch({
    required this.hauptdatei,
    required this.teil,
    required this.uhr,
    this.geduld = const Duration(seconds: 3),
  });

  /// Pfad der Datenbankdatei.
  final String hauptdatei;

  /// Pfad der vorbereiteten Kopie, die an ihre Stelle kommt.
  final String teil;

  /// So lange wiederholt der Tausch einen Schritt, der scheitert: Windows gibt
  /// eine eben geschlossene Datei nicht immer sofort frei.
  final Duration geduld;

  /// Nach ihr heißt die Datei, die [tauschen] beiseitelegt.
  final DateTime Function() uhr;

  /// Was [tauschen] beiseitegelegt hat – mit dem Pfad von vorher.
  final _beiseitegelegt = <({String von, String nach})>[];
  String? _beiseite;
  bool _getauscht = false;

  /// Pfad, unter dem die bisherige Datenbank seit [tauschen] liegt; `null`
  /// davor und wenn es keine gab. Nach einem gescheiterten [tauschen] steht
  /// er nur noch da, wenn sich die Datenbank auch nicht mehr zurücklegen ließ.
  String? get beiseite => _beiseite;

  /// Gibt der Datei [von] den Namen [nach]. Tests ersetzen das, um einen
  /// einzelnen Schritt scheitern zu lassen.
  void benenneUm(String von, String nach) => File(von).renameSync(nach);

  /// Legt die bisherige Datenbank samt ihren Begleitdateien unter dem Namen
  /// „vor Wiederherstellung“ beiseite und setzt die vorbereitete Kopie an ihre
  /// Stelle. Gelöscht wird nichts. Scheitert ein Schritt, liegt alles wieder
  /// wie vorher, die Kopie ist verworfen, und der Fehler geht an den Aufrufer.
  /// Lässt sich dabei auch die bisherige Datenbank nicht zurücklegen, bleibt
  /// sie unter [beiseite] liegen, und die Kopie bleibt, wo sie ist.
  ///
  /// Der Tausch geschieht in einem Zug, ohne dass anderes dazwischen läuft:
  /// Solange die Datenbank zu ist, darf sie niemand öffnen.
  void tauschen() {
    if (_getauscht) return;
    final ziel = _freierPfad(
      File(hauptdatei).parent.path,
      Dateiart.vorWiederherstellung,
      uhr(),
    );
    try {
      // Die Begleiter wandern mit: Ein altes Journal neben der neuen Datei
      // spielte SQLite beim Öffnen in sie ein.
      for (final endung in ['', ...Datendateien.begleiter]) {
        final von = '$hauptdatei$endung';
        if (!File(von).existsSync()) continue;
        _wiederhole(() => benenneUm(von, '$ziel$endung'));
        _beiseitegelegt.add((von: von, nach: '$ziel$endung'));
        if (endung.isEmpty) _beiseite = ziel;
      }
      _wiederhole(() => benenneUm(teil, hauptdatei));
    } on FileSystemException {
      _legeZurueck();
      _loescheMitBegleitern(teil);
      rethrow;
    }
    _getauscht = true;
  }

  /// Nimmt [tauschen] zurück: Die zurückgeholte Datei verschwindet – die
  /// Sicherung, aus der sie stammt, bleibt –, und die bisherige Datenbank
  /// liegt samt ihren Begleitdateien wieder an ihrem Platz. Die Datenbank
  /// muss dabei geschlossen sein.
  void zuruecknehmen() {
    if (!_getauscht) return;
    for (final endung in ['', ...Datendateien.begleiter]) {
      final datei = File('$hauptdatei$endung');
      if (datei.existsSync()) _wiederhole(datei.deleteSync);
    }
    _legeZurueck();
    _getauscht = false;
  }

  void _legeZurueck() {
    // Die Datenbank zuerst, wie beim Beiseitelegen: Scheitert es an ihr,
    // bleiben ihre Begleiter bei ihr.
    for (final (:von, :nach) in _beiseitegelegt) {
      _wiederhole(() => benenneUm(nach, von));
    }
    _beiseitegelegt.clear();
    _beiseite = null;
  }

  /// Führt [schritt] aus und versucht es bei einem Fehler bis zum Ende der
  /// [geduld] alle Zehntelsekunde noch einmal.
  void _wiederhole(void Function() schritt) {
    final gewartet = Stopwatch()..start();
    while (true) {
      try {
        return schritt();
      } on FileSystemException {
        if (gewartet.elapsed >= geduld) rethrow;
        sleep(const Duration(milliseconds: 100));
      }
    }
  }
}

/// Legt Sicherungen der Datenbank an, listet auf, was sich zurückholen lässt,
/// hält einen zweiten Ordner auf dem Stand und bereitet das Wiederherstellen
/// vor. Auflisten und Wiederherstellen brauchen keine geöffnete Datenbank –
/// sie müssen auch gehen, wenn sich die Datenbank nicht mehr öffnen lässt.
class Sicherungsdienst {
  Sicherungsdienst({
    required DateTime Function() uhr,
    this.geduld = const Duration(seconds: 3),
  })  : _uhr = uhr,
        _dateien = Datendateien(uhr: uhr);

  final DateTime Function() _uhr;
  final Datendateien _dateien;

  /// Wie lange ein [Tausch] einen gescheiterten Schritt wiederholt.
  final Duration geduld;

  /// So lange wartet die App auf die Antwort, ob es den zweiten Ordner gibt –
  /// Windows braucht bei einem getrennten Netzlaufwerk lange dafür.
  static const erreichbarFrist = Duration(seconds: 10);

  /// So lange darf das Kopieren einer Datei oder das Aufräumen im zweiten
  /// Ordner dauern.
  static const kopierFrist = Duration(minutes: 2);

  /// Warum [pruefeZweitordner] einen Ordner ablehnt.
  static const istDatenordner =
      'Das ist der Datenordner. Wähle für die zweite Kopie einen anderen Ordner.';
  static const nichtBeschreibbar =
      'In diesen Ordner kann die App nicht schreiben. Wähle einen anderen.';

  /// Pfad der Datei, in der [db] liegt; `null` bei einer Datenbank im
  /// Arbeitsspeicher – dann gibt es nichts zu sichern.
  Future<String?> hauptdatei(AppDatenbank db) => db.dateipfad();

  /// Ob SQLite an der Datei von [db] nichts auszusetzen hat. [gruendlich]
  /// dauert bei einer großen Datenbank länger. `false` heißt beschädigt;
  /// lässt sich die Datei nicht prüfen, etwa weil sie gesperrt ist, wirft es
  /// (siehe [AppDatenbank.unbeschaedigt]).
  Future<bool> unbeschaedigt(AppDatenbank db, {bool gruendlich = false}) =>
      db.unbeschaedigt(gruendlich: gruendlich);

  static int _groesse(File datei) {
    try {
      return datei.lengthSync();
    } on FileSystemException {
      return 0;
    }
  }

  static Sicherung _aus(Datendatei datei) => Sicherung(
        pfad: datei.pfad,
        art: datei.art,
        zeitpunkt: datei.zeitpunkt,
        groesse: _groesse(datei.datei),
        stand: AppDatenbank.standImKopf(datei.pfad),
      );

  /// Was sich aus [ordner] zurückholen lässt – Sicherungen, Jahresarchive,
  /// Stände zum Jahresende, Kopien vor Updates und beiseitegelegte
  /// Datenbanken –, das Neueste zuerst.
  /// Ein Ordner, den es nicht gibt, hat nichts.
  Future<List<Sicherung>> liste(String ordner) async =>
      [for (final datei in _dateien.liste(ordner)) _aus(datei)];

  /// Beschreibt die einzelne Datei [pfad], etwa eine von Hand gewählte; `null`,
  /// wenn es sie nicht gibt. Trägt sie keinen Namen der App, gilt sie als
  /// Sicherung vom Zeitpunkt ihrer letzten Änderung.
  Sicherung? beschreibe(String pfad) {
    final datei = File(pfad);
    try {
      if (!datei.existsSync()) return null;
      final erkannt = Datendateien.erkenne(datei);
      if (erkannt != null) return _aus(erkannt);
      return Sicherung(
        pfad: pfad,
        art: Dateiart.sicherung,
        zeitpunkt: datei.lastModifiedSync(),
        groesse: _groesse(datei),
        stand: AppDatenbank.standImKopf(pfad),
        fremd: true,
      );
    } on FileSystemException {
      return null;
    }
  }

  /// Ob in [liste] eine Sicherung von heute steht.
  bool heuteGesichert(List<Sicherung> liste) {
    final heute = _uhr();
    return liste.any((s) =>
        s.art == Dateiart.sicherung &&
        s.zeitpunkt.year == heute.year &&
        s.zeitpunkt.month == heute.month &&
        s.zeitpunkt.day == heute.day);
  }

  /// Legt neben die Datei von [db] eine Sicherung mit Tag und Uhrzeit im Namen
  /// und beschreibt sie; `null` bei einer Datenbank im Arbeitsspeicher.
  /// Scheitert es, bleibt nichts liegen.
  Future<Sicherung?> sichere(AppDatenbank db) async {
    final datei = await hauptdatei(db);
    if (datei == null) return null;
    final ordner = File(datei).parent.path;
    final zeit = _uhr();
    try {
      final kopie = await db.schreibeKopie(() => _freierPfad(ordner, Dateiart.sicherung, zeit));
      return beschreibe(kopie);
    } on Exception catch (fehler) {
      throw Sicherungsfehler('Die Sicherung ließ sich nicht anlegen. ($fehler)');
    }
  }

  /// Legt die Sicherung [s] auch in [zweitordner]. Der Ordner wird dabei nie
  /// angelegt: Fehlt er, ist das Laufwerk nicht da – und ein fremdes mit
  /// demselben Buchstaben bekäme sonst die Kopie. Kein Fehler geht nach außen.
  ///
  /// Alle Zugriffe laufen nebenher und mit Frist, damit ein träges Laufwerk
  /// das Fenster nicht anhält.
  ///
  /// Ohne [ersetzen] gilt eine Datei gleichen Namens dort als schon da, gleich
  /// welcher Größe: Unter dem Namen liegt nie eine halbe Kopie, und eine
  /// abweichende Datei im Datenordner soll die gute im zweiten nicht ersetzen.
  Future<Zweitkopie> kopiere(
    Sicherung s,
    String zweitordner,
    String datenordner, {
    bool ersetzen = true,
  }) async {
    final ordner = zweitordner.trim();
    if (ordner.isEmpty) return Zweitkopie.keinOrdner;
    if (Speicherortdienst.normal(ordner) == Speicherortdienst.normal(datenordner)) {
      return Zweitkopie.gleicherOrdner;
    }
    final ziel = File(Speicherortdienst.pfad(ordner, s.name));
    try {
      if (!await Directory(ordner).exists().timeout(erreichbarFrist)) {
        return Zweitkopie.nichtErreichbar;
      }
    } on Exception {
      return Zweitkopie.nichtErreichbar;
    }
    try {
      if (!ersetzen && await ziel.exists().timeout(erreichbarFrist)) return Zweitkopie.schonDa;
      final quelle = File(s.pfad);
      final groesse = await quelle.length();
      if (await ziel.exists() && await ziel.length() == groesse) return Zweitkopie.schonDa;
      await _kopiere(quelle, ziel, groesse);
      return Zweitkopie.kopiert;
    } on Exception {
      return Zweitkopie.gescheitert;
    }
  }

  /// Kopiert [quelle] ([groesse] Bytes) nach [ziel] – erst unter vorläufigem
  /// Namen, dann umbenannt: Eine angefangene Kopie sähe sonst wie eine fertige
  /// aus. Eine unvollständige Datei gleichen Namens weicht. Scheitert es,
  /// bleibt nichts liegen, und der Fehler geht an den Aufrufer.
  static Future<void> _kopiere(File quelle, File ziel, int groesse) async {
    final teil = File('${ziel.path}.$pid.teil');
    try {
      if (await teil.exists()) await teil.delete();
      await quelle.copy(teil.path).timeout(kopierFrist);
      if (await teil.length() != groesse) {
        throw FileSystemException('Die Kopie ist unvollständig', teil.path);
      }
      await teil.rename(ziel.path);
    } on Exception {
      try {
        if (await teil.exists()) await teil.delete();
      } on Exception {
        // Bleibt liegen, bis das Aufräumen den Rest findet.
      }
      rethrow;
    }
  }

  /// Legt in [ordner] den Stand zum Ende des Vorjahrs ab, wenn er dort noch
  /// fehlt: eine Kopie der ältesten Sicherung des laufenden Jahres. Die erste
  /// Sicherung eines Jahres entsteht beim ersten Start, vor jeder Eingabe – sie
  /// zeigt den Stand zum Jahresende. Ob sie noch daliegt, belegt erst eine
  /// Sicherung aus einem früheren Jahr: Die App räumt die ältesten zuerst weg.
  /// Sicherungen aus der Zukunft zählen nicht. Eine vorhandene Datei bleibt,
  /// wie sie ist.
  ///
  /// Gibt den Stand zum Ende des Vorjahrs zurück – mit [neu], wenn er eben
  /// entstanden ist; `null`, wenn es keinen gibt. Scheitert das Kopieren,
  /// bleibt nichts liegen, und der Fehler geht an den Aufrufer.
  Future<({Sicherung stand, bool neu})?> legeJahresendeAn(String ordner) async {
    final jetzt = _uhr();
    final jahr = jetzt.year - 1;
    final dateien = await liste(ordner);
    final vorhanden = dateien
        .where((s) => s.art == Dateiart.jahresende && s.zeitpunkt.year == jahr)
        .firstOrNull;
    if (vorhanden != null) return (stand: vorhanden, neu: false);
    final sicherungen = [
      for (final s in dateien)
        if (s.art == Dateiart.sicherung && !s.zeitpunkt.isAfter(jetzt)) s,
    ];
    // Die Liste beginnt mit der neuesten.
    final erste = sicherungen.where((s) => s.zeitpunkt.year == jetzt.year).lastOrNull;
    if (erste == null || !sicherungen.any((s) => s.zeitpunkt.year < jetzt.year)) return null;
    for (var nummer = 1;; nummer++) {
      final ziel = Speicherortdienst.pfad(ordner, Datendateien.jahresendname(jahr, nummer: nummer));
      if (FileSystemEntity.typeSync(ziel) != FileSystemEntityType.notFound) continue;
      final quelle = File(erste.pfad);
      await _kopiere(quelle, File(ziel), await quelle.length());
      final neu = beschreibe(ziel);
      if (neu == null) throw FileSystemException('Die Kopie fehlt', ziel);
      return (stand: neu, neu: true);
    }
  }

  /// Räumt in [ordner] auf: Von den Sicherungen bleiben die neuesten [anzahl],
  /// im Datenordner außerdem die letzten Stände vor einer Wiederherstellung;
  /// liegen gebliebene Reste angefangener Kopien verschwinden. [behalte] nennt
  /// Dateien, die in jedem Fall bleiben. Jahresarchive, Stände zum
  /// Jahresende, beim Umzug ersetzte Datenbanken und alles Fremde fasst das
  /// Aufräumen nie an; um die Kopien vor Updates kümmert sich der Start.
  /// [nurSicherungen] gilt für den zweiten Ordner – dort legt die App außer
  /// Sicherungen nur Stände zum Jahresende ab, und die bleiben.
  Future<void> raeumeAuf(
    String ordner, {
    required int anzahl,
    bool nurSicherungen = false,
    Set<String> behalte = const {},
  }) async {
    final behalten = {
      // Eine verdrehte Einstellung löscht nicht die letzte Sicherung.
      Dateiart.sicherung: anzahl < 1 ? 1 : anzahl,
      if (!nurSicherungen)
        Dateiart.vorWiederherstellung: Datendateien.behalten[Dateiart.vorWiederherstellung]!,
    };
    if (!nurSicherungen) {
      _dateien.raeumeAuf(ordner, behalten: behalten, geschuetzt: behalte);
      return;
    }
    try {
      // Auflisten und Löschen warten auf das Laufwerk. Nebenher hält ein
      // träger zweiter Ordner das Fenster nicht an.
      await _raeumeNebenher(ordner, behalten, behalte, _uhr()).timeout(kopierFrist);
    } on Exception {
      // Dann räumt der nächste Lauf auf.
    }
  }

  /// Hier steht nichts als das, was mit auf die Reise geht: Der Auftrag darf
  /// nichts von der App mitnehmen, das sich nicht verschicken lässt.
  static Future<void> _raeumeNebenher(
    String ordner,
    Map<Dateiart, int> behalten,
    Set<String> geschuetzt,
    DateTime jetzt,
  ) =>
      Isolate.run(
        () => Datendateien(uhr: () => jetzt)
            .raeumeAuf(ordner, behalten: behalten, geschuetzt: geschuetzt),
      );

  /// Ob [ordner] zweiter Ordner für die Sicherungen werden kann: `null`, wenn
  /// ja, sonst der Grund – für den Nutzer geschrieben.
  String? pruefeZweitordner(String ordner, String datenordner) {
    if (Speicherortdienst.normal(ordner) == Speicherortdienst.normal(datenordner)) {
      return istDatenordner;
    }
    return Speicherortdienst.beschreibbar(ordner) ? null : nichtBeschreibbar;
  }

  /// Öffnet die Datei [datei] als Datenbank der App – nebenher, wie die App
  /// ihre eigene öffnet, mit der Uhr des Dienstes. Tests ersetzen das, um das
  /// Umstellen zu stören.
  AppDatenbank oeffne(File datei) =>
      AppDatenbank(NativeDatabase.createInBackground(datei), uhr: _uhr);

  /// Bereitet vor, die Datenbankdatei [hauptdatei] durch den Stand aus [s] zu
  /// ersetzen: Die Sicherung wird neben die Datenbank kopiert, auf Schäden
  /// geprüft und – stammt sie aus einer älteren Version – auf den Stand dieser
  /// Version gebracht. [einstellungen] stehen danach in der Kopie; so bleiben
  /// etwa der zweite Ordner und die Zahl der Sicherungen die von heute. An der
  /// Datenbank selbst und an der Sicherung ändert sich hier noch nichts – das
  /// tut erst [Tausch.tauschen].
  ///
  /// Scheitert etwas, bleibt nichts liegen, und es gibt einen
  /// [Sicherungsfehler]. Eine geöffnete Datenbank braucht es dafür nicht.
  Future<Tausch> bereiteVor(
    Sicherung s, {
    required String hauptdatei,
    Map<Einstellung, String> einstellungen = const {},
  }) async {
    switch (s.eignung) {
      case Eignung.zuNeu:
        throw const Sicherungsfehler(
          'Diese Sicherung stammt aus einer neueren Version der App und lässt sich mit '
          'dieser Version nicht wiederherstellen.',
        );
      case Eignung.unlesbar:
        throw const Sicherungsfehler('Die Datei ist keine Datenbank der App.');
      case Eignung.passend || Eignung.aelter:
        break;
    }
    if (Speicherortdienst.normal(s.pfad) == Speicherortdienst.normal(hauptdatei)) {
      throw const Sicherungsfehler('Das ist die Datenbank, mit der die App gerade arbeitet.');
    }
    final teil = '$hauptdatei.$pid.teil';
    try {
      _loescheMitBegleitern(teil);
      // Ein Journal neben der Sicherung gehört zu ihrem Stand; ohne es wäre
      // die Kopie unvollständig.
      for (final endung in ['', ...Datendateien.begleiter]) {
        final quelle = File('${s.pfad}$endung');
        if (endung.isNotEmpty && !await quelle.exists()) continue;
        await quelle.copy('$teil$endung').timeout(kopierFrist);
      }
      if (File(teil).lengthSync() != File(s.pfad).lengthSync() ||
          AppDatenbank.standImKopf(teil) != s.stand) {
        throw const Sicherungsfehler('Die Sicherung ließ sich nicht vollständig lesen.');
      }
      if (!await kopieHeil(teil)) {
        throw const Sicherungsfehler(
          'Die Sicherung ist beschädigt und wird nicht wiederhergestellt. Wähle einen '
          'anderen Stand.',
        );
      }
      await _bringeAufStand(teil, einstellungen);
      // Sauber geschlossen braucht die Kopie keine Begleiter mehr.
      _loescheBegleiter(teil);
      return Tausch(hauptdatei: hauptdatei, teil: teil, uhr: _uhr, geduld: geduld);
    } on Sicherungsfehler {
      _loescheMitBegleitern(teil);
      rethrow;
    } on Exception catch (fehler) {
      _loescheMitBegleitern(teil);
      throw Sicherungsfehler('Die Sicherung ließ sich nicht lesen. ($fehler)');
    }
  }

  /// Ob SQLite an der Datei [pfad] nichts auszusetzen hat – geprüft, ohne sie
  /// als Datenbank der App zu öffnen: Das stellte eine ältere schon um. Die
  /// Datei hängt dazu kurz an einer leeren Datenbank im Arbeitsspeicher.
  /// `false` heißt beschädigt. Lässt sich die Datei gar nicht prüfen, ohne
  /// dass SQLite einen Schaden meldet – etwa weil sie gesperrt ist –, wirft
  /// es: Dann ließ sich die Sicherung nicht lesen, beschädigt ist sie nicht.
  /// Tests ersetzen das, um die Datei während der Prüfung zu sperren.
  Future<bool> kopieHeil(String pfad) async {
    final pruefer = AppDatenbank(NativeDatabase.memory());
    try {
      return await pruefer.mitAngehaengter(
        pfad,
        (name) => pruefer.unbeschaedigt(datenbank: name),
      );
    } catch (fehler) {
      // Auch das Anhängen kann schon am Schaden scheitern.
      if (AppDatenbank.meldetSchaden(fehler)) return false;
      rethrow;
    } finally {
      await pruefer.close();
    }
  }

  /// Öffnet die Kopie [teil] einmal als Datenbank der App: Dabei stellt sich
  /// eine ältere um, solange die Datenbank der App noch unberührt ist –
  /// scheitert es, ist nichts geschehen. Einstellungen, die der Sicherung
  /// fehlen, entstehen dabei mit dem Tag von heute.
  Future<void> _bringeAufStand(String teil, Map<Einstellung, String> einstellungen) async {
    final db = oeffne(File(teil));
    try {
      await db.customSelect('SELECT 1').get();
      // Ein Bericht, der in der Sicherung noch offen stand, gehört zu einem
      // Start von damals. Zu melden ist nur eine Umstellung von eben.
      if (db.umstellung == null) await db.merkeUmstellungsbericht(null);
      for (final MapEntry(key: einstellung, value: wert) in einstellungen.entries) {
        await db.setzeEinstellung(einstellung, wert);
      }
    } catch (fehler) {
      // Die Kopie vor der Umstellung hat denselben Inhalt wie die Sicherung.
      // Bliebe sie, verdrängte sie beim Aufräumen eine ältere, echte.
      final kopie = db.umstellung?.kopie;
      if (kopie != null) {
        _loescheMitBegleitern(Speicherortdienst.pfad(File(teil).parent.path, kopie));
      }
      throw Sicherungsfehler(
        'Die Sicherung ließ sich nicht auf den Stand dieser Version bringen. ($fehler)',
      );
    } finally {
      try {
        await db.close();
      } catch (_) {
        // Was sich nie öffnen ließ, lässt sich auch nicht schließen.
      }
    }
  }
}
