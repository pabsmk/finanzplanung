import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/sicherung.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/db/umstellungsbericht.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rückruf für das Öffnen: Eine Tabelle „preisstaende“ in fremder Form lässt
/// die Umstellung vom Stand 14 scheitern, nachdem sie schon begonnen hat.
void _fremdeTabelleAnlegen(dynamic roh) =>
    roh.execute('CREATE TABLE preisstaende (id INTEGER NOT NULL PRIMARY KEY)');

/// Eine Datenbank, bei der das Schreiben einer Kopie scheitert – wie bei
/// voller Platte.
class _OhneKopie extends AppDatenbank {
  _OhneKopie(super.e);

  @override
  Future<void> customStatement(String statement, [List<dynamic>? args]) {
    if (statement.startsWith('VACUUM INTO')) {
      // Angefangen ist die Kopie schon.
      final ziel = RegExp("'(.*)'").firstMatch(statement)!.group(1)!.replaceAll("''", "'");
      File(ziel).writeAsStringSync('angefangen');
      throw const FileSystemException('Kein Platz mehr auf dem Datenträger');
    }
    return super.customStatement(statement, args);
  }
}

/// Ein vorbereiteter Tausch, bei dem nichts den Namen [gesperrt] bekommt – so,
/// als hielte ein anderes Programm ihn fest.
class _GesperrterTausch extends Tausch {
  _GesperrterTausch(Tausch vorbereitet, this.gesperrt)
      : super(
          hauptdatei: vorbereitet.hauptdatei,
          teil: vorbereitet.teil,
          uhr: vorbereitet.uhr,
          geduld: Duration.zero,
        );

  final String gesperrt;

  @override
  void benenneUm(String von, String nach) {
    if (nach == gesperrt) throw FileSystemException('Zugriff verweigert', nach);
    super.benenneUm(von, nach);
  }
}

/// Ein Dienst, bei dem das Umstellen einer älteren Sicherung scheitert.
class _StelltNichtUm extends Sicherungsdienst {
  _StelltNichtUm({required super.uhr});

  @override
  AppDatenbank oeffne(File datei) =>
      AppDatenbank(NativeDatabase(datei, setup: _fremdeTabelleAnlegen));
}

/// Hält die Datei [pfad] wie ein anderes Programm, solange [arbeit] läuft.
Future<T> _gesperrt<T>(String pfad, Future<T> Function() arbeit) async {
  final sperre = AppDatenbank(NativeDatabase(File(pfad)));
  try {
    await sperre.customStatement('PRAGMA locking_mode = EXCLUSIVE');
    await sperre.customStatement('BEGIN EXCLUSIVE');
    return await arbeit();
  } finally {
    await sperre.close();
  }
}

/// Ein Dienst, bei dem ein anderes Programm die vorbereitete Kopie hält,
/// während sie geprüft wird.
class _SperrtBeimPruefen extends Sicherungsdienst {
  _SperrtBeimPruefen({required super.uhr});

  @override
  Future<bool> kopieHeil(String pfad) => _gesperrt(pfad, () => super.kopieHeil(pfad));
}

