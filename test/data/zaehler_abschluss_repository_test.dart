// Zähler abschließen und wieder öffnen.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  late AppDatenbank db;
  late ZaehlerRepository repo;
  late int strom;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
  final gestoert = throwsA(predicate((e) => '$e'.contains('gestört')));

  Matcher abgelehnt(String text) =>
      throwsA(isA<ZaehlerAbschlussUngueltig>().having((f) => '$f', 'Text', text));

  Future<int> lege(String name, {DateTime? beginn, double? stand, bool vorrat = false}) async =>
      repo.speichereZaehler(ZaehlerCompanion.insert(
        name: name,
        medium: 'Strom',
        istVorrat: Value(vorrat),
        abrechnungsbeginn: Value(beginn),
        standBeiBeginn: Value(stand),
        objektId: Value(await ersteWohnung(db)),
      ));

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZaehlerRepository(db);
    strom = await lege('Strom', beginn: tag(2026, 1, 1), stand: 44000);
  });
  tearDown(() => db.close());

  Future<ZaehlerZeile> zeile([int? id]) =>
      (db.select(db.zaehler)..where((z) => z.id.equals(id ?? strom))).getSingle();
  Future<List<(DateTime, double, String)>> staende() async => [
        for (final s in await repo.beobachteStaende().first) (s.datum, s.stand, s.notiz),
      ];
  Future<List<ZaehlerabrechnungZeile>> abrechnungen() => repo.beobachteAbrechnungen().first;
  Future<(DateTime?, double?)> beginn() async {
    final z = await zeile();
    return (z.abrechnungsbeginn, z.standBeiBeginn);
  }

  Future<void> schliesse({
    DateTime? am,
    String name = 'Strom (bis 30.11.2026)',
    double? stand = 47300,
    ({double? quote})? schluss,
  }) =>
      repo.schliesseZaehlerAb(
        id: strom,
        am: am ?? tag(2026, 11, 30),
        name: name,
        stand: stand,
        schlussabrechnung: schluss,
      );

  group('abschließen', () {
    test('ohne Stand entsteht keine Ablesung', () async {
      final vorher = await zeile();
      await schliesse(am: DateTime(2026, 11, 30, 18), stand: null);
      expect(
        await zeile(),
        vorher.copyWith(
          name: 'Strom (bis 30.11.2026)',
          abgeschlossenAm: Value(tag(2026, 11, 30)),
        ),
      );
      expect(await staende(), isEmpty);
      expect(await abrechnungen(), isEmpty);
    });

    test('mit Stand: eine neue Ablesung, eine vorhandene ändert nur ihren Stand', () async {
      await schliesse();
      expect(await staende(), [(tag(2026, 11, 30), 47300.0, 'letzter Stand')]);
      await repo.oeffneZaehlerWieder(strom);
      await db.customStatement(
          "UPDATE zaehlerstaende SET notiz = 'eigene', ablesart = 'versorger', stand2 = 5");
      final vorher = await db.select(db.zaehlerstaende).getSingle();
      await schliesse(stand: 47310);
      expect(await db.select(db.zaehlerstaende).getSingle(), vorher.copyWith(stand: 47310));
    });

    test('mit Schlussabrechnung bis zum letzten Tag, ohne Beträge', () async {
      await schliesse(schluss: (quote: 0.5));
      final a = (await abrechnungen()).single;
      expect((a.von, a.bis, a.anfangsstand, a.endstand, a.kosten, a.abschlaege, a.quote),
          (tag(2026, 1, 1), tag(2026, 11, 30), 44000.0, 47300.0, null, null, 0.5));
      expect(await staende(), [(tag(2026, 11, 30), 47300.0, 'Jahresabrechnung')]);
      // Es gibt kein nächstes Jahr.
      expect(await beginn(), (tag(2026, 1, 1), 44000.0));
    });

    test('ein belegter Name oder ein unmöglicher Tag schreibt nichts', () async {
      final gas = await lege('Gas');
      final vorher = await zeile();
      await expectLater(
        schliesse(name: 'Gas'),
        throwsA(isA<ZaehlernameVergeben>()
            .having((f) => f.zaehlerId, 'Zähler', gas)
            .having((f) => '$f', 'Text', 'Den Zähler „Gas“ gibt es schon.')),
      );
      await expectLater(
        repo.schliesseZaehlerAb(id: 99, am: tag(2026, 11, 30), name: 'x'),
        throwsA(isA<ZaehlerFehlt>()
            .having((f) => '$f', 'Text', 'Diesen Zähler gibt es nicht mehr.')),
      );
      await expectLater(schliesse(am: tag(2025, 12, 30)),
          abgelehnt('Strom: Das Abrechnungsjahr beginnt erst am 01.01.2026'));
      // Ohne Stand oder ohne einen einzigen Tag gibt es nichts abzurechnen.
      await expectLater(schliesse(stand: null, schluss: (quote: null)), throwsArgumentError);
      await expectLater(
          schliesse(am: tag(2025, 12, 31), schluss: (quote: null)), throwsArgumentError);
      expect(await zeile(), vorher);
      expect(await staende(), isEmpty);
      // Der Tag vor dem Beginn geht: Bis dahin ist abgerechnet.
      await schliesse(am: tag(2025, 12, 31), stand: null);
      expect((await zeile()).abgeschlossenAm, tag(2025, 12, 31));
    });

    test('ein zweites Mal wird abgelehnt und schreibt nichts', () async {
      await schliesse(schluss: (quote: null));
      final vorher = await zeile();
      final abgerechnet = await abrechnungen();
      final abgelesen = await staende();
      for (final am in [tag(2026, 11, 30), tag(2026, 12, 5)]) {
        await expectLater(
          schliesse(am: am, name: 'Strom', stand: 47500, schluss: (quote: null)),
          abgelehnt('Strom (bis 30.11.2026): Schon abgeschlossen am 30.11.2026'),
        );
      }
      expect(await zeile(), vorher);
      expect(await abrechnungen(), abgerechnet);
      expect(await staende(), abgelesen);
    });

    test('scheitert die Schlussabrechnung, läuft der Zähler weiter', () async {
      final vorher = await zeile();
      await db.customStatement('CREATE TRIGGER s BEFORE INSERT ON zaehlerabrechnungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(schliesse(schluss: (quote: null)), gestoert);
      expect(await zeile(), vorher);
      expect(await staende(), isEmpty);
    });
  });

  group('wieder öffnen', () {
    test('holt das nächste Jahr nach und kürzt den Namen', () async {
      await schliesse(schluss: (quote: null));
      await repo.oeffneZaehlerWieder(strom);
      expect(await beginn(), (tag(2026, 12, 1), 47300.0));
      final z = await zeile();
      expect((z.name, z.abgeschlossenAm), ('Strom', null));
      // Noch einmal geschieht nichts.
      await repo.oeffneZaehlerWieder(strom);
      expect(await zeile(), z);
      await expectLater(repo.oeffneZaehlerWieder(99), throwsA(isA<ZaehlerFehlt>()));
    });

    test('auch nach einer später festgehaltenen Schlussabrechnung', () async {
      await schliesse(stand: null);
      await repo.speichereAbrechnung(
        zaehlerId: strom,
        von: tag(2026, 1, 1),
        bis: tag(2026, 12, 31),
        anfangsstand: 44000,
        endstand: 47300,
      );
      expect(await beginn(), (tag(2026, 1, 1), 44000.0), reason: 'er ist abgeschlossen');
      await repo.oeffneZaehlerWieder(strom);
      expect(await beginn(), (tag(2027, 1, 1), 47300.0));
    });

    test('ohne Abrechnung bleibt der Beginn', () async {
      await schliesse();
      await repo.oeffneZaehlerWieder(strom);
      expect(await beginn(), (tag(2026, 1, 1), 44000.0));
    });

    test('ein belegter Name, ein anderer Tag und ein eigener Name bleiben', () async {
      await schliesse();
      final neu = await lege('Strom');
      await repo.oeffneZaehlerWieder(strom);
      expect((await zeile()).name, 'Strom (bis 30.11.2026)');
      await repo.loescheZaehler(neu);
      for (final name in ['Strom (bis 29.11.2026)', 'Alter Zähler', ' (bis 30.11.2026)']) {
        await schliesse(name: name, stand: null);
        await repo.oeffneZaehlerWieder(strom);
        expect((await zeile()).name, name);
      }
    });
  });

  group('eine Berichtigung nach dem Abschließen zieht den Beginn mit', () {
    late int abrechnung;
    setUp(() async {
      await repo.speichereAbrechnung(
        zaehlerId: strom,
        von: tag(2026, 1, 1),
        bis: tag(2026, 12, 31),
        anfangsstand: 1000,
        endstand: 1600,
      );
      abrechnung = (await abrechnungen()).single.id;
      await schliesse(am: tag(2026, 12, 31), stand: null);
      expect(await beginn(), (tag(2027, 1, 1), 1600.0));
    });

    Future<void> berichtige(DateTime bis, double endstand) => repo.speichereAbrechnung(
          zaehlerId: strom,
          von: tag(2026, 1, 1),
          bis: bis,
          anfangsstand: 1000,
          endstand: endstand,
          id: abrechnung,
        );
    Future<void> pruefe(DateTime tag, double stand) async {
      expect(await beginn(), (tag, stand));
      await repo.oeffneZaehlerWieder(strom);
      expect(await beginn(), (tag, stand));
    }

    test('Endstand', () async {
      await berichtige(tag(2026, 12, 31), 1610);
      await pruefe(tag(2027, 1, 1), 1610);
    });
    test('früheres Ende', () async {
      await berichtige(tag(2026, 12, 15), 1560);
      await pruefe(tag(2026, 12, 16), 1560);
    });
    test('nachgetragener Tausch', () async {
      final s = (await repo.beobachteStaende().first).single;
      await repo.speichereStand(
          zaehlerId: strom, datum: s.datum, stand: s.stand, neuerStand: 5, id: s.id);
      await pruefe(tag(2027, 1, 1), 5);
    });
  });

  group('mit der Wohnung abschließen', () {
    test('nur der letzte Tag, und nur bei denen, die noch laufen', () async {
      final gas = await lege('Gas');
      final oel = await lege('Heizöl', vorrat: true);
      await repo.speichereStand(zaehlerId: strom, datum: tag(2026, 11, 30), stand: 1);
      await repo.schliesseZaehlerAb(id: gas, am: tag(2026, 6, 30), name: 'Gas');
      final vorher = await zeile();
      await repo.schliesseZaehlerMitWohnung([strom, gas, oel], DateTime(2026, 11, 30, 9));
      expect(await zeile(), vorher.copyWith(abgeschlossenAm: Value(tag(2026, 11, 30))));
      expect((await zeile(gas)).abgeschlossenAm, tag(2026, 6, 30));
      expect((await zeile(oel)).abgeschlossenAm, tag(2026, 11, 30));
      expect(await staende(), [(tag(2026, 11, 30), 1.0, '')]);
    });

    test('jeder Grund nennt den Zähler, die Ablesung zuerst', () async {
      final oel = await lege('Heizöl', vorrat: true);
      Future<void> scheitert(int id, DateTime am, String text) =>
          expectLater(repo.schliesseZaehlerMitWohnung([id], am), abgelehnt(text));

      await scheitert(
          strom, tag(2025, 12, 30), 'Strom: Das Abrechnungsjahr beginnt erst am 01.01.2026');
      await repo.speichereLieferung(
          zaehlerId: oel, datum: tag(2027, 1, 5), menge: 1, betrag: 1);
      await scheitert(
          oel, tag(2026, 12, 31), 'Heizöl: Danach gibt es noch eine Lieferung (05.01.2027)');
      await repo.speichereStand(zaehlerId: oel, datum: tag(2027, 1, 6), stand: 1);
      await scheitert(
          oel, tag(2026, 12, 31), 'Heizöl: Danach gibt es noch eine Ablesung (06.01.2027)');
      await expectLater(repo.schliesseZaehlerMitWohnung([99], tag(2026, 12, 31)),
          throwsA(isA<ZaehlerFehlt>()));
    });

    test('scheitert der zweite, ist auch der erste nicht geschrieben', () async {
      final gas = await lege('Gas', beginn: tag(2027, 1, 1), stand: 1);
      final aufruf = db.transaction(() async {
        await (db.update(db.objekte)).write(const ObjekteCompanion(name: Value('neu')));
        await repo.schliesseZaehlerMitWohnung([strom, gas], tag(2026, 11, 30));
      });
      await expectLater(
          aufruf, abgelehnt('Gas: Das Abrechnungsjahr beginnt erst am 01.01.2027'));
      expect((await zeile()).abgeschlossenAm, null);
      expect((await db.select(db.objekte).getSingle()).name, 'Wohnung');
    });
  });
}
