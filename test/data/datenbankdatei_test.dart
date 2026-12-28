import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  // Die Tests öffnen bewusst mehrere Datenbanken nebeneinander.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-datei'));
  // Zuletzt angemeldet läuft zuerst: Die Tests schließen ihre Datenbank vorher.
  tearDown(() => ordner.deleteSync(recursive: true));

  String pfad(String name) => '${ordner.path}${Platform.pathSeparator}$name';

  /// Was im Testordner liegt – Dateien wie Ordner.
  List<String> inhalt() => [
        for (final eintrag in ordner.listSync()) eintrag.path.split(Platform.pathSeparator).last,
      ]..sort();

  /// Legt in der Datei [name] eine Datenbank der App mit [planjahr] an.
  Future<AppDatenbank> oeffne(String name, {String planjahr = '2031'}) async {
    final db = AppDatenbank(NativeDatabase(File(pfad(name))));
    addTearDown(db.close);
    await db.setzeEinstellung(Einstellung.planjahr, planjahr);
    return db;
  }

  /// Das Planjahr in der Datenbank [schema] der offenen Verbindung.
  Future<String> planjahr(AppDatenbank db, [String schema = 'main']) async {
    final zeile = await db
        .customSelect("SELECT wert FROM $schema.einstellungen WHERE schluessel = 'planjahr'")
        .getSingle();
    return zeile.read<String>('wert');
  }

  /// Was an der Verbindung hängt. Den Zwischenspeicher `temp` legt SQLite nach
  /// Bedarf selbst an; er zählt nicht.
  Future<List<Object?>> angehaengt(AppDatenbank db) async => [
        for (final zeile in await db.customSelect('PRAGMA database_list').get())
          if (zeile.data['name'] != 'temp') zeile.data['name'],
      ];

  /// Überschreibt in der Datei [name] die erste Seite von [tabelle] – wie ein
  /// Schaden auf der Platte. Die Datei darf dabei nicht geöffnet sein.
  Future<void> zerstoere(String name, String tabelle) async {
    late int seite, groesse;
    final db = AppDatenbank(NativeDatabase(File(pfad(name)), setup: (roh) {
      seite = roh.select("SELECT rootpage FROM sqlite_master WHERE name = '$tabelle'").single[
          'rootpage'] as int;
      groesse = roh.select('PRAGMA page_size').single['page_size'] as int;
    }));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final griff = File(pfad(name)).openSync(mode: FileMode.append);
    try {
      griff.setPositionSync((seite - 1) * groesse);
      griff.writeFromSync(List.filled(groesse, 0));
    } finally {
      griff.closeSync();
    }
  }

  group('Stand im Kopf der Datei', () {
    test('eine Datenbank der App nennt den Stand des Schemas', () async {
      final db = await oeffne('a.sqlite');
      expect(AppDatenbank.standImKopf(pfad('a.sqlite')), AppDatenbank.schema);
      // Gelesen wird neben der offenen Verbindung, ohne sie zu stören.
      expect(await planjahr(db), '2031');
    });

    test('ohne Datei, bei leerer, zu kurzer und fremder Datei gibt es keinen', () {
      final datei = File(pfad('a.sqlite'));
      expect(AppDatenbank.standImKopf(datei.path), isNull);
      datei.writeAsBytesSync(const []);
      expect(AppDatenbank.standImKopf(datei.path), isNull);
      datei.writeAsStringSync('kurz');
      expect(AppDatenbank.standImKopf(datei.path), isNull);
      datei.writeAsStringSync('Das ist keine Datenbank. ' * 8);
      expect(AppDatenbank.standImKopf(datei.path), isNull);
      // Die Kennung allein genügt nicht: Der Kopf ist hundert Bytes lang.
      datei.writeAsStringSync('SQLite format 3\u0000${'x' * 60}');
      expect(AppDatenbank.standImKopf(datei.path), isNull);
      // Ein Ordner dieses Namens ist keine Datei.
      expect(AppDatenbank.standImKopf(ordner.path), isNull);
    });
  });

  test('den Pfad ihrer Datei kennt die Datenbank – im Arbeitsspeicher hat sie keinen', () async {
    final db = await oeffne('a.sqlite');
    expect(FileSystemEntity.identicalSync((await db.dateipfad())!, pfad('a.sqlite')), isTrue);

    final imSpeicher = AppDatenbank(NativeDatabase.memory());
    addTearDown(imSpeicher.close);
    expect(await imSpeicher.dateipfad(), isNull);
  });

  group('Prüfung auf Schäden', () {
    test('eine heile Datei besteht sie, gründlich wie schnell', () async {
      final db = await oeffne('a.sqlite');
      expect(await db.unbeschaedigt(), isTrue);
      expect(await db.unbeschaedigt(gruendlich: false), isTrue);
    });

    test('eine zerstörte Seite fällt auf, gründlich wie schnell', () async {
      await (await oeffne('a.sqlite')).close();
      // Eine Tabelle, die die App zum Öffnen nicht braucht.
      await zerstoere('a.sqlite', 'termine');

      final db = AppDatenbank(NativeDatabase(File(pfad('a.sqlite'))));
      addTearDown(db.close);
      expect(await db.unbeschaedigt(), isFalse);
      expect(await db.unbeschaedigt(gruendlich: false), isFalse);
    });

    test('auch eine angehängte Datei lässt sich prüfen', () async {
      final db = await oeffne('a.sqlite');
      await (await oeffne('heil.sqlite')).close();
      await (await oeffne('kaputt.sqlite')).close();
      await zerstoere('kaputt.sqlite', 'termine');

      Future<bool> pruefe(String name) =>
          db.mitAngehaengter(pfad(name), (dort) => db.unbeschaedigt(datenbank: dort));
      expect(await pruefe('heil.sqlite'), isTrue);
      expect(await pruefe('kaputt.sqlite'), isFalse);
      // Die eigene Datei bleibt davon unberührt.
      expect(await db.unbeschaedigt(), isTrue);
    });

    test('die Meldungen der Prüfung gibt es auch einzeln – ein Fehler beim Prüfen geht nach außen',
        () async {
      final db = await oeffne('a.sqlite');
      expect(await db.dateifehler(), isEmpty);
      expect(await db.dateifehler(gruendlich: false), isEmpty);

      // Ein Wert, den die Tabelle nicht zulässt – so meldet SQLite eine Datei,
      // an der etwas nicht stimmt.
      await db.customStatement('PRAGMA ignore_check_constraints = ON');
      await db.customStatement(
        'INSERT INTO zaehler (name, medium, ist_vorrat, objekt_id) '
        "VALUES ('Strom', 'Strom', 7, ${await ersteWohnung(db)})",
      );
      await db.customStatement('PRAGMA ignore_check_constraints = OFF');
      expect(await db.dateifehler(), [contains('CHECK constraint failed')]);
      expect(await db.unbeschaedigt(), isFalse);

      // Hält ein anderes Programm die Datei, läuft die Prüfung gar nicht.
      final andere = await oeffne('b.sqlite');
      final sperre = AppDatenbank(NativeDatabase(File(pfad('b.sqlite'))));
      addTearDown(sperre.close);
      await sperre.customStatement('PRAGMA locking_mode = EXCLUSIVE');
      await sperre.customStatement('BEGIN EXCLUSIVE');
      await expectLater(andere.dateifehler(), throwsA(isA<Exception>()));
      // Gesperrt ist nicht beschädigt: Auch unbeschaedigt() gibt den Fehler
      // weiter, gründlich wie schnell, und er meldet keinen Schaden.
      Object? gesperrt;
      try {
        await andere.unbeschaedigt();
      } catch (fehler) {
        gesperrt = fehler;
      }
      expect(gesperrt, isA<Exception>());
      expect(AppDatenbank.meldetSchaden(gesperrt!), isFalse);
      await expectLater(andere.unbeschaedigt(gruendlich: false), throwsA(isA<Exception>()));
      await sperre.customStatement('COMMIT');
      await sperre.close();
      // Ist die Sperre fort, besteht die Datei.
      expect(await andere.unbeschaedigt(), isTrue);
    });

    test('weist SQLite die Datei mit einem Schaden ab, ist sie beschädigt – ohne Wurf',
        () async {
      // Keine Datenbank (SQLITE_NOTADB): Schon das Öffnen scheitert.
      File(pfad('notizen.sqlite')).writeAsStringSync('Das ist keine Datenbank. ' * 200);
      final fremd = AppDatenbank(NativeDatabase(File(pfad('notizen.sqlite'))));
      addTearDown(fremd.close);
      expect(await fremd.unbeschaedigt(), isFalse);
      expect(await fremd.unbeschaedigt(gruendlich: false), isFalse);

      // Eine zerstörte Seite, die schon das Öffnen liest (SQLITE_CORRUPT).
      await (await oeffne('a.sqlite')).close();
      await zerstoere('a.sqlite', 'einstellungen');
      final kaputt = AppDatenbank(NativeDatabase(File(pfad('a.sqlite'))));
      addTearDown(kaputt.close);
      expect(await kaputt.unbeschaedigt(), isFalse);
    });

    test('ob ein Fehler einen Schaden meldet, sagt der Code von SQLite darin', () {
      expect(AppDatenbank.meldetSchaden('SqliteException(11): database disk image is malformed'),
          isTrue);
      expect(AppDatenbank.meldetSchaden('SqliteException(26): file is not a database'), isTrue);
      // Erweiterte Codes tragen den Grundcode in den unteren acht Bits:
      // SQLITE_CORRUPT_INDEX (779).
      expect(AppDatenbank.meldetSchaden('SqliteException(779): corrupt index'), isTrue);
      // Auch verpackt, wie aus der Verbindung im Hintergrund.
      expect(
        AppDatenbank.meldetSchaden(
          Exception('Remote error: SqliteException(11): database disk image is malformed'),
        ),
        isTrue,
      );
      // Gesperrt (SQLITE_BUSY, SQLITE_LOCKED) und alles andere ist kein Schaden.
      expect(AppDatenbank.meldetSchaden('SqliteException(5): database is locked'), isFalse);
      expect(AppDatenbank.meldetSchaden('SqliteException(6): database table is locked'), isFalse);
      expect(AppDatenbank.meldetSchaden('SqliteException(517): database is locked'), isFalse);
      expect(AppDatenbank.meldetSchaden(const FileSystemException('weg')), isFalse);
      expect(AppDatenbank.meldetSchaden(StateError('zu')), isFalse);
    });
  });

  group('eine zweite Datei anhängen', () {
    test('ihre Tabellen sind unter dem genannten Namen zu lesen, danach ist sie wieder ab',
        () async {
      final db = await oeffne('a.sqlite');
      await (await oeffne('b.sqlite', planjahr: '2020')).close();

      final gelesen = await db.mitAngehaengter(pfad('b.sqlite'), (dort) async {
        expect(await angehaengt(db), ['main', dort]);
        return (await planjahr(db), await planjahr(db, dort));
      });
      expect(gelesen, ('2031', '2020'));
      expect(await angehaengt(db), ['main']);
    });

    test('scheitert die Arbeit, hängt die Datei trotzdem nicht mehr an', () async {
      final db = await oeffne('a.sqlite');
      await (await oeffne('b.sqlite', planjahr: '2020')).close();

      await expectLater(
        db.mitAngehaengter<void>(pfad('b.sqlite'), (_) async => throw StateError('gestört')),
        throwsStateError,
      );
      expect(await angehaengt(db), ['main']);
      // Der Name ist wieder frei.
      expect(await db.mitAngehaengter(pfad('b.sqlite'), (dort) => planjahr(db, dort)), '2020');
    });

    test('eine Datei, die es nicht gibt, entsteht dabei nicht', () async {
      final db = await oeffne('a.sqlite');
      var gelaufen = false;
      await expectLater(
        db.mitAngehaengter(pfad('fehlt.sqlite'), (_) async => gelaufen = true),
        throwsA(isA<FileSystemException>()),
      );
      expect(gelaufen, isFalse);
      expect(inhalt(), ['a.sqlite']);
      expect(await angehaengt(db), ['main']);
    });

    test('eine Datei, die keine Datenbank ist, bleibt, wie sie ist', () async {
      final db = await oeffne('a.sqlite');
      final text = 'Das ist keine Datenbank. ' * 200;
      File(pfad('notizen.sqlite')).writeAsStringSync(text);

      await expectLater(
        db.mitAngehaengter(pfad('notizen.sqlite'), (dort) => planjahr(db, dort)),
        throwsA(isA<Exception>()),
      );
      expect(await angehaengt(db), ['main']);
      expect(File(pfad('notizen.sqlite')).readAsStringSync(), text);
      expect(await planjahr(db), '2031');
    });

    test('ein Apostroph im Ordnernamen hindert nicht', () async {
      final db = await oeffne('a.sqlite');
      final unter = Directory(pfad("Petra's Daten"))..createSync();
      final andere = '${unter.path}${Platform.pathSeparator}b.sqlite';
      final dort = AppDatenbank(NativeDatabase(File(andere)));
      await dort.setzeEinstellung(Einstellung.planjahr, '2020');
      await dort.close();

      expect(await db.mitAngehaengter(andere, (name) => planjahr(db, name)), '2020');
    });
  });

  group('Kopie schreiben', () {
    test('die Kopie hat Inhalt und Stand der Datenbank, und nichts Vorläufiges bleibt liegen',
        () async {
      final db = await oeffne('a.sqlite');
      final ziel = pfad('kopie.sqlite');

      expect(await db.schreibeKopie(() => ziel), ziel);
      expect(inhalt(), ['a.sqlite', 'kopie.sqlite']);
      expect(AppDatenbank.standImKopf(ziel), AppDatenbank.schema);
      expect(await db.mitAngehaengter(ziel, (dort) => planjahr(db, dort)), '2031');
      // Die Kopie ist eine eigene Datei: Was danach geschieht, steht nicht in ihr.
      await db.setzeEinstellung(Einstellung.planjahr, '2032');
      expect(await db.mitAngehaengter(ziel, (dort) => planjahr(db, dort)), '2031');
    });

    test('eine vorhandene Datei wird nicht ersetzt', () async {
      final db = await oeffne('a.sqlite');
      final ziel = File(pfad('kopie.sqlite'))..writeAsStringSync('schon da');

      await expectLater(
        db.schreibeKopie(() => ziel.path),
        throwsA(isA<FileSystemException>()),
      );
      expect(ziel.readAsStringSync(), 'schon da');
      expect(inhalt(), ['a.sqlite', 'kopie.sqlite']);

      // Auch ein Ordner dieses Namens gilt als vergeben.
      final unter = Directory(pfad('ordner.sqlite'))..createSync();
      await expectLater(
        db.schreibeKopie(() => unter.path),
        throwsA(isA<FileSystemException>()),
      );
      expect(inhalt(), ['a.sqlite', 'kopie.sqlite', 'ordner.sqlite']);
      expect(unter.listSync(), isEmpty);
    });

    test('nach dem Schreiben wird der Name noch einmal erfragt – es gilt der dann genannte',
        () async {
      final db = await oeffne('a.sqlite');
      final namen = ['kopie.sqlite', 'kopie-2.sqlite'];
      var fragen = 0;

      final kopie = await db.schreibeKopie(() => pfad(namen[fragen++]));
      expect(fragen, 2);
      expect(kopie, pfad('kopie-2.sqlite'));
      expect(inhalt(), ['a.sqlite', 'kopie-2.sqlite']);
    });

    test('ohne freien Namen entsteht nichts', () async {
      final db = await oeffne('a.sqlite');
      await expectLater(db.schreibeKopie(() => null), throwsA(isA<FileSystemException>()));
      expect(inhalt(), ['a.sqlite']);

      // Auch wenn er erst vergeben ist, nachdem die Kopie geschrieben wurde.
      var fragen = 0;
      await expectLater(
        db.schreibeKopie(() => fragen++ == 0 ? pfad('kopie.sqlite') : null),
        throwsA(isA<FileSystemException>()),
      );
      expect(inhalt(), ['a.sqlite']);
    });

    test('eine Kopie mit anderem Stand als erwartet wird verworfen', () async {
      final db = await oeffne('a.sqlite');
      await expectLater(
        db.schreibeKopie(() => pfad('kopie.sqlite'), stand: AppDatenbank.schema - 1),
        throwsA(isA<FileSystemException>()
            .having((f) => f.message, 'message', contains('nicht den Stand'))),
      );
      expect(inhalt(), ['a.sqlite']);
    });

    test('ein eigener Rest von früher stört nicht und verschwindet', () async {
      final db = await oeffne('a.sqlite');
      final teil = '${pfad('kopie.sqlite')}.$pid.teil';
      File(teil).writeAsStringSync('angefangen');
      File('$teil-journal').writeAsStringSync('angefangen');

      await db.schreibeKopie(() => pfad('kopie.sqlite'));
      expect(inhalt(), ['a.sqlite', 'kopie.sqlite']);
      expect(AppDatenbank.standImKopf(pfad('kopie.sqlite')), AppDatenbank.schema);
    });

    test('auch eine Datenbank im Arbeitsspeicher lässt sich in eine Datei kopieren', () async {
      final db = AppDatenbank(NativeDatabase.memory());
      addTearDown(db.close);
      await db.setzeEinstellung(Einstellung.planjahr, '2031');

      final ziel = await db.schreibeKopie(() => pfad('kopie.sqlite'));
      expect(inhalt(), ['kopie.sqlite']);
      expect(AppDatenbank.standImKopf(ziel), AppDatenbank.schema);
      expect(await db.mitAngehaengter(ziel, (dort) => planjahr(db, dort)), '2031');
    });
  });
}