void main() {
  // Die Tests öffnen bewusst mehrere Datenbanken nebeneinander.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory wurzel;
  late String daten;
  late String zweit;

  /// Die Uhr des Dienstes: Nach ihr heißen die Sicherungen.
  var jetzt = DateTime(2026, 12, 5, 9, 30);

  String pfad(String ordner, String name) => '$ordner${Platform.pathSeparator}$name';

  Sicherungsdienst dienst({Duration? geduld}) => geduld == null
      ? Sicherungsdienst(uhr: () => jetzt)
      : Sicherungsdienst(uhr: () => jetzt, geduld: geduld);

  String hauptdatei() => pfad(daten, datenbankdatei);

  String sicherung(String zeit, [int? nr]) =>
      'finanzplanung-sicherung-$zeit${nr == null ? '' : '-$nr'}.sqlite';

  String beiseite(String zeit, [int? nr]) =>
      'finanzplanung-vor-wiederherstellung-$zeit${nr == null ? '' : '-$nr'}.sqlite';

  /// Was in [ordner] liegt – Dateien wie Ordner –, nach Namen geordnet.
  List<String> inhalt(String ordner) =>
      [for (final eintrag in Directory(ordner).listSync()) Datendateien.nameVon(eintrag.path)]
        ..sort();

  /// Legt die Datei [name] mit beliebigem Inhalt in [ordner]; [alter]: so lange
  /// vor der Uhr des Tests wurde sie zuletzt geändert.
  File lege(String ordner, String name, {Duration? alter}) {
    final datei = File(pfad(ordner, name))..writeAsStringSync(name);
    if (alter != null) datei.setLastModifiedSync(jetzt.subtract(alter));
    return datei;
  }

  /// Öffnet die Datenbank der App im Datenordner mit [planjahr] als Marke.
  Future<AppDatenbank> oeffne({String planjahr = '2031'}) async {
    final db = AppDatenbank(NativeDatabase(File(hauptdatei())));
    addTearDown(db.close);
    await db.setzeEinstellung(Einstellung.planjahr, planjahr);
    return db;
  }

  Future<String> einstellungIn(String datei, Einstellung einstellung) async {
    final db = AppDatenbank(NativeDatabase(File(datei)));
    try {
      return await db.einstellung(einstellung);
    } finally {
      await db.close();
    }
  }

  Future<String> planjahrIn(String datei) => einstellungIn(datei, Einstellung.planjahr);

  /// Schreibt [stand] als Stand des Schemas in den Kopf von [datei].
  void setzeStand(String datei, int stand) {
    final bytes = File(datei).readAsBytesSync();
    bytes.setRange(60, 64, [0, 0, 0, stand]);
    File(datei).writeAsBytesSync(bytes);
  }

  /// Überschreibt in [datei] die erste Seite von [tabelle] – wie ein Schaden
  /// auf der Platte. Die Datei darf dabei nicht geöffnet sein.
  Future<void> zerstoere(String datei, String tabelle) async {
    late int seite, groesse;
    final db = AppDatenbank(NativeDatabase(File(datei), setup: (roh) {
      seite = roh.select("SELECT rootpage FROM sqlite_master WHERE name = '$tabelle'").single[
          'rootpage'] as int;
      groesse = roh.select('PRAGMA page_size').single['page_size'] as int;
    }));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final griff = File(datei).openSync(mode: FileMode.append);
    try {
      griff.setPositionSync((seite - 1) * groesse);
      griff.writeFromSync(List.filled(groesse, 0));
    } finally {
      griff.closeSync();
    }
  }

  /// Legt eine Sicherung mit dem Planjahr 2030 an; die Datenbank selbst steht
  /// danach auf 2031 und ist geschlossen.
  Future<Sicherung> sichereUndSchliesse() async {
    final db = await oeffne(planjahr: '2030');
    final gesichert = (await dienst().sichere(db))!;
    await db.setzeEinstellung(Einstellung.planjahr, '2031');
    await db.close();
    return gesichert;
  }

  setUp(() {
    jetzt = DateTime(2026, 12, 5, 9, 30);
    wurzel = Directory.systemTemp.createTempSync('finanzplanung_sicherung');
    daten = pfad(wurzel.path, 'daten');
    zweit = pfad(wurzel.path, 'zweit');
    Directory(daten).createSync();
    Directory(zweit).createSync();
  });
  tearDown(() async {
    // Eine im Hintergrund geöffnete Datenbank gibt ihre Datei erst frei, wenn
    // sie geschlossen ist.
    for (var versuch = 0;; versuch++) {
      try {
        wurzel.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (versuch == 60) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  group('Beschreibung', () {
    Sicherung eine(Dateiart art, {int? stand = AppDatenbank.schema, bool fremd = false}) =>
        Sicherung(
          pfad: pfad(daten, 'datei.sqlite'),
          art: art,
          zeitpunkt: DateTime(2025, 12, 31),
          groesse: 4096,
          stand: stand,
          fremd: fremd,
        );

    test('jede Art hat ihren Namen in der App', () {
      expect(eine(Dateiart.sicherung).bezeichnung, 'Sicherung');
      expect(eine(Dateiart.vorUpdate).bezeichnung, 'Vor Update');
      expect(eine(Dateiart.jahresarchiv).bezeichnung, 'Jahresarchiv 2025');
      expect(eine(Dateiart.vorWiederherstellung).bezeichnung, 'Vor Wiederherstellung');
      expect(eine(Dateiart.ersetzt).bezeichnung, 'Beim Umzug ersetzt');
      expect(eine(Dateiart.jahresende).bezeichnung, 'Jahresende 2025');
      expect(eine(Dateiart.jahresarchiv).jahr, 2025);
      expect(eine(Dateiart.sicherung).jahr, isNull);
      // Abgeschlossen ist das Jahr damit nicht.
      expect(eine(Dateiart.jahresende).jahr, isNull);
      expect(eine(Dateiart.sicherung).name, 'datei.sqlite');
    });

    test('die Uhrzeit kennen nur Sicherungen, beiseitegelegte Stände und fremde Dateien', () {
      expect(eine(Dateiart.sicherung).mitUhrzeit, isTrue);
      expect(eine(Dateiart.vorWiederherstellung).mitUhrzeit, isTrue);
      expect(eine(Dateiart.sicherung, fremd: true).mitUhrzeit, isTrue);
      for (final art in [
        Dateiart.vorUpdate,
        Dateiart.jahresarchiv,
        Dateiart.ersetzt,
        Dateiart.jahresende,
      ]) {
        expect(eine(art).mitUhrzeit, isFalse, reason: '$art');
      }
    });

    test('der Stand im Kopf entscheidet, ob sich die Datei zurückholen lässt', () {
      expect(eine(Dateiart.sicherung).eignung, Eignung.passend);
      expect(eine(Dateiart.vorUpdate, stand: AppDatenbank.schema - 1).eignung, Eignung.aelter);
      expect(eine(Dateiart.vorUpdate, stand: 1).eignung, Eignung.aelter);
      expect(eine(Dateiart.sicherung, stand: AppDatenbank.schema + 1).eignung, Eignung.zuNeu);
      expect(eine(Dateiart.sicherung, stand: null).eignung, Eignung.unlesbar);
      // Eine SQLite-Datei ohne Stand stammt nicht von der App.
      expect(eine(Dateiart.sicherung, stand: 0).eignung, Eignung.unlesbar);
    });
  });

  group('sichern', () {
    test('die Sicherung hat Inhalt und Stand der Datenbank und trägt Tag und Uhrzeit', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;

      expect(gesichert.name, sicherung('2026-12-05-093000'));
      expect(gesichert.pfad, pfad(daten, gesichert.name));
      expect(gesichert.art, Dateiart.sicherung);
      expect(gesichert.zeitpunkt, jetzt);
      expect(gesichert.stand, AppDatenbank.schema);
      expect(gesichert.eignung, Eignung.passend);
      expect(gesichert.fremd, isFalse);
      expect(gesichert.groesse, File(gesichert.pfad).lengthSync());
      expect(gesichert.groesse, greaterThan(0));
      // Nichts Vorläufiges bleibt liegen.
      expect(inhalt(daten), [sicherung('2026-12-05-093000'), datenbankdatei]);

      // Was danach geschieht, steht nicht in ihr.
      await db.setzeEinstellung(Einstellung.planjahr, '2032');
      expect(await planjahrIn(gesichert.pfad), '2031');
    });

    test('eine zweite in derselben Sekunde bekommt eine laufende Nummer', () async {
      final db = await oeffne();
      await dienst().sichere(db);
      final zweite = (await dienst().sichere(db))!;
      final dritte = (await dienst().sichere(db))!;

      expect(zweite.name, sicherung('2026-12-05-093000', 2));
      expect(dritte.name, sicherung('2026-12-05-093000', 3));
      expect(zweite.zeitpunkt, jetzt);
      expect(inhalt(daten), [
        sicherung('2026-12-05-093000', 2),
        sicherung('2026-12-05-093000', 3),
        sicherung('2026-12-05-093000'),
        datenbankdatei,
      ]);
    });

    test('Apostroph und Umlaute im Ordnernamen hindern nicht – auch nicht beim Zurückholen',
        () async {
      final unter = Directory(pfad(wurzel.path, "Jörg's Daten & Übriges (groß)"))..createSync();
      final datei = pfad(unter.path, datenbankdatei);
      final db = AppDatenbank(NativeDatabase(File(datei)));
      addTearDown(db.close);
      await db.setzeEinstellung(Einstellung.planjahr, '2030');

      final gesichert = (await dienst().sichere(db))!;
      expect(gesichert.pfad, pfad(unter.path, sicherung('2026-12-05-093000')));
      expect(gesichert.stand, AppDatenbank.schema);

      final stick = Directory(pfad(wurzel.path, "Müller's Stick"))..createSync();
      expect(await dienst().kopiere(gesichert, stick.path, unter.path), Zweitkopie.kopiert);
      expect(inhalt(stick.path), [gesichert.name]);

      await db.setzeEinstellung(Einstellung.planjahr, '2031');
      await db.close();
      (await dienst().bereiteVor(gesichert, hauptdatei: datei)).tauschen();
      expect(await planjahrIn(datei), '2030');
      expect(inhalt(unter.path), [
        gesichert.name,
        beiseite('2026-12-05-093000'),
        datenbankdatei,
      ]);
    });

    test('eine Datenbank im Arbeitsspeicher hat nichts zu sichern', () async {
      final db = AppDatenbank(NativeDatabase.memory());
      addTearDown(db.close);

      expect(await dienst().hauptdatei(db), isNull);
      expect(await dienst().sichere(db), isNull);
      expect(inhalt(daten), isEmpty);
    });

    test('scheitert das Schreiben, gibt es einen Fehler für den Nutzer und keinen Rest',
        () async {
      final db = _OhneKopie(NativeDatabase(File(hauptdatei())));
      addTearDown(db.close);
      await db.setzeEinstellung(Einstellung.planjahr, '2031');

      await expectLater(
        dienst().sichere(db),
        throwsA(isA<Sicherungsfehler>()
            .having((f) => f.meldung, 'meldung', startsWith('Die Sicherung ließ sich nicht'))
            .having((f) => f.meldung, 'meldung', contains('Kein Platz mehr'))
            .having((f) => '$f', 'Text', startsWith('Die Sicherung ließ sich nicht'))),
      );
      expect(inhalt(daten), [datenbankdatei]);
    });
  });

  group('prüfen', () {
    test('eine heile Datenbank besteht, schnell wie gründlich', () async {
      final db = await oeffne();
      expect(await dienst().unbeschaedigt(db), isTrue);
      expect(await dienst().unbeschaedigt(db, gruendlich: true), isTrue);
    });

    test('eine zerstörte Seite fällt auf', () async {
      await (await oeffne()).close();
      // Eine Tabelle, die die App zum Öffnen nicht braucht.
      await zerstoere(hauptdatei(), 'termine');

      final db = AppDatenbank(NativeDatabase(File(hauptdatei())));
      addTearDown(db.close);
      expect(await dienst().unbeschaedigt(db), isFalse);
      expect(await dienst().unbeschaedigt(db, gruendlich: true), isFalse);
    });

    test('eine gesperrte Datei ist nicht beschädigt – die Prüfung scheitert mit einem Fehler',
        () async {
      final db = await oeffne();
      await _gesperrt(hauptdatei(), () async {
        await expectLater(dienst().unbeschaedigt(db), throwsA(isA<Exception>()));
        await expectLater(
          dienst().unbeschaedigt(db, gruendlich: true),
          throwsA(isA<Exception>()),
        );
      });
      expect(await dienst().unbeschaedigt(db), isTrue);
    });
  });

  group('Liste', () {
    test('nennt Art, Zeitpunkt, Größe und Stand – das Neueste zuerst', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      await db.close();
      final alt = File(hauptdatei()).copySync(
        pfad(daten, 'finanzplanung-vor-update-schema14-2026-12-01.sqlite'),
      );
      setzeStand(alt.path, 14);
      final neu = File(hauptdatei()).copySync(pfad(daten, sicherung('2026-12-04-070000')));
      setzeStand(neu.path, AppDatenbank.schema + 1);
      lege(daten, 'finanzplanung-archiv-2025.sqlite');
      lege(daten, 'finanzplanung-ersetzt-2026-11-30.sqlite');
      lege(daten, beiseite('2026-12-03-120000'));
      // Gehört nicht dazu.
      lege(daten, 'notizen.txt');
      lege(daten, '${sicherung('2026-12-05-093000')}.4711.teil');
      lege(daten, 'kopie von finanzplanung.sqlite');

      final liste = await dienst().liste(daten);
      expect([for (final s in liste) s.name], [
        sicherung('2026-12-05-093000'),
        sicherung('2026-12-04-070000'),
        beiseite('2026-12-03-120000'),
        'finanzplanung-vor-update-schema14-2026-12-01.sqlite',
        'finanzplanung-ersetzt-2026-11-30.sqlite',
        'finanzplanung-archiv-2025.sqlite',
      ]);
      expect([for (final s in liste) s.bezeichnung], [
        'Sicherung',
        'Sicherung',
        'Vor Wiederherstellung',
        'Vor Update',
        'Beim Umzug ersetzt',
        'Jahresarchiv 2025',
      ]);
      expect([for (final s in liste) s.eignung], [
        Eignung.passend,
        Eignung.zuNeu,
        Eignung.unlesbar,
        Eignung.aelter,
        Eignung.unlesbar,
        Eignung.unlesbar,
      ]);
      expect(liste[0].zeitpunkt, jetzt);
      expect(liste[0].groesse, gesichert.groesse);
      expect(liste[1].stand, AppDatenbank.schema + 1);
      expect(liste[3].zeitpunkt, DateTime(2026, 12, 1));
      expect(liste[3].stand, 14);
      expect(liste[3].groesse, alt.lengthSync());
      expect(liste[5].zeitpunkt, DateTime(2025, 12, 31));
      expect(liste[5].stand, isNull);
      expect(liste.every((s) => !s.fremd), isTrue);
    });

    test('der Stand zum Jahresende steht beim letzten Tag seines Jahres', () async {
      lege(daten, sicherung('2027-01-02-080500'));
      lege(daten, Datendateien.jahresendname(2026));
      lege(daten, sicherung('2026-12-31-235959'));
      lege(daten, 'finanzplanung-archiv-2025.sqlite');

      final liste = await dienst().liste(daten);
      expect([for (final s in liste) s.name], [
        sicherung('2027-01-02-080500'),
        sicherung('2026-12-31-235959'),
        Datendateien.jahresendname(2026),
        'finanzplanung-archiv-2025.sqlite',
      ]);
      expect(liste[2].art, Dateiart.jahresende);
      expect(liste[2].zeitpunkt, DateTime(2026, 12, 31));
      expect(liste[2].bezeichnung, 'Jahresende 2026');
    });

    test('ein Ordner, den es nicht gibt, hat nichts', () async {
      expect(await dienst().liste(pfad(wurzel.path, 'fehlt')), isEmpty);
      expect(Directory(pfad(wurzel.path, 'fehlt')).existsSync(), isFalse);
    });

    test('heute gesichert ist, wenn eine Sicherung von heute da ist', () async {
      lege(daten, sicherung('2026-12-04-235959'));
      lege(daten, beiseite('2026-12-05-080000'));
      lege(daten, 'finanzplanung-vor-update-schema14-2026-12-05.sqlite');
      expect(dienst().heuteGesichert(await dienst().liste(daten)), isFalse);

      lege(daten, sicherung('2026-12-05-000000'));
      expect(dienst().heuteGesichert(await dienst().liste(daten)), isTrue);

      jetzt = DateTime(2026, 12, 6, 0, 0, 1);
      expect(dienst().heuteGesichert(await dienst().liste(daten)), isFalse);
    });

    test('eine einzelne Datei lässt sich beschreiben – auch eine mit fremdem Namen', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      await db.close();

      final erkannt = dienst().beschreibe(gesichert.pfad)!;
      expect(erkannt.art, Dateiart.sicherung);
      expect(erkannt.zeitpunkt, jetzt);
      expect(erkannt.fremd, isFalse);

      final geaendert = DateTime(2026, 11, 20, 18, 45);
      final kopie = File(gesichert.pfad).copySync(pfad(zweit, 'vom Stick.sqlite'))
        ..setLastModifiedSync(geaendert);
      final fremd = dienst().beschreibe(kopie.path)!;
      expect(fremd.art, Dateiart.sicherung);
      expect(fremd.fremd, isTrue);
      expect(fremd.zeitpunkt, geaendert);
      expect(fremd.stand, AppDatenbank.schema);
      expect(fremd.groesse, gesichert.groesse);
      expect(fremd.eignung, Eignung.passend);

      final text = lege(zweit, 'notizen.sqlite');
      expect(dienst().beschreibe(text.path)!.eignung, Eignung.unlesbar);
      expect(dienst().beschreibe(pfad(zweit, 'fehlt.sqlite')), isNull);
      expect(dienst().beschreibe(zweit), isNull);
    });
  });

  group('aufräumen', () {
    /// Sicherungen der Tage [von] bis [bis] im November 2026.
    List<String> tage(int von, int bis) =>
        [for (var tag = von; tag <= bis; tag++) sicherung('2026-11-$tag-081200')];

    test('von den Sicherungen bleiben die neuesten so vielen', () async {
      final namen = tage(10, 25);
      for (final name in namen) {
        lege(daten, name);
      }

      await dienst().raeumeAuf(daten, anzahl: 14);
      expect(inhalt(daten), namen.skip(2).toList());

      await dienst().raeumeAuf(daten, anzahl: 3);
      expect(inhalt(daten), namen.skip(13).toList());

      // Ein zweites Mal ändert nichts mehr.
      await dienst().raeumeAuf(daten, anzahl: 3);
      expect(inhalt(daten), hasLength(3));
    });

    test('eine verdrehte Zahl löscht nicht die letzte Sicherung', () async {
      final namen = tage(10, 12);
      for (final name in namen) {
        lege(daten, name);
      }

      await dienst().raeumeAuf(daten, anzahl: 0);
      expect(inhalt(daten), [namen.last]);
      await dienst().raeumeAuf(daten, anzahl: -5);
      expect(inhalt(daten), [namen.last]);
    });

    test('eine genannte Datei bleibt in jedem Fall', () async {
      final namen = tage(10, 14);
      for (final name in namen) {
        lege(daten, name);
      }

      await dienst().raeumeAuf(daten, anzahl: 2, behalte: {namen.first});
      expect(inhalt(daten), [namen[0], namen[3], namen[4]]);
    });

    test('von den Ständen vor dem Wiederherstellen bleiben drei, alte Reste verschwinden',
        () async {
      final staende = [for (var tag = 1; tag <= 4; tag++) beiseite('2026-12-0$tag-120000')];
      for (final name in staende) {
        lege(daten, name);
      }
      lege(daten, '${staende.first}-journal');
      const alt = Duration(days: 1, minutes: 1);
      lege(daten, '${sicherung('2026-12-01-081200')}.4711.teil', alter: alt);
      lege(daten, '$datenbankdatei.4711.teil', alter: alt);
      final frisch = lege(
        daten,
        '${sicherung('2026-12-05-081200')}.4712.teil',
        alter: const Duration(hours: 23),
      );

      await dienst().raeumeAuf(daten, anzahl: 14);
      expect(inhalt(daten), [...staende.skip(1), Datendateien.nameVon(frisch.path)]..sort());
    });

    test('Jahresarchive, Kopien vor Updates, ersetzte Datenbanken und Fremdes bleiben',
        () async {
      final bleibt = [
        for (var jahr = 2019; jahr <= 2025; jahr++) 'finanzplanung-archiv-$jahr.sqlite',
        // Um die Kopien vor Updates kümmert sich der Start – er weiß, welche
        // ein noch nicht gemeldeter Bericht nennt.
        for (var tag = 1; tag <= 5; tag++) 'finanzplanung-vor-update-schema14-2026-11-0$tag.sqlite',
        for (var tag = 1; tag <= 5; tag++) 'finanzplanung-ersetzt-2026-11-0$tag.sqlite',
        'finanzplanung-sicherung-2026-11-01.sqlite',
        'finanzplanung-sicherung-2026-11-01-081200 - Kopie.sqlite',
        'meine-finanzplanung-sicherung-2026-11-01-081200.sqlite',
        datenbankdatei,
        '$datenbankdatei-journal',
        merkdatei,
        'notizen.txt',
      ];
      for (final name in bleibt) {
        lege(daten, name, alter: const Duration(days: 400));
      }
      final sicherungen = tage(10, 13);
      for (final name in sicherungen) {
        lege(daten, name, alter: const Duration(days: 400));
      }

      await dienst().raeumeAuf(daten, anzahl: 1);
      expect(inhalt(daten), [...bleibt, sicherungen.last]..sort());
    });

    test('im zweiten Ordner räumt die App nur Sicherungen und ihre Reste weg', () async {
      final namen = tage(10, 15);
      for (final name in namen) {
        lege(zweit, name);
      }
      final bleibt = [
        for (var tag = 1; tag <= 4; tag++) beiseite('2026-12-0$tag-120000'),
        'finanzplanung-archiv-2025.sqlite',
        'Urlaub.jpg',
      ];
      for (final name in bleibt) {
        lege(zweit, name, alter: const Duration(days: 400));
      }
      lege(
        zweit,
        '${sicherung('2026-11-10-081200')}.4711.teil',
        alter: const Duration(days: 2),
      );

      await dienst().raeumeAuf(zweit, anzahl: 2, nurSicherungen: true, behalte: {namen.first});
      expect(inhalt(zweit), [...bleibt, namen[0], namen[4], namen[5]]..sort());
    });

    test('ein Ordner, den es nicht gibt, stört nicht', () async {
      final fehlt = pfad(wurzel.path, 'fehlt');
      await dienst().raeumeAuf(fehlt, anzahl: 14);
      await dienst().raeumeAuf(fehlt, anzahl: 14, nurSicherungen: true);
      expect(Directory(fehlt).existsSync(), isFalse);
    });
  });

  group('zweiter Ordner', () {
    test('die Sicherung liegt danach auch dort – ein zweites Mal ist nichts zu tun', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;

      expect(await dienst().kopiere(gesichert, zweit, daten), Zweitkopie.kopiert);
      expect(inhalt(zweit), [gesichert.name]);
      expect(File(pfad(zweit, gesichert.name)).lengthSync(), gesichert.groesse);
      await db.close();
      expect(await planjahrIn(pfad(zweit, gesichert.name)), '2031');

      expect(await dienst().kopiere(gesichert, ' $zweit ', daten), Zweitkopie.schonDa);
      expect(inhalt(zweit), [gesichert.name]);
    });

    test('eine unvollständige Kopie gleichen Namens weicht der ganzen', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      File(pfad(zweit, gesichert.name)).writeAsStringSync('abgebrochen');
      // Ein eigener Rest von früher stört nicht.
      File(pfad(zweit, '${gesichert.name}.$pid.teil')).writeAsStringSync('angefangen');

      expect(await dienst().kopiere(gesichert, zweit, daten), Zweitkopie.kopiert);
      expect(inhalt(zweit), [gesichert.name]);
      expect(File(pfad(zweit, gesichert.name)).lengthSync(), gesichert.groesse);
    });

    test('ohne Ersetzen bleibt eine Datei gleichen Namens, gleich welcher Größe', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      final ziel = File(pfad(zweit, gesichert.name));

      for (final vorhanden in ['die gute Kopie', '']) {
        ziel.writeAsStringSync(vorhanden);
        expect(
          await dienst().kopiere(gesichert, zweit, daten, ersetzen: false),
          Zweitkopie.schonDa,
        );
        expect(ziel.readAsStringSync(), vorhanden);
        expect(inhalt(zweit), [gesichert.name]);
      }

      // Fehlt sie, wird kopiert.
      ziel.deleteSync();
      expect(
        await dienst().kopiere(gesichert, zweit, daten, ersetzen: false),
        Zweitkopie.kopiert,
      );
      expect(ziel.lengthSync(), gesichert.groesse);

      // Mit Ersetzen weicht eine Datei anderer Größe wie bisher.
      ziel.writeAsStringSync('abgebrochen');
      expect(
        await dienst().kopiere(gesichert, zweit, daten, ersetzen: true),
        Zweitkopie.kopiert,
      );
      expect(ziel.lengthSync(), gesichert.groesse);
    });

    test('auch ohne Ersetzen wird ein fehlender Ordner nicht angelegt', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      final fehlt = pfad(wurzel.path, 'Stick');

      expect(
        await dienst().kopiere(gesichert, fehlt, daten, ersetzen: false),
        Zweitkopie.nichtErreichbar,
      );
      expect(Directory(fehlt).existsSync(), isFalse);
    });

    test('ohne Ordner und im Datenordner selbst geschieht nichts', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      final vorher = inhalt(daten);

      expect(await dienst().kopiere(gesichert, '', daten), Zweitkopie.keinOrdner);
      expect(await dienst().kopiere(gesichert, '   ', daten), Zweitkopie.keinOrdner);
      expect(
        await dienst().kopiere(gesichert, '${daten.toUpperCase()}${Platform.pathSeparator}', daten),
        Zweitkopie.gleicherOrdner,
      );
      expect(inhalt(daten), vorher);
    });

    test('ein Ordner, den es gerade nicht gibt, wird nicht angelegt', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      final fehlt = pfad(wurzel.path, 'Stick');

      expect(await dienst().kopiere(gesichert, fehlt, daten), Zweitkopie.nichtErreichbar);
      expect(Directory(fehlt).existsSync(), isFalse);

      // Auch ein Pfad unter einer Datei ist kein Ordner – ohne Ausnahme.
      final datei = File(pfad(wurzel.path, 'datei.txt'))..writeAsStringSync('x');
      expect(
        await dienst().kopiere(gesichert, pfad(datei.path, 'unterordner'), daten),
        Zweitkopie.nichtErreichbar,
      );
    });

    test('scheitert das Kopieren, bleibt nichts Halbes unter dem Namen der Sicherung', () async {
      final db = await oeffne();
      final gesichert = (await dienst().sichere(db))!;
      // Die Kopie entsteht unter vorläufigem Namen; ein Ordner dort versperrt ihn.
      final sperre = Directory(pfad(zweit, '${gesichert.name}.$pid.teil'))..createSync();

      expect(await dienst().kopiere(gesichert, zweit, daten), Zweitkopie.gescheitert);
      expect(inhalt(zweit), [Datendateien.nameVon(sperre.path)]);

      // Auch eine Sicherung, die es nicht mehr gibt, lässt keinen Fehler heraus.
      File(gesichert.pfad).deleteSync();
      sperre.deleteSync();
      expect(await dienst().kopiere(gesichert, zweit, daten), Zweitkopie.gescheitert);
      expect(inhalt(zweit), isEmpty);
    });

    test('als zweiter Ordner taugt nur ein anderer, in den sich schreiben lässt', () {
      expect(dienst().pruefeZweitordner(zweit, daten), isNull);
      expect(inhalt(zweit), isEmpty);
      expect(
        dienst().pruefeZweitordner('$daten${Platform.pathSeparator}', daten),
        'Das ist der Datenordner. Wähle für die zweite Kopie einen anderen Ordner.',
      );
      final datei = File(pfad(wurzel.path, 'datei.txt'))..writeAsStringSync('x');
      expect(
        dienst().pruefeZweitordner(pfad(datei.path, 'unterordner'), daten),
        'In diesen Ordner kann die App nicht schreiben. Wähle einen anderen.',
      );
    });
  });

  group('Stand zum Jahresende', () {
    final ende2026 = Datendateien.jahresendname(2026);

    test('Sicherungen aus der Zukunft zählen nicht als Sicherungen des Jahres', () async {
      lege(daten, sicherung('2026-12-30-081200'));
      lege(daten, sicherung('2027-01-20-080000'));
      jetzt = DateTime(2027, 1, 5, 8);

      expect(await dienst().legeJahresendeAn(daten), isNull);
      expect(inhalt(daten), [sicherung('2026-12-30-081200'), sicherung('2027-01-20-080000')]);

      lege(daten, sicherung('2027-01-05-080000'));
      final neu = (await dienst().legeJahresendeAn(daten))!;
      expect(neu.neu, isTrue);
      expect(neu.stand.name, ende2026);
      expect(neu.stand.art, Dateiart.jahresende);
      expect(File(neu.stand.pfad).readAsStringSync(), sicherung('2027-01-05-080000'));

      // Danach nennt er die vorhandene.
      final da = (await dienst().legeJahresendeAn(daten))!;
      expect((da.neu, da.stand.name), (false, ende2026));
      expect(inhalt(daten), hasLength(4));
    });

    test('was den Namen schon belegt, bleibt – die Datei bekommt die nächste Nummer', () async {
      lege(daten, sicherung('2026-12-30-081200'));
      lege(daten, sicherung('2027-01-02-080500'));
      final belegt = Directory(pfad(daten, ende2026))..createSync();
      jetzt = DateTime(2027, 1, 2, 9);

      final neu = (await dienst().legeJahresendeAn(daten))!;

      expect(neu.stand.name, Datendateien.jahresendname(2026, nummer: 2));
      expect(belegt.existsSync(), isTrue);
    });
  });

  group('wiederherstellen', () {
    test('nach dem Tausch enthält die Datenbank den Stand der Sicherung, und der Stand von '
        'eben liegt daneben', () async {
      final gesichert = await sichereUndSchliesse();
      jetzt = DateTime(2026, 12, 5, 18, 0, 7);

      final tausch = await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei());
      // Bis hierher ist an der Datenbank nichts geschehen.
      expect(tausch.hauptdatei, hauptdatei());
      expect(tausch.teil, '${hauptdatei()}.$pid.teil');
      expect(tausch.beiseite, isNull);
      expect(inhalt(daten), [gesichert.name, datenbankdatei, '$datenbankdatei.$pid.teil']);
      expect(await planjahrIn(hauptdatei()), '2031');

      tausch.tauschen();

      final vorher = pfad(daten, beiseite('2026-12-05-180007'));
      expect(tausch.beiseite, vorher);
      expect(inhalt(daten), [gesichert.name, beiseite('2026-12-05-180007'), datenbankdatei]);
      expect(await planjahrIn(hauptdatei()), '2030');
      expect(await planjahrIn(vorher), '2031');
      // Die Sicherung selbst bleibt, wie sie war.
      expect(await planjahrIn(gesichert.pfad), '2030');
      expect(dienst().beschreibe(vorher)!.art, Dateiart.vorWiederherstellung);

      // Ein zweiter Aufruf tauscht nicht noch einmal.
      tausch.tauschen();
      expect(await planjahrIn(hauptdatei()), '2030');
    });

    test('ein liegen gebliebenes Journal wandert mit der alten Datei mit', () async {
      final gesichert = await sichereUndSchliesse();
      for (final endung in Datendateien.begleiter) {
        File('${hauptdatei()}$endung').writeAsStringSync('Begleiter $endung');
      }

      final tausch = await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei())
        ..tauschen();

      for (final endung in Datendateien.begleiter) {
        expect(File('${hauptdatei()}$endung').existsSync(), isFalse, reason: endung);
        expect(File('${tausch.beiseite}$endung').readAsStringSync(), 'Begleiter $endung');
      }
      expect(await planjahrIn(hauptdatei()), '2030');
    });

    test('zurückgenommen ist alles wie vor dem Tausch', () async {
      final gesichert = await sichereUndSchliesse();
      File('${hauptdatei()}-journal').writeAsStringSync('Journal');
      final vorher = inhalt(daten);

      final tausch = await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei());
      // Vor dem Tausch gibt es nichts zurückzunehmen.
      tausch.zuruecknehmen();
      expect(File(tausch.teil).existsSync(), isTrue);

      tausch.tauschen();
      // Ein Anlauf, die neue Datei zu öffnen, kann ein Journal hinterlassen.
      File('${hauptdatei()}-journal').writeAsStringSync('von der neuen Datei');
      tausch.zuruecknehmen();

      expect(tausch.beiseite, isNull);
      expect(inhalt(daten), vorher);
      expect(File('${hauptdatei()}-journal').readAsStringSync(), 'Journal');
      File('${hauptdatei()}-journal').deleteSync();
      expect(await planjahrIn(hauptdatei()), '2031');
      expect(await planjahrIn(gesichert.pfad), '2030');
    });

    test('lässt sich die Datenbank nicht umbenennen, bleibt alles, wie es war', () async {
      final gesichert = await sichereUndSchliesse();
      final vorher = inhalt(daten);
      final tausch = await dienst(geduld: const Duration(milliseconds: 250))
          .bereiteVor(gesichert, hauptdatei: hauptdatei());

      // Eine geöffnete Datei gibt Windows nicht zum Umbenennen frei – so, als
      // liefe die App ein zweites Mal.
      final griff = File(hauptdatei()).openSync();
      try {
        expect(tausch.tauschen, throwsA(isA<FileSystemException>()));
      } finally {
        griff.closeSync();
      }

      expect(tausch.beiseite, isNull);
      expect(inhalt(daten), vorher);
      expect(await planjahrIn(hauptdatei()), '2031');
    }, testOn: 'windows');

    test('scheitert der letzte Schritt, liegt die alte Datei samt Journal wieder an ihrem Platz',
        () async {
      final gesichert = await sichereUndSchliesse();
      File('${hauptdatei()}-journal').writeAsStringSync('Journal');
      final vorher = inhalt(daten);
      final tausch = await dienst(geduld: Duration.zero)
          .bereiteVor(gesichert, hauptdatei: hauptdatei());
      // Die vorbereitete Kopie ist weg, bevor sie an ihren Platz kommt.
      File(tausch.teil).deleteSync();

      expect(tausch.tauschen, throwsA(isA<FileSystemException>()));

      expect(tausch.beiseite, isNull);
      expect(inhalt(daten), vorher);
      expect(File('${hauptdatei()}-journal').readAsStringSync(), 'Journal');
      File('${hauptdatei()}-journal').deleteSync();
      expect(await planjahrIn(hauptdatei()), '2031');
    });

    test('lässt sich auch die alte Datei nicht zurücklegen, bleibt sie beiseite – und zu finden',
        () async {
      final gesichert = await sichereUndSchliesse();
      File('${hauptdatei()}-journal').writeAsStringSync('Journal');
      jetzt = DateTime(2026, 12, 5, 18, 0, 7);
      // Weder die vorbereitete Kopie noch danach die bisherige Datei bekommt
      // den Namen der Datenbank.
      final tausch = _GesperrterTausch(
        await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei()),
        hauptdatei(),
      );

      expect(tausch.tauschen, throwsA(isA<FileSystemException>()));

      // Gelöscht ist nichts: Der Stand von eben liegt unter dem Namen, den der
      // Tausch nennt – sein Journal weiter bei ihm –, und die Kopie der
      // Sicherung ist noch da.
      final vorher = pfad(daten, beiseite('2026-12-05-180007'));
      expect(tausch.beiseite, vorher);
      expect(inhalt(daten), [
        gesichert.name,
        beiseite('2026-12-05-180007'),
        '${beiseite('2026-12-05-180007')}-journal',
        '$datenbankdatei.$pid.teil',
      ]);
      expect(File('$vorher-journal').readAsStringSync(), 'Journal');
      File('$vorher-journal').deleteSync();
      expect(await planjahrIn(vorher), '2031');
      expect(await planjahrIn(tausch.teil), '2030');
    });

    test('ohne Datenbank im Ordner kommt die Sicherung einfach an ihren Platz', () async {
      final gesichert = await sichereUndSchliesse();
      final leer = Directory(pfad(wurzel.path, 'leer'))..createSync();
      final ziel = pfad(leer.path, datenbankdatei);
      // Ein Journal ohne Datenbank darf nicht neben der neuen liegen bleiben.
      File('$ziel-journal').writeAsStringSync('verwaist');

      final tausch = await dienst().bereiteVor(gesichert, hauptdatei: ziel)
        ..tauschen();

      expect(tausch.beiseite, isNull);
      expect(File('$ziel-journal').existsSync(), isFalse);
      expect(inhalt(leer.path), [
        '${beiseite('2026-12-05-093000')}-journal',
        datenbankdatei,
      ]);
      expect(await planjahrIn(ziel), '2030');
    });

    test('eine ältere Sicherung wird vor dem Tausch auf den Stand dieser Version gebracht',
        () async {
      await (await oeffne()).close();
      final alt = File('test/fixtures/schema/finanzplanung-v14.sqlite')
          .copySync(pfad(daten, 'finanzplanung-vor-update-schema14-2026-11-30.sqlite'));
      final gesichert = dienst().beschreibe(alt.path)!;
      expect(gesichert.eignung, Eignung.aelter);

      final tausch = await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei());

      expect(AppDatenbank.standImKopf(tausch.teil), AppDatenbank.schema);
      // Die Sicherung selbst bleibt im alten Stand.
      expect(AppDatenbank.standImKopf(alt.path), 14);
      // Wie bei jedem Update ist vorher eine Kopie entstanden; der Bericht in
      // der Kopie nennt sie, und die App meldet ihn nach dem Öffnen.
      final kopien = [
        for (final name in inhalt(daten))
          if (name.startsWith('finanzplanung-vor-update-schema14-') && name != gesichert.name) name,
      ];
      expect(kopien, hasLength(1));
      tausch.tauschen();
      final db = AppDatenbank(NativeDatabase(File(hauptdatei())));
      addTearDown(db.close);
      final bericht = (await db.umstellungsbericht())!;
      expect((bericht.von, bericht.nach), (14, AppDatenbank.schema));
      expect(bericht.kopie, kopien.single);
      expect(bericht.pruefung, isNull);
      // Diesmal war nichts mehr umzustellen.
      expect(db.umstellung, isNull);
      expect(await db.select(db.zaehler).get(), isNotEmpty);
    });

    test('scheitert das Umstellen, ist nichts geschehen und nichts bleibt liegen', () async {
      await (await oeffne()).close();
      final alt = File('test/fixtures/schema/finanzplanung-v14.sqlite')
          .copySync(pfad(daten, 'finanzplanung-vor-update-schema14-2026-11-30.sqlite'));
      final vorher = inhalt(daten);
      final gestoert = _StelltNichtUm(uhr: () => jetzt);

      await expectLater(
        gestoert.bereiteVor(gestoert.beschreibe(alt.path)!, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>()
            .having((f) => f.meldung, 'meldung', contains('nicht auf den Stand dieser Version'))
            .having((f) => f.meldung, 'meldung', contains('preisstaende'))),
      );
      // Auch die Kopie, die vor dem gescheiterten Umstellen entstanden ist.
      expect(inhalt(daten), vorher);
      expect(AppDatenbank.standImKopf(alt.path), 14);
      expect(await planjahrIn(hauptdatei()), '2031');
    });

    test('ein Bericht, der in der Sicherung noch offen stand, wird nicht noch einmal gemeldet',
        () async {
      final db = await oeffne(planjahr: '2030');
      await db.merkeUmstellungsbericht(const Umstellungsbericht(
        von: 14,
        nach: AppDatenbank.schema,
        kopie: 'finanzplanung-vor-update-schema14-2026-12-01.sqlite',
      ));
      final gesichert = (await dienst().sichere(db))!;
      await db.close();

      (await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei())).tauschen();

      final neu = AppDatenbank(NativeDatabase(File(hauptdatei())));
      addTearDown(neu.close);
      expect(await neu.umstellungsbericht(), isNull);
      // In der Sicherung steht er weiter – an ihr ändert die App nichts.
      final alt = AppDatenbank(NativeDatabase(File(gesichert.pfad)));
      addTearDown(alt.close);
      expect(await alt.umstellungsbericht(), isNotNull);
    });

    test('genannte Einstellungen stehen danach im zurückgeholten Stand', () async {
      final gesichert = await sichereUndSchliesse();

      final tausch = await dienst().bereiteVor(
        gesichert,
        hauptdatei: hauptdatei(),
        einstellungen: {
          Einstellung.sicherungenAnzahl: '30',
          Einstellung.sicherungZweitordner: zweit,
        },
      );
      tausch.tauschen();

      expect(await einstellungIn(hauptdatei(), Einstellung.sicherungenAnzahl), '30');
      expect(await einstellungIn(hauptdatei(), Einstellung.sicherungZweitordner), zweit);
      expect(await planjahrIn(hauptdatei()), '2030');
      expect(await einstellungIn(gesichert.pfad, Einstellung.sicherungZweitordner), '');
    });

    test('eine Sicherung mit abgehakten Posten kommt mit Haken, tatsächlichem Betrag und ihrem '
        'Tag „offen ab“ zurück', () async {
      final db = AppDatenbank(NativeDatabase(File(hauptdatei())),
          uhr: () => DateTime(2026, 12, 1, 9));
      addTearDown(db.close);
      final repo = AbrechnungenRepository(db);
      Future<int> lege(String name, double betrag) =>
          db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
                name: name,
                faelligAm: Value(DateTime.utc(2026, 12, 3)),
                betrag: betrag,
              ));
      final mitBetrag = await lege('Nebenkosten', -200);
      final wieGeplant = await lege('Steuer', 420);
      final offen = await lege('Kfz-Steuer', -35);
      await repo.alsBezahltAbhaken(mitBetrag,
          bezahltAm: DateTime.utc(2026, 12, 4), istBetrag: -238.9);
      await repo.alsBezahltAbhaken(wieGeplant, bezahltAm: DateTime.utc(2026, 12, 2));
      final gesichert = (await dienst().sichere(db))!;
      // Danach ändert sich die Datenbank noch – zurück kommt der Stand der Sicherung.
      await repo.bezahltZuruecknehmen(mitBetrag);
      await repo.alsBezahltAbhaken(offen, bezahltAm: DateTime.utc(2026, 12, 5));
      await db.close();
      jetzt = DateTime(2027, 2, 1, 9);

      (await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei())).tauschen();

      final zurueck = AppDatenbank(NativeDatabase(File(hauptdatei())),
          uhr: () => DateTime(2027, 3, 1, 9));
      addTearDown(zurueck.close);
      expect(await zurueck.einstellung(Einstellung.einmaligOffenAb), '2026-12-01');
      final posten = {
        for (final a in await zurueck.select(zurueck.abrechnungen).get())
          a.name: (a.bezahltAm, a.istBetrag),
      };
      expect(posten, {
        'Nebenkosten': (DateTime.utc(2026, 12, 4), -238.9),
        'Steuer': (DateTime.utc(2026, 12, 2), null),
        'Kfz-Steuer': (null, null),
      });
    });

    // Einmal im heutigen Stand ohne den Tag, einmal aus einer Version, die ihn
    // noch nicht kannte.
    for (final (stand, eignung) in [
      (AppDatenbank.schema, Eignung.passend),
      (21, Eignung.aelter),
    ]) {
      test('eine Sicherung im Stand $stand ohne Tag „offen ab“ bekommt den Tag des '
          'Wiederherstellens, nicht den der laufenden Datenbank', () async {
        final laufend = AppDatenbank(NativeDatabase(File(hauptdatei())),
            uhr: () => DateTime(2026, 12, 1, 9));
        addTearDown(laufend.close);
        expect(await laufend.einstellung(Einstellung.einmaligOffenAb), '2026-12-01');
        await laufend.close();
        final alt = File('test/fixtures/schema/finanzplanung-v$stand.sqlite')
            .copySync(pfad(daten, sicherung('2026-11-30-120000')));
        final offenAb = Einstellung.einmaligOffenAb.schluessel;
        if (stand == AppDatenbank.schema) {
          final ohneTag = AppDatenbank(NativeDatabase(alt), uhr: () => jetzt);
          addTearDown(ohneTag.close);
          final geloescht = await (ohneTag.delete(ohneTag.einstellungen)
                ..where((e) => e.schluessel.equals(offenAb)))
              .go();
          expect(geloescht, 1);
          await ohneTag.close();
        }
        final gesichert = dienst().beschreibe(alt.path)!;
        expect(gesichert.eignung, eignung);
        jetzt = DateTime(2027, 2, 1, 23, 30);

        final tausch = await dienst().bereiteVor(gesichert, hauptdatei: hauptdatei());

        expect(await einstellungIn(tausch.teil, Einstellung.einmaligOffenAb), '2027-02-01');
        tausch.tauschen();
        expect(await einstellungIn(hauptdatei(), Einstellung.einmaligOffenAb), '2027-02-01');
      });
    }

    test('eine Sicherung aus einer neueren Version wird abgelehnt', () async {
      final gesichert = await sichereUndSchliesse();
      setzeStand(gesichert.pfad, AppDatenbank.schema + 1);
      final vorher = inhalt(daten);

      await expectLater(
        dienst().bereiteVor(dienst().beschreibe(gesichert.pfad)!, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>().having(
          (f) => f.meldung,
          'meldung',
          'Diese Sicherung stammt aus einer neueren Version der App und lässt sich mit dieser '
              'Version nicht wiederherstellen.',
        )),
      );
      expect(inhalt(daten), vorher);
      expect(await planjahrIn(hauptdatei()), '2031');
    });

    test('eine Datei, die keine Datenbank ist, wird abgelehnt', () async {
      await sichereUndSchliesse();
      final text = lege(zweit, 'notizen.sqlite');
      final vorher = inhalt(daten);

      await expectLater(
        dienst().bereiteVor(dienst().beschreibe(text.path)!, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>()
            .having((f) => f.meldung, 'meldung', 'Die Datei ist keine Datenbank der App.')),
      );
      expect(inhalt(daten), vorher);
      expect(text.readAsStringSync(), 'notizen.sqlite');
    });

    test('eine beschädigte Sicherung wird abgelehnt, und es bleibt nichts liegen', () async {
      final gesichert = await sichereUndSchliesse();
      await zerstoere(gesichert.pfad, 'termine');
      final vorher = inhalt(daten);

      await expectLater(
        dienst().bereiteVor(dienst().beschreibe(gesichert.pfad)!, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>().having(
          (f) => f.meldung,
          'meldung',
          'Die Sicherung ist beschädigt und wird nicht wiederhergestellt. Wähle einen anderen '
              'Stand.',
        )),
      );
      expect(inhalt(daten), vorher);
      expect(await planjahrIn(hauptdatei()), '2031');
    });

    test('die Datenbank selbst ist keine Sicherung ihrer selbst', () async {
      await sichereUndSchliesse();
      final vorher = inhalt(daten);
      final selbst = dienst().beschreibe(hauptdatei().toUpperCase())!;

      await expectLater(
        dienst().bereiteVor(selbst, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>()),
      );
      expect(inhalt(daten), vorher);
    }, testOn: 'windows');

    test('lässt sich die Sicherung nicht kopieren, gibt es einen Fehler für den Nutzer',
        () async {
      final gesichert = await sichereUndSchliesse();
      // Die Kopie entsteht unter vorläufigem Namen; ein Ordner dort versperrt ihn.
      final sperre = Directory('${hauptdatei()}.$pid.teil')..createSync();

      await expectLater(
        dienst().bereiteVor(gesichert, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>().having(
          (f) => f.meldung,
          'meldung',
          startsWith('Die Sicherung ließ sich nicht lesen'),
        )),
      );
      expect(sperre.existsSync(), isTrue);
      expect(sperre.listSync(), isEmpty);
      expect(await planjahrIn(hauptdatei()), '2031');

      // Auch eine Sicherung, die inzwischen verschwunden ist.
      sperre.deleteSync();
      File(gesichert.pfad).deleteSync();
      await expectLater(
        dienst().bereiteVor(gesichert, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>()),
      );
      expect(inhalt(daten), [datenbankdatei]);
    });

    test('lässt sich die Sicherung beim Prüfen nicht lesen, heißt sie nicht beschädigt',
        () async {
      final gesichert = await sichereUndSchliesse();
      final vorher = inhalt(daten);

      await expectLater(
        _SperrtBeimPruefen(uhr: () => jetzt)
            .bereiteVor(dienst().beschreibe(gesichert.pfad)!, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>()
            .having(
              (f) => f.meldung,
              'meldung',
              startsWith('Die Sicherung ließ sich nicht lesen. ('),
            )
            .having((f) => f.meldung, 'meldung', isNot(contains('beschädigt')))),
      );
      expect(inhalt(daten), vorher);
      expect(await planjahrIn(hauptdatei()), '2031');
      // Ohne Sperre lässt sie sich zurückholen.
      final tausch =
          await dienst().bereiteVor(dienst().beschreibe(gesichert.pfad)!, hauptdatei: hauptdatei());
      tausch.tauschen();
      expect(await planjahrIn(hauptdatei()), '2030');
    });

    test('scheitert schon das Anhängen der Sicherung an einem Schaden, ist sie beschädigt',
        () async {
      final gesichert = await sichereUndSchliesse();
      // Der Kopf bleibt heil, das Verzeichnis der Tabellen dahinter nicht.
      final bytes = File(gesichert.pfad).readAsBytesSync();
      bytes.fillRange(100, 4096, 0xff);
      File(gesichert.pfad).writeAsBytesSync(bytes);
      final vorher = inhalt(daten);

      await expectLater(
        dienst().bereiteVor(dienst().beschreibe(gesichert.pfad)!, hauptdatei: hauptdatei()),
        throwsA(isA<Sicherungsfehler>().having(
          (f) => f.meldung,
          'meldung',
          startsWith('Die Sicherung ist beschädigt'),
        )),
      );
      expect(inhalt(daten), vorher);
      expect(await planjahrIn(hauptdatei()), '2031');
    });
  });
}
