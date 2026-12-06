import 'dart:io';

import 'package:finanzplanung/app/datendateien.dart';
import 'package:finanzplanung/app/speicherort.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory ordner;

  final jetzt = DateTime(2026, 12, 3, 9, 30);
  final dateien = Datendateien(uhr: () => jetzt);

  String pfad(String name) => '${ordner.path}${Platform.pathSeparator}$name';

  /// Legt die Datei [name] in den Testordner; [alter]: so lange vor der Uhr
  /// des Tests wurde sie zuletzt geändert.
  File lege(String name, {Duration? alter}) {
    final datei = File(pfad(name))..writeAsStringSync(name);
    if (alter != null) datei.setLastModifiedSync(jetzt.subtract(alter));
    return datei;
  }

  /// Was im Testordner liegt, nach Namen geordnet.
  List<String> inhalt() =>
      [for (final eintrag in ordner.listSync()) Datendateien.nameVon(eintrag.path)]..sort();

  Datendatei? erkenne(String name) => Datendateien.erkenne(File(name));

  String vorUpdate(int stand, String tag, [int? nr]) =>
      'finanzplanung-vor-update-schema$stand-$tag${nr == null ? '' : '-$nr'}.sqlite';

  String sicherung(String zeit, [int? nr]) =>
      'finanzplanung-sicherung-$zeit${nr == null ? '' : '-$nr'}.sqlite';

  String vorWiederherstellung(String zeit, [int? nr]) =>
      'finanzplanung-vor-wiederherstellung-$zeit${nr == null ? '' : '-$nr'}.sqlite';

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung_datendateien'));
  tearDown(() => ordner.deleteSync(recursive: true));

  group('Erkennen', () {
    test('jede Art hat ihren Namen – mit Tag, Stand und laufender Nummer', () {
      final archiv = erkenne('finanzplanung-archiv-2025.sqlite')!;
      expect(archiv.art, Dateiart.jahresarchiv);
      expect(archiv.zeitpunkt, DateTime(2025, 12, 31));
      expect(archiv.stand, isNull);
      expect(archiv.nummer, 1);
      expect(erkenne('finanzplanung-archiv-2025-2.sqlite')!.nummer, 2);

      final kopie = erkenne(vorUpdate(14, '2026-12-03'))!;
      expect(kopie.art, Dateiart.vorUpdate);
      expect(kopie.zeitpunkt, DateTime(2026, 12, 3));
      expect(kopie.stand, 14);
      expect(kopie.nummer, 1);
      expect(kopie.name, vorUpdate(14, '2026-12-03'));
      expect(erkenne(vorUpdate(9, '2026-01-31', 3))!.nummer, 3);
      expect(erkenne(vorUpdate(9, '2026-01-31', 3))!.stand, 9);

      final ersetzt = erkenne('finanzplanung-ersetzt-2026-12-03-2.sqlite')!;
      expect(ersetzt.art, Dateiart.ersetzt);
      expect(ersetzt.zeitpunkt, DateTime(2026, 12, 3));
      expect(ersetzt.nummer, 2);

      final jahresende = erkenne('finanzplanung-jahresende-2026.sqlite')!;
      expect(jahresende.art, Dateiart.jahresende);
      expect(jahresende.zeitpunkt, DateTime(2026, 12, 31));
      expect(jahresende.stand, isNull);
      expect(jahresende.nummer, 1);
      expect(erkenne('finanzplanung-jahresende-2026-3.sqlite')!.nummer, 3);
    });

    test('den Namen zum Jahresende vergibt der Baustein selbst – und erkennt ihn wieder', () {
      expect(Datendateien.jahresendname(2026), 'finanzplanung-jahresende-2026.sqlite');
      expect(
        Datendateien.jahresendname(2026, nummer: 2),
        'finanzplanung-jahresende-2026-2.sqlite',
      );
      for (final nummer in [1, 2, 12]) {
        final erkannt = erkenne(Datendateien.jahresendname(2031, nummer: nummer))!;
        expect(
          (erkannt.art, erkannt.zeitpunkt, erkannt.nummer),
          (Dateiart.jahresende, DateTime(2031, 12, 31), nummer),
        );
      }
    });

    test('Sicherungen und Stände vor dem Wiederherstellen tragen Tag und Uhrzeit', () {
      final gesichert = erkenne(sicherung('2026-12-03-081205'))!;
      expect(gesichert.art, Dateiart.sicherung);
      expect(gesichert.zeitpunkt, DateTime(2026, 12, 3, 8, 12, 5));
      expect(gesichert.stand, isNull);
      expect(gesichert.nummer, 1);
      expect(erkenne(sicherung('2026-12-03-081205', 2))!.nummer, 2);
      expect(erkenne(sicherung('2026-12-03-000000'))!.zeitpunkt, DateTime(2026, 12, 3));
      expect(erkenne(sicherung('2026-12-03-235959'))!.zeitpunkt, DateTime(2026, 12, 3, 23, 59, 59));

      final beiseite = erkenne(vorWiederherstellung('2026-02-28-193000', 3))!;
      expect(beiseite.art, Dateiart.vorWiederherstellung);
      expect(beiseite.zeitpunkt, DateTime(2026, 2, 28, 19, 30));
      expect(beiseite.nummer, 3);
    });

    test('den Namen mit Uhrzeit vergibt der Baustein selbst – und erkennt ihn wieder', () {
      final zeit = DateTime(2026, 3, 7, 9, 5, 1);
      expect(Datendateien.zeitname(Dateiart.sicherung, zeit), sicherung('2026-03-07-090501'));
      expect(
        Datendateien.zeitname(Dateiart.sicherung, zeit, nummer: 2),
        sicherung('2026-03-07-090501', 2),
      );
      expect(
        Datendateien.zeitname(Dateiart.vorWiederherstellung, zeit),
        vorWiederherstellung('2026-03-07-090501'),
      );
      for (final art in [Dateiart.sicherung, Dateiart.vorWiederherstellung]) {
        for (final nummer in [1, 2, 12]) {
          final erkannt = erkenne(Datendateien.zeitname(art, zeit, nummer: nummer))!;
          expect((erkannt.art, erkannt.zeitpunkt, erkannt.nummer), (art, zeit, nummer));
        }
      }
      // Die anderen Arten tragen nur den Tag oder das Jahr.
      for (final art in [
        Dateiart.jahresarchiv,
        Dateiart.vorUpdate,
        Dateiart.ersetzt,
        Dateiart.jahresende,
      ]) {
        expect(() => Datendateien.zeitname(art, zeit), throwsArgumentError, reason: '$art');
      }
    });

    test('es zählt der Dateiname, nicht der Ordner davor', () {
      final datei = File(pfad('finanzplanung-archiv-2025.sqlite'));
      final erkannt = Datendateien.erkenne(datei)!;
      expect(erkannt.pfad, datei.path);
      expect(erkannt.name, 'finanzplanung-archiv-2025.sqlite');
      expect(Datendateien.nameVon(r'D:\Finanzdaten/unter\datei.sqlite'), 'datei.sqlite');
      expect(Datendateien.nameVon('datei.sqlite'), 'datei.sqlite');
    });

    test('die Namen, die die App vergibt, werden erkannt', () {
      final tag = DateTime(2026, 2, 7);
      for (var nr = 1; nr <= AppDatenbank.kopienJeTag; nr++) {
        final kopie = File(AppDatenbank.umstellungskopie(ordner.path, 14, tag)!);
        final erkannt = Datendateien.erkenne(kopie)!;
        expect(erkannt.art, Dateiart.vorUpdate);
        expect((erkannt.stand, erkannt.zeitpunkt, erkannt.nummer), (14, tag, nr));
        kopie.writeAsStringSync('belegt');
      }

      final dienst = Speicherortdienst(standardordner: () async => ordner.path, uhr: () => jetzt);
      final ersetzt = erkenne(dienst.ersetztName(ordner.path))!;
      expect(ersetzt.art, Dateiart.ersetzt);
      expect(ersetzt.zeitpunkt, DateTime(2026, 12, 3));

      expect(Datendateien.datenbank, datenbankdatei);
      expect(erkenne(datenbankdatei), isNull);
    });

    test('was nur ähnlich heißt, gehört nicht dazu', () {
      for (final name in [
        'finanzplanung-archiv-2025.sqlite.bak',
        'finanzplanung-archiv-alt.sqlite',
        'finanzplanung-archiv-2025-alt.sqlite',
        'meine-finanzplanung-archiv-2025.sqlite',
        'finanzplanung-vor-update-2026-12-03.sqlite',
        'finanzplanung-vor-update-schema14-2026-12-03.sqlite-journal',
        'finanzplanung-vor-update-schema14-2026-12-03 (1).sqlite',
        // Tage, die es nicht gibt.
        vorUpdate(14, '2026-13-01'),
        vorUpdate(14, '2026-02-30'),
        'finanzplanung-ersetzt-2026-00-10.sqlite',
        'finanzplanung-ersetzt.sqlite',
        // Ohne Uhrzeit, mit halber und mit einer, die es nicht gibt.
        'finanzplanung-sicherung-2026-12-03.sqlite',
        'finanzplanung-sicherung-2026-12-03-0812.sqlite',
        sicherung('2026-12-03-240000'),
        sicherung('2026-12-03-086000'),
        sicherung('2026-12-03-081260'),
        sicherung('2026-02-30-081200'),
        'finanzplanung-sicherung-2026-12-03-081205.sqlite-journal',
        'finanzplanung-sicherung-2026-12-03-081205 - Kopie.sqlite',
        'meine-finanzplanung-sicherung-2026-12-03-081205.sqlite',
        'finanzplanung-sicherung.sqlite',
        vorWiederherstellung('2026-13-03-081200'),
        'finanzplanung-vor-wiederherstellung-2026-12-03.sqlite',
        'finanzplanung-jahresende.sqlite',
        'finanzplanung-jahresende-26.sqlite',
        'finanzplanung-jahresende-2026-12-31.sqlite',
        'finanzplanung-jahresende-2026-alt.sqlite',
        'finanzplanung-jahresende-2026.sqlite-journal',
        'finanzplanung-jahresende-2026 (1).sqlite',
        'meine-finanzplanung-jahresende-2026.sqlite',
        'notizen.txt',
      ]) {
        expect(erkenne(name), isNull, reason: name);
      }
    });

    test('der Rest einer angefangenen Kopie trägt den Namen seines Ziels', () {
      for (final name in [
        '${vorUpdate(14, '2026-12-03')}.4711.teil',
        '${vorUpdate(14, '2026-12-03', 2)}.4711.teil-journal',
        'finanzplanung-archiv-2025.sqlite.1.teil',
        'finanzplanung-ersetzt-2026-12-03.sqlite.20.teil',
        'finanzplanung-jahresende-2026.sqlite.4711.teil',
        '$datenbankdatei.4711.teil',
        '$datenbankdatei.4711.teil-journal',
        '${sicherung('2026-12-03-081205')}.4711.teil',
        '${vorWiederherstellung('2026-12-03-081205', 2)}.4711.teil-journal',
      ]) {
        expect(Datendateien.istRest(name), isTrue, reason: name);
      }
      for (final name in [
        'notizen.sqlite.4711.teil',
        'finanzplanung-vor-update-kaputt.sqlite.4711.teil',
        // Ohne Prozessnummer hat ihn nicht die App so genannt.
        '${vorUpdate(14, '2026-12-03')}.teil',
        '${vorUpdate(14, '2026-12-03')}.4711.teil.txt',
        '$datenbankdatei-journal',
        datenbankdatei,
        vorUpdate(14, '2026-12-03'),
      ]) {
        expect(Datendateien.istRest(name), isFalse, reason: name);
      }
    });
  });

  group('Auflisten', () {
    test('die neueste zuerst – nach Tag, Stand und Nummer aus dem Namen', () {
      // Die Änderungszeit läuft genau andersherum: Auf sie kommt es nicht an.
      final erwartet = [
        vorUpdate(15, '2026-12-03'),
        vorUpdate(14, '2026-12-03', 2),
        vorUpdate(14, '2026-12-03'),
        vorUpdate(14, '2026-12-01'),
        vorUpdate(13, '2026-11-30'),
      ];
      for (final (i, name) in erwartet.indexed) {
        lege(name, alter: Duration(days: 10 - i));
      }
      lege('finanzplanung-archiv-2025.sqlite');
      lege('finanzplanung-ersetzt-2026-12-02.sqlite');
      lege(datenbankdatei);
      lege('notizen.txt');
      lege('${vorUpdate(14, '2026-12-03', 3)}.4711.teil');
      Directory(pfad(vorUpdate(16, '2026-12-03'))).createSync();

      expect(
        [for (final datei in dateien.liste(ordner.path, art: Dateiart.vorUpdate)) datei.name],
        erwartet,
      );
      expect([for (final datei in dateien.liste(ordner.path)) datei.name], [
        ...erwartet.take(3),
        'finanzplanung-ersetzt-2026-12-02.sqlite',
        ...erwartet.skip(3),
        'finanzplanung-archiv-2025.sqlite',
      ]);
      expect(dateien.liste(ordner.path, art: Dateiart.jahresarchiv), hasLength(1));
    });

    test('Sicherungen stehen nach ihrer Uhrzeit, vor dem, was nur den Tag nennt', () {
      final erwartet = [
        sicherung('2026-12-03-190000'),
        vorWiederherstellung('2026-12-03-120000'),
        sicherung('2026-12-03-081205', 2),
        sicherung('2026-12-03-081205'),
        vorUpdate(14, '2026-12-03'),
        sicherung('2026-12-02-235959'),
        'finanzplanung-ersetzt-2026-12-02.sqlite',
        sicherung('2026-11-30-070000'),
      ];
      // Die Änderungszeit läuft wieder andersherum.
      for (final (i, name) in erwartet.indexed) {
        lege(name, alter: Duration(days: 10 - i));
      }

      expect([for (final datei in dateien.liste(ordner.path)) datei.name], erwartet);
      expect(
        [for (final datei in dateien.liste(ordner.path, art: Dateiart.sicherung)) datei.name],
        [for (final name in erwartet) if (name.contains('-sicherung-')) name],
      );
      expect(dateien.liste(ordner.path, art: Dateiart.vorWiederherstellung), hasLength(1));
    });

    test('ein Ordner, den es nicht gibt, hat keine', () {
      expect(dateien.liste(pfad('fehlt')), isEmpty);
    });
  });

  group('Aufräumen', () {
    test('von den Kopien vor Updates bleiben die letzten drei', () {
      final namen = [
        vorUpdate(13, '2026-11-30'),
        vorUpdate(14, '2026-12-01'),
        vorUpdate(14, '2026-12-03'),
        vorUpdate(14, '2026-12-03', 2),
        vorUpdate(15, '2026-12-03'),
      ];
      // Die älteste wurde zuletzt angefasst – etwa von einem Cloud-Abgleich.
      for (final (i, name) in namen.indexed) {
        lege(name, alter: Duration(hours: i));
      }

      dateien.raeumeAuf(ordner.path);
      expect(inhalt(), namen.skip(2).toList()..sort());

      // Ein zweites Mal ändert nichts mehr.
      dateien.raeumeAuf(ordner.path);
      expect(inhalt(), hasLength(3));
    });

    test('ein geschützter Name bleibt in jedem Fall', () {
      final namen = [for (var tag = 1; tag <= 5; tag++) vorUpdate(14, '2026-11-0$tag')];
      namen.forEach(lege);

      dateien.raeumeAuf(ordner.path, geschuetzt: {namen.first});
      expect(inhalt(), [namen[0], namen[2], namen[3], namen[4]]);
    });

    test('liegen gebliebene Reste verschwinden nach einem Tag, frische bleiben', () {
      final kopie = vorUpdate(14, '2026-12-01');
      const alt = Duration(days: 1, minutes: 1);
      const frisch = Duration(hours: 23);
      lege('$kopie.4711.teil', alter: alt);
      lege('$kopie.4711.teil-journal', alter: alt);
      lege('$datenbankdatei.4711.teil', alter: alt);
      lege('finanzplanung-archiv-2025.sqlite.12.teil', alter: alt);
      final frische = [
        lege('$kopie.4712.teil', alter: frisch),
        lege('$kopie.4712.teil-journal', alter: frisch),
        lege('$datenbankdatei.4712.teil', alter: const Duration(minutes: 10)),
      ];
      // Sieht nur so aus wie ein Rest.
      lege('notizen.sqlite.4711.teil', alter: alt);
      lege('$kopie.teil', alter: alt);
      final verzeichnis = Directory(pfad('${vorUpdate(14, '2026-12-02')}.4711.teil'))
        ..createSync();
      lege(kopie, alter: alt);
      lege(datenbankdatei, alter: alt);

      dateien.raeumeAuf(ordner.path);

      expect(inhalt(), [
        datenbankdatei,
        ...frische.map((datei) => Datendateien.nameVon(datei.path)),
        Datendateien.nameVon(verzeichnis.path),
        kopie,
        '$kopie.teil',
        'notizen.sqlite.4711.teil',
      ]..sort());
    });

    test('Jahresarchive, Stände zum Jahresende, ersetzte Datenbanken und fremde Dateien bleiben '
        'liegen', () {
      final namen = [
        for (var jahr = 2019; jahr <= 2025; jahr++) 'finanzplanung-archiv-$jahr.sqlite',
        'finanzplanung-archiv-2025-2.sqlite',
        for (var jahr = 2019; jahr <= 2025; jahr++) Datendateien.jahresendname(jahr),
        Datendateien.jahresendname(2025, nummer: 2),
        for (var tag = 1; tag <= 5; tag++) 'finanzplanung-ersetzt-2026-11-0$tag.sqlite',
        'finanzplanung-vor-update-alt.sqlite',
        'finanzplanung-sicherung-2026-12-03.sqlite',
        'finanzplanung-sicherung-2026-12-03-081205 - Kopie.sqlite',
        'finanzplanung-vor-wiederherstellung-alt.sqlite',
        'finanzplanung-vor-update-schema14-2026-12-03.sqlite.bak',
        datenbankdatei,
        '$datenbankdatei-journal',
        merkdatei,
        'aktualisierung.json',
        'notizen.txt',
      ];
      for (final name in namen) {
        lege(name, alter: const Duration(days: 400));
      }

      dateien.raeumeAuf(ordner.path);
      expect(inhalt(), namen..sort());

      // Auch dann, wenn die App alles andere wegräumt, was sie kennt.
      expect(Datendateien.behalten.keys, isNot(contains(Dateiart.jahresende)));
      dateien.raeumeAuf(ordner.path, behalten: {
        for (final art in [Dateiart.sicherung, Dateiart.vorUpdate, Dateiart.vorWiederherstellung])
          art: 0,
      });
      expect(inhalt(), namen);
    });

    test('von den Ständen vor dem Wiederherstellen bleiben die letzten drei', () {
      final namen = [
        for (var stunde = 1; stunde <= 5; stunde++)
          vorWiederherstellung('2026-12-03-0${stunde}0000'),
      ];
      namen.forEach(lege);

      dateien.raeumeAuf(ordner.path);
      expect(inhalt(), namen.skip(2).toList());
    });

    test('Sicherungen bleiben liegen, solange keine Zahl für sie genannt ist', () {
      final namen = [for (var tag = 10; tag <= 30; tag++) sicherung('2026-11-$tag-081200')];
      for (final name in namen) {
        lege(name, alter: const Duration(days: 400));
      }

      dateien.raeumeAuf(ordner.path);
      expect(inhalt(), namen);

      dateien.raeumeAuf(ordner.path, behalten: {Dateiart.sicherung: 14});
      expect(inhalt(), namen.skip(7).toList());

      // Auch die mit laufender Nummer zählen einzeln, die neueste zuerst.
      lege(sicherung('2026-11-30-081200', 2));
      dateien.raeumeAuf(ordner.path, behalten: {Dateiart.sicherung: 2});
      expect(inhalt(), [sicherung('2026-11-30-081200', 2), sicherung('2026-11-30-081200')]);
    });

    test('mit einer Datei verschwinden ihre Begleiter – und nur ihre', () {
      final namen = [
        for (var stunde = 1; stunde <= 4; stunde++)
          vorWiederherstellung('2026-12-03-0${stunde}0000'),
      ];
      namen.forEach(lege);
      for (final endung in Datendateien.begleiter) {
        lege('${namen.first}$endung');
        lege('${namen.last}$endung');
        lege('$datenbankdatei$endung');
      }
      lege('${namen.first}.bak');

      dateien.raeumeAuf(ordner.path);
      expect(inhalt(), [
        ...namen.skip(1),
        for (final endung in Datendateien.begleiter) '${namen.last}$endung',
        '${namen.first}.bak',
        for (final endung in Datendateien.begleiter) '$datenbankdatei$endung',
      ]..sort());
    });

    test('wie viele bleiben, lässt sich je Art vorgeben', () {
      final archive = [
        for (var jahr = 2022; jahr <= 2025; jahr++) 'finanzplanung-archiv-$jahr.sqlite',
      ];
      final kopien = [for (var tag = 1; tag <= 4; tag++) vorUpdate(14, '2026-12-0$tag')];
      [...archive, ...kopien].forEach(lege);

      dateien.raeumeAuf(ordner.path, behalten: {Dateiart.jahresarchiv: 1});
      // Eine Art, die nicht genannt ist, bleibt unberührt.
      expect(inhalt(), [archive.last, ...kopien]);

      dateien.raeumeAuf(ordner.path, behalten: {Dateiart.vorUpdate: 0});
      expect(inhalt(), [archive.last]);
    });

    test('was sich nicht löschen lässt, bleibt liegen', () {
      final namen = [for (var tag = 1; tag <= 5; tag++) vorUpdate(14, '2026-11-0$tag')];
      namen.forEach(lege);
      // Eine geöffnete Datei gibt Windows nicht zum Löschen frei.
      final griff = File(pfad(namen[0])).openSync();
      try {
        dateien.raeumeAuf(ordner.path);
      } finally {
        griff.closeSync();
      }
      expect(inhalt(), [namen[0], namen[2], namen[3], namen[4]]);
    }, testOn: 'windows');

    test('ein Ordner, den es nicht gibt, stört nicht', () {
      dateien.raeumeAuf(pfad('fehlt'));
      expect(Directory(pfad('fehlt')).existsSync(), isFalse);
    });

    test('Dateien aus der Zukunft verdrängen die jüngsten bis jetzt nicht', () {
      final bisher = [for (var tag = 26; tag <= 30; tag++) sicherung('2026-11-$tag-080000')];
      bisher.forEach(lege);
      // Ohne sie bleiben genau so viele, wie genannt.
      dateien.raeumeAuf(ordner.path, behalten: {Dateiart.sicherung: 3});
      expect(inhalt(), bisher.skip(2).toList());

      // Lief die Uhr einmal vor, bleiben die Dateien von damals liegen, bis
      // die Uhr sie einholt – und die jüngsten bis jetzt ebenso.
      final spaeter = [for (var tag = 10; tag <= 12; tag++) sicherung('2027-01-$tag-080000')];
      final neu = [sicherung('2026-12-02-080000'), sicherung('2026-12-03-080000')];
      [...spaeter, ...neu].forEach(lege);
      dateien.raeumeAuf(ordner.path, behalten: {Dateiart.sicherung: 3});
      expect(inhalt(), [bisher.last, ...neu, ...spaeter]);
    });
  });
}
