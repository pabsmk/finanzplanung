import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/data/wohnungen_repository.dart' show WohnungFehlt;
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

DateTime _uhr() => DateTime.utc(2026, 12, 23, 9);

final _heute = DateTime.utc(2026, 12, 23);

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late NebenkostenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
    repo = NebenkostenRepository(db);
  });
  tearDown(() => db.close());

  Future<NebenkosteneckdatenZeile> eckdaten([int id = 1]) =>
      (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).getSingle();

  /// Legt eine Abrechnung über ein Kalenderjahr an; ohne [wohnung] zur einzigen.
  Future<int> lege({
    int jahr = 2025,
    int? wohnung,
    Abrechnungsart art = Abrechnungsart.beides,
    Kostenartenwahl kostenarten = Kostenartenwahl.keine,
    DateTime? von,
    DateTime? bis,
    int? alteNummer,
  }) async =>
      repo.legeAbrechnungAn(
        wohnungId: wohnung ?? await ersteWohnung(db),
        art: art,
        zeitraum: (von: von ?? tag(jahr, 1, 1), bis: bis ?? tag(jahr, 12, 31)),
        kostenarten: kostenarten,
        alteNummer: alteNummer,
        am: _heute,
      );

  Future<int> wohnungAnlegen(ObjekteCompanion daten) => db.into(db.objekte).insert(daten);

  Future<int> position(int eckdatenId, String kostenart, double kosten) =>
      repo.speicherePosition(
        NebenkostenpositionenCompanion.insert(
          kostenart: kostenart,
          schluessel: 'Personen',
          kostenHaus: Value(kosten),
        ),
        eckdatenId: eckdatenId,
      );

  /// Kostenarten, zu denen es noch keine Eckdaten gibt – so standen sie früher in
  /// der Datenbank.
  Future<int> ohneEckdaten() =>
      db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
            kostenart: 'Müllabfuhr',
            schluessel: 'Personen',
            kostenHaus: const Value(240),
          ));

  Future<List<NebenkosteneckdatenZeile>> alleEckdaten() =>
      (db.select(db.nebenkosteneckdaten)..orderBy([(e) => OrderingTerm(expression: e.id)]))
          .get();

  Future<List<NebenkostenpositionZeile>> positionen([int id = 1]) =>
      (db.select(db.nebenkostenpositionen)
            ..where((p) => p.eckdatenId.equals(id))
            ..orderBy([(p) => OrderingTerm(expression: p.id)]))
          .get();

  test('zwei Abrechnungen: Jede hat eigene Eckdaten, die sich stückweise ändern lassen', () async {
    expect(await repo.beobachteAbrechnungen().first, isEmpty);
    final eins = await lege();
    final zwei = await lege(jahr: 2026);
    expect((eins, zwei), (1, 2));

    await repo.speichereEckdaten(
      eins,
      const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(340), personen: Value(3)),
    );
    await repo.speichereEckdaten(
      eins,
      const NebenkosteneckdatenCompanion(wohnflaeche: Value(85)),
    );
    final [a, b] = (await repo.beobachteAbrechnungen().first).cast<LesbareEckdaten>();
    expect(
      (a.zeile.vorauszahlungMonat, a.zeile.personen, a.zeile.wohnflaeche, a.zeile.bis),
      (340, 3, 85, tag(2025, 12, 31)),
    );
    // Nicht genannte Felder starten mit ihren Vorgaben.
    expect(
      (b.zeile.wohnform, b.zeile.art, b.zeile.personen, b.zeile.einheiten,
          b.zeile.vorauszahlungMonat, b.zeile.erhaltenAm),
      ('Miete', 'beides', 1, 1, 0, null),
    );
  });

  test('Kostenarten: anlegen mit Vorgaben, ändern, löschen – je Abrechnung', () async {
    final eins = await lege();
    final zwei = await lege(jahr: 2026);
    final grundsteuer = await position(eins, 'Grundsteuer', 3200);
    final aufzug = await position(zwei, 'Aufzug', 0);
    var liste = await repo.beobachtePositionen().first;
    expect(
      liste.map((p) => (p.kostenart, p.umlagefaehig, p.art35a, p.vorjahrAnteil, p.eckdatenId)),
      [('Grundsteuer', true, '–', null, eins), ('Aufzug', true, '–', null, zwei)],
    );

    const daten =
        NebenkostenpositionenCompanion(umlagefaehig: Value(false), kostenHaus: Value(800));
    expect(await repo.speicherePosition(daten, eckdatenId: zwei, id: aufzug), aufzug);
    // Eine Kostenart der anderen Abrechnung ändert dieser Weg nicht.
    await expectLater(
      repo.speicherePosition(daten, eckdatenId: zwei, id: grundsteuer),
      throwsStateError,
    );
    await expectLater(
      repo.speicherePosition(daten, eckdatenId: 9),
      throwsA(isA<AbrechnungFehlt>()),
    );
    await repo.loeschePosition(grundsteuer);
    liste = await repo.beobachtePositionen().first;
    expect(
      (liste.single.kostenart, liste.single.umlagefaehig, liste.single.kostenHaus),
      ('Aufzug', false, 800),
    );
  });

  group('die üblichen Kostenarten', () {
    test('ohne Beträge und ohne vorgegebene Arbeitskosten', () async {
      final id = await repo.legeUeblicheKostenartenAn(wohnungId: await ersteWohnung(db));
      final e = await eckdaten(id);
      expect((e.von, e.bis, e.objektId), (null, null, await ersteWohnung(db)));

      final liste = await positionen(id);
      expect(liste, hasLength(16));
      expect(
        liste.every((p) => p.kostenHaus == 0 && p.vorjahrAnteil == null && p.anteil35a == 0),
        isTrue,
      );
      expect(liste.every((p) => p.katalog != null), isTrue);
      expect((liste.first.kostenart, liste.first.schluessel), ('Grundsteuer', 'Wohnfläche'));
      // Verwaltung und Kabel zählen bei einer gemieteten Wohnung nicht mit.
      expect(
        liste.where((p) => !p.umlagefaehig).map((p) => p.kostenart),
        ['Kabel-TV (Sammelvertrag)', 'Verwaltungskosten'],
      );
      expect(liste.firstWhere((p) => p.kostenart == 'Hausreinigung').art35a, 'Haushaltsnah');

      await expectLater(
        repo.legeUeblicheKostenartenAn(wohnungId: await ersteWohnung(db)),
        throwsStateError,
      );
      expect(await alleEckdaten(), hasLength(1));
    });

    test('bei getrennten Abrechnungen nur die passenden', () async {
      final heizung =
          await lege(art: Abrechnungsart.heizkosten, kostenarten: Kostenartenwahl.uebliche);
      final betrieb =
          await lege(art: Abrechnungsart.betriebskosten, kostenarten: Kostenartenwahl.uebliche);
      final warm = await positionen(heizung);
      expect((warm.length, warm.every((p) => p.heizkosten ?? false)), (3, true));
      final kalt = await positionen(betrieb);
      expect((kalt.length, kalt.any((p) => p.heizkosten ?? false)), (13, false));
    });

    test('Kabel zählt nach dem Beginn des Zeitraums, bei Eigentum immer', () async {
      Future<bool> zaehlt(int id) async =>
          (await positionen(id)).firstWhere((p) => p.kostenart.startsWith('Kabel')).umlagefaehig;

      expect(
        await zaehlt(await lege(jahr: 2024, kostenarten: Kostenartenwahl.uebliche)),
        isTrue,
      );
      final ab = await lege(
        von: tag(2024, 7, 1),
        bis: tag(2024, 12, 31),
        kostenarten: Kostenartenwahl.uebliche,
      );
      expect(await zaehlt(ab), isFalse);
      final eigen = await wohnungAnlegen(
          ObjekteCompanion.insert(name: 'Ferienhaus', wohnform: const Value('Eigentumswohnung')));
      final hausgeld = await lege(
        wohnung: eigen,
        art: Abrechnungsart.hausgeld,
        kostenarten: Kostenartenwahl.uebliche,
      );
      expect(await zaehlt(hausgeld), isTrue);
      expect((await positionen(hausgeld)).where((p) => !p.umlagefaehig), isEmpty);
    });

    test('ergänzen: nur ohne Kostenarten, die Eckdaten bleiben', () async {
      final id = await lege(art: Abrechnungsart.heizkosten);
      final vorher = await eckdaten(id);
      await repo.ergaenzeUeblicheKostenarten(id);
      await repo.ergaenzeUeblicheKostenarten(id);
      expect(await positionen(id), hasLength(3));
      expect(await eckdaten(id), vorher);
      await expectLater(
        repo.ergaenzeUeblicheKostenarten(9),
        throwsA(isA<AbrechnungFehlt>()),
      );
    });
  });

  /// Die Abrechnung 2025, zugegangen am 15.10.2026.
  Future<int> abrechnung2025() async {
    final id = await lege();
    await repo.speichereEckdaten(
      id,
      NebenkosteneckdatenCompanion(
        erhaltenAm: Value(tag(2026, 10, 15)),
        wohnflaeche: const Value(85),
      ),
    );
    return id;
  }

  const betraege = <Paragraf35aBetrag>[
    (art: Paragraf35a.haushaltsnah, betrag: 320.4),
    (art: Paragraf35a.handwerker, betrag: 180),
  ];

  Future<List<SteuerbelegZeile>> belege() =>
      (db.select(db.steuerbelege)..orderBy([(b) => OrderingTerm(expression: b.id)])).get();

  Future<int> halteFest({
    int eckdatenId = 1,
    int steuerjahr = 2026,
    List<Paragraf35aBetrag> von = betraege,
    DateTime? am,
    bool ersetzen = false,
  }) =>
      repo.halteParagraf35aFest(
        eckdatenId: eckdatenId,
        steuerjahr: steuerjahr,
        betraege: von,
        am: am ?? _heute,
        ersetzen: ersetzen,
      );

  /// Lässt jedes Schreiben [wann] in [tabelle] scheitern.
  Future<void> stoere(String wann, String tabelle) =>
      db.customStatement('CREATE TRIGGER stoerung BEFORE $wann ON $tabelle '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

  group('§ 35a festhalten', () {
    test('legt je Art einen Beleg mit allen Feldern an, beim zweiten Mal nichts', () async {
      await abrechnung2025();
      expect(await halteFest(), 2);

      final [dienste, handwerker] = await belege();
      expect(
        (dienste.beschreibung, dienste.steuerkategorie, dienste.betrag),
        (
          'Nebenkostenabrechnung – haushaltsnahe Dienstleistungen',
          'Haushaltsnahe Dienstleistungen',
          320.4,
        ),
      );
      expect(
        (handwerker.beschreibung, handwerker.steuerkategorie, handwerker.betrag),
        (
          'Nebenkostenabrechnung – Handwerkerleistungen',
          'Handwerkerleistungen (Arbeitskosten)',
          180,
        ),
      );
      for (final b in [dienste, handwerker]) {
        expect((b.datum, b.steuerjahr), (DateTime.utc(2026, 10, 15), 2026));
        expect((b.person, b.erstattung, b.belegVorhanden), ('Gemeinsam', 0, true));
        expect(b.notiz, 'aus der Nebenkostenabrechnung 01.01.2025 – 31.12.2025');
        expect((b.herkunft, b.nebenkostenNr), ('nebenkosten', 1));
        expect((b.zeitraumVon, b.zeitraumBis),
            (DateTime.utc(2025, 1, 1), DateTime.utc(2025, 12, 31)));
        expect((b.buchungId, b.zahlungId), (null, null));
      }
      var e = await eckdaten();
      expect((e.abrechnungNr, e.paragraf35aFestgehaltenAm, e.wohnflaeche), (1, _heute, 85));

      expect(await halteFest(steuerjahr: 2025, am: DateTime.utc(2027, 1, 4)), 0);
      expect(await belege(), hasLength(2));
      e = await eckdaten();
      expect(e.paragraf35aFestgehaltenAm, _heute);
    });

    test('ein anderes Steuerjahr ändert das Datum des Belegs nicht', () async {
      await abrechnung2025();
      await halteFest(steuerjahr: 2025);
      expect(
        [for (final b in await belege()) (b.datum, b.steuerjahr)],
        [(DateTime.utc(2026, 10, 15), 2025), (DateTime.utc(2026, 10, 15), 2025)],
      );
    });

    test('nur eine Art mit Betrag, auf den Cent gerundet', () async {
      await abrechnung2025();
      expect(
        await halteFest(von: const [
          (art: Paragraf35a.handwerker, betrag: 60.1 + 60.1 + 59.8049),
          (art: Paragraf35a.haushaltsnah, betrag: 0.004),
        ]),
        1,
      );
      final beleg = (await belege()).single;
      expect((beleg.steuerkategorie, beleg.betrag), ('Handwerkerleistungen (Arbeitskosten)', 180));
    });

    test('ohne Beträge geschieht nichts', () async {
      await abrechnung2025();
      expect(await halteFest(von: const []), 0);
      expect(await halteFest(von: const [(art: Paragraf35a.haushaltsnah, betrag: 0)]), 0);
      expect(await belege(), isEmpty);
      final e = await eckdaten();
      expect(e.paragraf35aFestgehaltenAm, isNull);
    });

    test('nur mit Kostenarten entsteht die Zeile mit, und der Beleg trägt den Tag', () async {
      await ohneEckdaten();
      const dienste = [(art: Paragraf35a.haushaltsnah, betrag: 200.0)];
      expect(await halteFest(steuerjahr: 2025, von: dienste), 1);
      expect(await halteFest(steuerjahr: 2025, von: dienste), 0);

      final beleg = (await belege()).single;
      expect((beleg.datum, beleg.steuerjahr), (_heute, 2025));
      expect(beleg.notiz, 'aus der Nebenkostenabrechnung');
      expect((beleg.nebenkostenNr, beleg.zeitraumVon, beleg.zeitraumBis), (1, null, null));
      final e = await eckdaten();
      expect((e.id, e.wohnform, e.abrechnungNr, e.paragraf35aFestgehaltenAm),
          (1, 'Miete', 1, _heute));
    });

    test('ein halber Zeitraum steht nur in den Spalten, nicht in der Notiz', () async {
      final juli = tag(2025, 7, 1);
      for (final (von, bis) in [(juli, null), (null, juli)]) {
        await db.into(db.nebenkosteneckdaten).insert(
              NebenkosteneckdatenCompanion(id: const Value(1), von: Value(von), bis: Value(bis)),
            );
        await halteFest(von: [betraege.first]);
        final beleg = (await belege()).single;
        expect(beleg.notiz, 'aus der Nebenkostenabrechnung');
        expect((beleg.zeitraumVon, beleg.zeitraumBis), (von, bis));
        await repo.loescheAbrechnung(1, belegeMitloeschen: true);
      }
    });

    test('unendliche Beträge weist es ab', () async {
      await abrechnung2025();
      for (final wert in [double.nan, double.infinity]) {
        await expectLater(
          halteFest(von: [betraege.first, (art: Paragraf35a.handwerker, betrag: wert)]),
          throwsArgumentError,
        );
      }
      expect(await belege(), isEmpty);
      expect((await eckdaten()).paragraf35aFestgehaltenAm, isNull);
    });

    test('lässt sich der Tag nicht merken, gibt es auch keine Belege', () async {
      await abrechnung2025();
      await stoere('UPDATE', 'nebenkosteneckdaten');
      await expectLater(halteFest(), throwsA(anything));
      expect(await belege(), isEmpty);
    });

    test('ein festgehaltener Beleg lässt sich ändern und löschen, ohne dass etwas nachrückt',
        () async {
      await abrechnung2025();
      await halteFest();
      final steuer = SteuerRepository(db);
      final [dienste, handwerker] = await belege();
      await steuer.speichereBeleg(
        SteuerbelegeCompanion(
          datum: Value(DateTime.utc(2027, 1, 2)),
          person: const Value('Person 1'),
          betrag: const Value(300),
        ),
        id: dienste.id,
      );
      final geaendert = (await belege()).first;
      expect((geaendert.person, geaendert.betrag, geaendert.steuerjahr), ('Person 1', 300, 2026));
      expect(
        (geaendert.herkunft, geaendert.nebenkostenNr, geaendert.zeitraumVon,
            geaendert.zeitraumBis),
        ('nebenkosten', 1, DateTime.utc(2025, 1, 1), DateTime.utc(2025, 12, 31)),
      );

      await steuer.loescheBeleg(dienste.id);
      await steuer.loescheBeleg(handwerker.id);
      expect((await eckdaten()).paragraf35aFestgehaltenAm, _heute);
      expect(await halteFest(), 0);
      expect(await belege(), isEmpty);
    });
  });

  group('§ 35a mit der Steuererklärung festhalten', () {
    Future<int> fuerErklaerung(int steuerjahr) => halteParagraf35aFuerAbgabeIn(
          db,
          steuerjahr: steuerjahr,
          abrechnungen: [(abrechnungId: 1, betraege: betraege)],
          am: _heute,
        );

    test('nur für das Jahr des Zugangs, und nur einmal', () async {
      await abrechnung2025();
      expect(await fuerErklaerung(2025), 0);
      expect(await fuerErklaerung(2027), 0);
      expect(await belege(), isEmpty);
      expect((await eckdaten()).paragraf35aFestgehaltenAm, isNull);

      expect(await fuerErklaerung(2026), 2);
      expect(await fuerErklaerung(2026), 0);
      expect([for (final b in await belege()) b.steuerjahr], [2026, 2026]);
    });

    test('ohne Zugang oder ohne Eckdaten geschieht nichts', () async {
      expect(await fuerErklaerung(2026), 0);
      await lege(jahr: 2026);
      expect(await fuerErklaerung(2026), 0);
      expect(await belege(), isEmpty);
    });

    test('je Abrechnung zählt die gespeicherte Zeile, alles andere bleibt still', () async {
      const beide = [
        (abrechnungId: 1, betraege: [(art: Paragraf35a.haushaltsnah, betrag: 90.0)]),
        (abrechnungId: 2, betraege: [(art: Paragraf35a.haushaltsnah, betrag: 180.0)]),
        (abrechnungId: 9, betraege: [(art: Paragraf35a.haushaltsnah, betrag: 5.0)]),
      ];
      Future<int> abgabe(int jahr) => halteParagraf35aFuerAbgabeIn(
            db,
            steuerjahr: jahr,
            abrechnungen: beide,
            am: _heute,
          );
      await abrechnung2025();
      await lege(jahr: 2026);
      await repo.speichereEckdaten(
          2, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2027, 6, 15))));

      // Wer dort nicht selbst wohnt, setzt nichts an.
      await db.update(db.objekte).write(const ObjekteCompanion(selbstBewohnt: Value(false)));
      expect(await abgabe(2026), 0);
      await db.update(db.objekte).write(const ObjekteCompanion(selbstBewohnt: Value(true)));

      expect(await abgabe(2026), 1);
      expect([for (final b in await belege()) b.betrag], [90]);
      expect(await abgabe(2027), 1);
    });

    test('nie zwei Fassungen: nicht die ersetzte und nicht nach einer festgehaltenen', () async {
      const beide = [
        (abrechnungId: 1, betraege: betraege),
        (abrechnungId: 2, betraege: betraege),
        (abrechnungId: 3, betraege: betraege),
      ];
      await abrechnung2025();
      for (final urspruenglich in [1, 2]) {
        final id = await repo.legeBerichtigungAn(urspruenglich);
        await repo.speichereEckdaten(
            id, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 11, 2))));
      }
      Future<int> abgabe() => halteParagraf35aFuerAbgabeIn(
            db,
            steuerjahr: 2026,
            abrechnungen: beide,
            am: _heute,
          );
      await halteFest();
      expect(await abgabe(), 0);
      await repo.loeseParagraf35a(1);
      expect(await abgabe(), 2);
      expect({for (final b in await belege()) b.nebenkostenNr}, {3});
    });

    test('mehrere Wohnungen; eine Kette mit festgehaltener früherer Fassung bleibt', () async {
      final erste = await ersteWohnung(db);
      final haus = await wohnungAnlegen(ObjekteCompanion.insert(name: 'Ferienhaus'));
      final kette = await lege(wohnung: erste);
      await repo.legeBerichtigungAn(kette);
      final betrieb = await lege(wohnung: haus, art: Abrechnungsart.betriebskosten);
      final heizung = await lege(wohnung: haus, art: Abrechnungsart.heizkosten);
      final nummern = [for (final e in await alleEckdaten()) e.id];
      for (final id in nummern) {
        await repo.speichereEckdaten(
            id, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 11, 2))));
      }
      await halteFest(eckdatenId: kette);
      expect(
        await halteParagraf35aFuerAbgabeIn(
          db,
          steuerjahr: 2026,
          abrechnungen: [for (final id in nummern) (abrechnungId: id, betraege: betraege)],
          am: _heute,
        ),
        4,
      );
      expect(
        [for (final b in await belege()) b.nebenkostenNr],
        [kette, kette, betrieb, betrieb, heizung, heizung],
      );
    });
  });

  group('§ 35a lösen', () {
    test('löscht nur die festgehaltenen Belege der einen Abrechnung', () async {
      await abrechnung2025();
      await halteFest();
      final zweite = await lege(jahr: 2026);
      await halteFest(eckdatenId: zweite, steuerjahr: 2027);
      // Von Hand erfasst, wenn auch mit einer Nummer: kein festgehaltener Beleg.
      await SteuerRepository(db).speichereBeleg(SteuerbelegeCompanion.insert(
        datum: _heute,
        beschreibung: 'Treppenhaus',
        steuerkategorie: 'Haushaltsnahe Dienstleistungen',
        betrag: 40,
        nebenkostenNr: const Value(2),
      ));

      await repo.loeseParagraf35a(zweite);
      expect(
        [for (final b in await belege()) (b.beschreibung, b.nebenkostenNr, b.steuerjahr)],
        [
          ('Nebenkostenabrechnung – haushaltsnahe Dienstleistungen', 1, 2026),
          ('Nebenkostenabrechnung – Handwerkerleistungen', 1, 2026),
          ('Treppenhaus', 2, null),
        ],
      );
      final e = await eckdaten(zweite);
      expect((e.abrechnungNr, e.paragraf35aFestgehaltenAm), (2, null));
      expect((await eckdaten()).paragraf35aFestgehaltenAm, _heute);
      // Danach lässt sich neu festhalten.
      expect(await halteFest(eckdatenId: zweite, steuerjahr: 2027), 2);
    });

    test('löscht auch geänderte und einer Person zugeordnete Belege', () async {
      await abrechnung2025();
      await halteFest();
      await SteuerRepository(db).speichereBeleg(
        SteuerbelegeCompanion(
          datum: Value(DateTime.utc(2024, 5, 1)),
          beschreibung: const Value('Treppenhaus'),
          steuerkategorie: const Value('Spenden'),
          person: const Value('Person 2'),
          betrag: const Value(1),
          steuerjahr: const Value(2024),
        ),
        id: (await belege()).first.id,
      );
      await repo.loeseParagraf35a(1);
      expect(await belege(), isEmpty);
    });

    test('nur mit Kostenarten geschieht nichts', () async {
      await ohneEckdaten();
      await repo.loeseParagraf35a(1);
      expect(await db.select(db.nebenkosteneckdaten).get(), isEmpty);
    });

    test('lässt sich der Tag nicht leeren, bleiben die Belege', () async {
      await abrechnung2025();
      await halteFest();
      await stoere('UPDATE', 'nebenkosteneckdaten');
      await expectLater(repo.loeseParagraf35a(1), throwsA(anything));
      expect(await belege(), hasLength(2));
      expect((await eckdaten()).paragraf35aFestgehaltenAm, _heute);
    });
  });

  test('der Strom der festgehaltenen Belege nennt die aller Abrechnungen', () async {
    await abrechnung2025();
    await lege(jahr: 2026);
    await halteFest();
    await halteFest(eckdatenId: 2, steuerjahr: 2027);
    // Von Hand erfasst, wenn auch mit einer Nummer: nicht festgehalten.
    await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: _heute,
          beschreibung: 'Treppenhaus',
          steuerkategorie: 'Haushaltsnahe Dienstleistungen',
          betrag: 40,
          nebenkostenNr: const Value(2),
        ));
    final alle = await repo.beobachteFestgehaltene35a().first;
    expect([for (final b in alle) (b.nebenkostenNr, b.steuerjahr)],
        [(1, 2026), (1, 2026), (2, 2027), (2, 2027)]);
    for (final nr in [null, 1, 2, 3]) {
      expect(
        await belegeDerAbrechnung(db, nr),
        [for (final b in alle) if (belegGehoertZu(b, nr)) b],
        reason: '$nr',
      );
    }
  });

  /// Ein Beleg nach § 35a wie aus einer früheren Abrechnung.
  Future<int> alterBeleg(
    int nummer, {
    double betrag = 50,
    DateTime? am,
    int? jahr,
    String notiz = '',
  }) =>
      db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: am ?? tag(2025, 11, 20),
            beschreibung: 'Hausreinigung',
            steuerkategorie: 'Haushaltsnahe Dienstleistungen',
            betrag: betrag,
            notiz: Value(notiz),
            herkunft: const Value(belegherkunftNebenkosten),
            nebenkostenNr: Value(nummer),
            zeitraumVon: Value(jahr == null ? null : tag(jahr, 1, 1)),
            zeitraumBis: Value(jahr == null ? null : tag(jahr, 12, 31)),
          ));

  Future<int> haken(
    String kennung,
    DateTime anlass, {
    Terminart art = Terminart.einwendungsfrist,
  }) =>
      db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: art.name,
            kennung: Value(kennung),
            anlass: Value(anlassText(anlass)),
            erledigtAm: tag(2026, 12, 1),
            notiz: const Value('geprüft'),
            bezeichnung: 'Einwendungsfrist',
            bereich: 'Nebenkosten',
          ));

  Future<List<(int, String, String, String)>> alleHaken() async => [
        for (final h in await db.select(db.erledigteTermine).get())
          (h.id, h.art, h.kennung, h.anlass),
      ];

  /// Jede Tabelle, zum Vergleich vor und nach einem Vorgang, der nichts schreiben darf.
  Future<Map<String, List<Map<String, Object?>>>> inhalt() async => {
        for (final tabelle in [for (final t in db.allTables) t.actualTableName])
          tabelle: [
            for (final z in await db.customSelect('SELECT * FROM $tabelle ORDER BY rowid').get())
              z.data,
          ],
      };

  group('Nummern', () {
    test('die erste Abrechnung heißt 1', () async {
      expect(await naechsteAbrechnungsnummer(db), 1);
      expect(await db.einstellung(Einstellung.nebenkostenHoechsteNr), '1');
    });

    test('über jeder Belegnummer, und eine gelöschte kehrt nicht wieder', () async {
      await db.into(db.nebenkosteneckdaten).insert(
          const NebenkosteneckdatenCompanion(id: Value(1), abrechnungNr: Value(3)));
      for (final nr in [1, 2, 3]) {
        await alterBeleg(nr);
      }
      final neu = await lege(jahr: 2026);
      expect((neu, (await eckdaten(neu)).abrechnungNr), (4, 4));
      await repo.loescheAbrechnung(4);
      expect(await lege(jahr: 2026), 5);
    });

    test('eine leere Belegnummer heißt 1', () async {
      await db
          .into(db.nebenkosteneckdaten)
          .insert(const NebenkosteneckdatenCompanion(id: Value(1)));
      expect(await lege(jahr: 2026), 2);
    });

    test('nur Kostenarten: Erst bekommt die erste ihre Zeile, dann folgt 2', () async {
      await ohneEckdaten();
      expect(await lege(jahr: 2026), 2);
      final [eins, zwei] = await alleEckdaten();
      expect((eins.id, eins.von, eins.objektId), (1, null, await ersteWohnung(db)));
      expect((zwei.id, zwei.abrechnungNr), (2, 2));
    });

    test('Haken, Posten, Verweise und eine unbrauchbare Einstellung', () async {
      await haken('', tag(2026, 11, 20));
      expect(await naechsteAbrechnungsnummer(db), 2);
      // „07“ schreibt die App nie, und die Art ohne Nummer gehört zu keiner.
      await haken('07', tag(2026, 11, 20));
      await haken('', tag(2026, 11, 20), art: Terminart.beschlussPruefen);
      await haken('4', tag(2026, 11, 20), art: Terminart.beschlussPruefen);
      expect(await naechsteAbrechnungsnummer(db), 5);
      await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: 'Nachzahlung',
            betrag: -10,
            herkunft: const Value(belegherkunftNebenkosten),
            herkunftKennung: const Value('8'),
          ));
      expect(await naechsteAbrechnungsnummer(db), 9);
      await db.setzeEinstellung(Einstellung.nebenkostenHoechsteNr, 'viele');
      expect(await naechsteAbrechnungsnummer(db), 9);
      await db.into(db.nebenkosteneckdaten).insert(
          const NebenkosteneckdatenCompanion(id: Value(1), berichtigtId: Value(12)));
      expect(await naechsteAbrechnungsnummer(db), 13);
    });
  });

  group('eine Abrechnung anlegen', () {
    test('ohne jede Wohnung entsteht im selben Zug die erste', () async {
      await db.delete(db.objekte).go();
      for (final anlegen in [
        () => repo.legeAbrechnungAn(
              wohnungId: null,
              art: Abrechnungsart.beides,
              zeitraum: (von: tag(2025, 1, 1), bis: tag(2025, 12, 31)),
              kostenarten: Kostenartenwahl.keine,
              am: _heute,
            ),
        () => repo.legeUeblicheKostenartenAn(wohnungId: null),
      ]) {
        final id = await anlegen();
        expect((await eckdaten(id)).objektId, await ersteWohnung(db));
        await repo.loescheAbrechnung(id);
        await db.delete(db.objekte).go();
      }
    });

    test('gibt es Wohnungen, muss eine davon genannt sein', () async {
      for (final id in [null, 99]) {
        await expectLater(
          repo.legeAbrechnungAn(
            wohnungId: id,
            art: Abrechnungsart.beides,
            zeitraum: (von: tag(2025, 1, 1), bis: tag(2025, 12, 31)),
            kostenarten: Kostenartenwahl.keine,
            am: _heute,
          ),
          throwsA(isA<WohnungFehlt>()),
        );
        await expectLater(
          repo.legeUeblicheKostenartenAn(wohnungId: id),
          throwsA(isA<WohnungFehlt>()),
        );
      }
      expect(await alleEckdaten(), isEmpty);
    });

    test('jeder Weg nennt die Wohnung, und keine Kostenart steht ohne Abrechnung da', () async {
      final erste = await ersteWohnung(db);
      final haus = await wohnungAnlegen(ObjekteCompanion.insert(name: 'Ferienhaus'));
      final lindenstrasse =
          await wohnungAnlegen(ObjekteCompanion.insert(name: 'Wohnung Lindenstraße'));
      final eins = await repo.legeUeblicheKostenartenAn(wohnungId: erste);
      final zwei = await lege(wohnung: haus, kostenarten: Kostenartenwahl.uebliche);
      final drei = await lege(wohnung: lindenstrasse);
      await position(drei, 'Aufzug', 0);
      final vier = await repo.legeBerichtigungAn(zwei);
      final fuenf =
          await lege(jahr: 2026, wohnung: haus, kostenarten: Kostenartenwahl.vonDerLetzten);
      expect({for (final e in await alleEckdaten()) e.id: e.objektId}, {
        eins: erste,
        zwei: haus,
        drei: lindenstrasse,
        vier: haus,
        fuenf: haus,
      });
      final alle = await repo.beobachtePositionen().first;
      expect({for (final p in alle) p.eckdatenId}, {eins, zwei, drei, vier, fuenf});
    });

    test('ein verkehrter Zeitraum und eine unpassende Art werden abgelehnt', () async {
      await expectLater(
          lege(von: tag(2025, 12, 31), bis: tag(2025, 1, 1)), throwsArgumentError);
      await expectLater(lege(art: Abrechnungsart.hausgeld), throwsArgumentError);
      expect(await alleEckdaten(), isEmpty);
    });

    /// Füllt in der Zeile [id] jede Spalte, die noch leer ist oder ihre Vorgabe
    /// trägt.
    Future<void> fuelleJedeSpalte(int id) => db.customStatement('''
UPDATE nebenkosteneckdaten SET
  von = '2025-01-01', bis = '2025-12-31', erhalten_am = '2026-10-15', wohnflaeche = 85,
  wohnflaeche_haus = 640, personen = 3, personen_haus = 19, einheiten = 8,
  vorauszahlung_monat = 340, vergleichswert = 3.5, paragraf35a_festgehalten_am = '2026-12-01',
  abrechnung_vom = '2026-10-10', zahlungsziel = '2026-11-15', beglichen_am = '2026-11-10',
  beschluss_am = '2026-05-20', faellig_laut_beschluss = '2026-06-20',
  vorauszahlung_summe = 4080, vorauszahlung_angerechnet = 3740, vorauszahlung_ruecklage = 480,
  ergebnis_laut_abrechnung = -300, quote = 0.5, mit_quote = 1, mea_eigen = 87, mea_gesamt = 1000,
  nutzung_von = '2025-02-01', nutzung_bis = '2025-11-30', zeitanteil_art = 'monate',
  paragraf35a_getragen_haushaltsnah = 100, paragraf35a_getragen_handwerker = 50,
  einwendung_am = '2026-11-20', einwendung_notiz = 'Einwand', erledigt_am = '2026-12-02',
  erledigt_notiz = 'fertig', einsicht_verlangt_am = '2026-11-01',
  einsicht_genommen_am = '2026-11-12', verbrauchsanteil_heizung = 0.7,
  verbrauchsanteil_warmwasser = 0.6, verbrauch_geschaetzt = 1,
  kuerzung_nicht_nach_verbrauch = 1, kuerzung_nicht_fernablesbar = 1,
  kuerzung_ohne_information = 1, co2_menge_kg = 900, co2_kosten = 12.5,
  co2_anteil_genannt = 1, co2_stufe_genannt = 0, co2_grundlagen_genannt = 1
WHERE id = $id''');

    Future<Map<String, Object?>> rohzeile(String tabelle, int id) async =>
        (await db.customSelect('SELECT * FROM $tabelle WHERE id = $id').getSingle()).data;

    /// Eine Kostenart, in der jede Spalte einen eigenen Wert hat.
    Future<int> volleKostenart(int eckdatenId) =>
        db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
              kostenart: 'Aufzug',
              betrkv: const Value('§ 2 Nr. 7'),
              umlagefaehig: const Value(false),
              schluessel: 'Eigener Schlüssel',
              kostenHaus: const Value(1200),
              vorjahrAnteil: const Value(90),
              art35a: const Value('Handwerker'),
              anteil35a: const Value(0.4),
              eckdatenId: Value(eckdatenId),
              katalog: const Value('aufzug'),
              eigenerWert: const Value(12),
              gesamtwert: const Value(96),
              massEinheit: const Value('Stellplätze'),
              anteilLautAbrechnung: const Value(151),
              teil: const Value('aus_ruecklage'),
              zeitanteil: const Value('voll'),
              heizkosten: const Value(true),
            ));

    test('von der letzten bleibt, was für das neue Jahr weiter gilt; jede andere Spalte ist leer',
        () async {
      await lege();
      await volleKostenart(1);
      await fuelleJedeSpalte(1);
      final id = await lege(jahr: 2026, kostenarten: Kostenartenwahl.vonDerLetzten);
      final alt = await rohzeile('nebenkosteneckdaten', 1);
      final neu = await rohzeile('nebenkosteneckdaten', id);
      const gleich = {
        'wohnform', 'art', 'objekt_id', 'wohnflaeche', 'wohnflaeche_haus', 'personen',
        'personen_haus', 'einheiten', 'vorauszahlung_monat', 'vergleichswert', 'mit_quote',
        'mea_eigen', 'mea_gesamt', 'zeitanteil_art', 'vorauszahlung_summe',
        'vorauszahlung_ruecklage', //
      };
      const eigene = {'id', 'abrechnung_nr', 'von', 'bis'};
      for (final spalte in db.nebenkosteneckdaten.$columns.map((c) => c.name)) {
        if (eigene.contains(spalte)) continue;
        expect(neu[spalte], gleich.contains(spalte) ? alt[spalte] : isNull, reason: spalte);
        expect(alt[spalte], spalte == 'berichtigt_id' ? isNull : isNotNull, reason: spalte);
      }
      expect((neu['id'], neu['abrechnung_nr'], neu['von'], neu['bis']),
          (2, 2, '2026-01-01', '2026-12-31'));

      final altePosition = (await positionen(1)).single;
      expect(
        (await positionen(id)).single,
        altePosition.copyWith(
          id: altePosition.id + 1,
          eckdatenId: Value(id),
          kostenHaus: 0,
          vorjahrAnteil: const Value(null),
          anteilLautAbrechnung: const Value(null),
        ),
      );
    });

    test('ein kürzerer Zeitraum lässt Summe und Rücklage leer', () async {
      await lege();
      await fuelleJedeSpalte(1);
      final e = await eckdaten(await lege(von: tag(2026, 1, 1), bis: tag(2026, 4, 30)));
      expect((e.vorauszahlungSumme, e.vorauszahlungRuecklage), (null, null));
      expect(e.vorauszahlungMonat, 340);
    });

    test('die Angaben der Wohnung gehen vor, der Einzug nur im Zeitraum', () async {
      final wohnung = await wohnungAnlegen(ObjekteCompanion.insert(
        name: 'Ferienhaus',
        wohnflaeche: const Value(78.5),
        personen: const Value(2),
        eingezogenAm: Value(tag(2026, 4, 15)),
      ));
      var e = await eckdaten(await lege(wohnung: wohnung, jahr: 2026));
      expect((e.wohnflaeche, e.personen, e.nutzungVon, e.nutzungBis),
          (78.5, 2, tag(2026, 4, 15), null));
      e = await eckdaten(await lege(wohnung: wohnung, jahr: 2027));
      expect((e.nutzungVon, e.nutzungBis), (null, null));
    });

    group('nie mehr Haushalt als Haus:', () {
      Future<int> wohnungMit({
        int? personen,
        double? flaeche,
        Wohnform nutzung = Wohnform.miete,
      }) =>
          wohnungAnlegen(ObjekteCompanion.insert(
            name: 'Wohnung Lindenstraße',
            wohnform: Value(nutzung.bezeichnung),
            wohnflaeche: Value(flaeche),
            personen: Value(personen),
          ));

      Future<void> aendere(int wohnung, ObjekteCompanion daten) =>
          (db.update(db.objekte)..where((o) => o.id.equals(wohnung))).write(daten);

      /// Personen im Haushalt und im Haus.
      Future<(int, int)> personen(int id) async {
        final e = await eckdaten(id);
        return (e.personen, e.personenHaus);
      }

      /// Was von 240,00 € für die Müllbeseitigung gezählt wird.
      Future<double> anteilMuell(int id) async {
        final muell = (await positionen(id)).singleWhere((p) => p.kostenart == 'Müllbeseitigung');
        expect(muell.schluessel, 'Personen');
        return berechneNebenkosten(
          eckdaten: eckdatenAus(await eckdaten(id)),
          positionen: [kostenpositionAus(muell.copyWith(kostenHaus: 240))],
          saetze: (jahr: 2026, haushaltsnah: 0.2, handwerker: 0.2, vorlaeufig: const {}),
        ).kostenGesamt;
      }

      test('die erste Abrechnung jeder Art', () async {
        for (final nutzung in [
          Wohnform.miete,
          Wohnform.eigentumswohnung,
          Wohnform.eigenheim,
        ]) {
          for (final art in Abrechnungsart.fuer(nutzung)) {
            final id = await lege(
              wohnung: await wohnungMit(personen: 3, nutzung: nutzung),
              art: art,
              kostenarten: Kostenartenwahl.uebliche,
            );
            expect(await personen(id), (3, 3), reason: '$nutzung, $art');
            // Bei Eigentum zählt die Müllbeseitigung anders, bei Heizkosten fehlt sie.
            if (nutzung == Wohnform.miete && art != Abrechnungsart.heizkosten) {
              expect(await anteilMuell(id), 240);
            }
          }
        }
      });

      test('die Wohnung hat mehr Personen als das Haus in der letzten', () async {
        final wohnung = await wohnungMit(personen: 1);
        expect(await personen(await lege(wohnung: wohnung)), (1, 1));
        await aendere(wohnung, const ObjekteCompanion(personen: Value(2)));
        final zweite = await lege(
          wohnung: wohnung,
          jahr: 2026,
          kostenarten: Kostenartenwahl.uebliche,
        );
        expect(await personen(zweite), (2, 2));
        expect(await anteilMuell(zweite), 240);
        // Die vorhandene bleibt, wie sie ist.
        expect(await personen(1), (1, 1));
      });

      test('eine andere Art kennt das Haus nicht, dieselbe behält 2 von 19', () async {
        final wohnung = await wohnungMit(personen: 2);
        final erste = await lege(wohnung: wohnung);
        await repo.speichereEckdaten(
          erste,
          const NebenkosteneckdatenCompanion(personenHaus: Value(19)),
        );
        for (final art in [Abrechnungsart.betriebskosten, Abrechnungsart.heizkosten]) {
          expect(await personen(await lege(wohnung: wohnung, art: art)), (2, 2));
        }
        expect(await personen(await lege(wohnung: wohnung, jahr: 2026)), (2, 19));
      });

      test('die üblichen Kostenarten einer weiteren Wohnung', () async {
        final id = await repo.legeUeblicheKostenartenAn(wohnungId: await wohnungMit(personen: 2));
        expect(await personen(id), (2, 2));
        expect(await anteilMuell(id), 240);
      });

      test('ohne Personenzahl gilt die der letzten, ohne beides 1 von 1', () async {
        final wohnung = await wohnungMit();
        final erste = await lege(wohnung: wohnung);
        expect(await personen(erste), (1, 1));
        expect(
          await personen(await repo.legeUeblicheKostenartenAn(wohnungId: await wohnungMit())),
          (1, 1),
        );
        for (final (haus, danach) in [(1, 3), (2, 3), (3, 3), (4, 4)]) {
          await repo.speichereEckdaten(
            erste,
            NebenkosteneckdatenCompanion(personen: const Value(3), personenHaus: Value(haus)),
          );
          final id = await lege(wohnung: wohnung, jahr: 2026);
          expect(await personen(id), (3, danach));
          await repo.loescheAbrechnung(id);
        }
      });

      test('eine Person bleibt 1 von 1', () async {
        expect(await personen(await lege(wohnung: await wohnungMit(personen: 1))), (1, 1));
      });

      test('eine zu kleine Fläche des Hauses bleibt leer, sonst gilt sie weiter', () async {
        final wohnung = await wohnungMit(flaeche: 85);
        final erste = await lege(wohnung: wohnung);
        expect((await eckdaten(erste)).wohnflaecheHaus, 0);
        final flaeche = NebenkostenpositionenCompanion.insert(
          kostenart: 'Grundsteuer',
          schluessel: 'Wohnfläche',
          kostenHaus: const Value(3200),
        );
        await repo.speicherePosition(flaeche, eckdatenId: erste);
        for (final (haus, danach) in [(640.0, 640.0), (85.0, 85.0), (84.99, 0.0), (60.0, 0.0)]) {
          await repo.speichereEckdaten(
            erste,
            NebenkosteneckdatenCompanion(wohnflaecheHaus: Value(haus)),
          );
          final id = await lege(
            wohnung: wohnung,
            jahr: 2026,
            kostenarten: Kostenartenwahl.vonDerLetzten,
          );
          final e = await eckdaten(id);
          expect((e.wohnflaeche, e.wohnflaecheHaus), (85, danach), reason: '$haus');
          // Ohne Wert gilt der Schlüssel als nicht eingetragen.
          final kostenart = kostenpositionAus((await positionen(id)).single);
          expect(schluesselwert(kostenart, eckdatenAus(e)) == null, danach == 0);
          await repo.loescheAbrechnung(id);
        }

        // Nennt die Wohnung keine Fläche, zählt die der letzten Abrechnung.
        await aendere(wohnung, const ObjekteCompanion(wohnflaeche: Value(null)));
        await repo.speichereEckdaten(
          erste,
          const NebenkosteneckdatenCompanion(wohnflaeche: Value(70)),
        );
        final e = await eckdaten(await lege(wohnung: wohnung, jahr: 2026));
        expect((e.wohnflaeche, e.wohnflaecheHaus), (70, 0));
      });

      test('eine Berichtigung übernimmt die Angaben ihrer Abrechnung unverändert', () async {
        final wohnung = await wohnungMit(personen: 4, flaeche: 90);
        final erste = await lege(wohnung: wohnung);
        await repo.speichereEckdaten(
          erste,
          const NebenkosteneckdatenCompanion(
            personen: Value(3),
            personenHaus: Value(1),
            wohnflaeche: Value(85),
            wohnflaecheHaus: Value(60),
          ),
        );
        final e = await eckdaten(await repo.legeBerichtigungAn(erste));
        expect((e.personen, e.personenHaus, e.wohnflaeche, e.wohnflaecheHaus), (3, 1, 85, 60));
      });

      test('die nachgeholte Zeile früherer Kostenarten bleibt bei 1 von 1', () async {
        final wohnung = await ersteWohnung(db);
        await aendere(wohnung, const ObjekteCompanion(personen: Value(3)));
        await ohneEckdaten();
        expect(await personen(await lege(jahr: 2026)), (3, 3));
        expect(await personen(1), (1, 1));
      });
    });

    test('der Anteil am Eigentum wird festgeschrieben, bei Miete nie', () async {
      Future<int> wohnung(String nutzung) => wohnungAnlegen(ObjekteCompanion.insert(
          name: nutzung, wohnform: Value(nutzung), quote: const Value(0.5)));
      final eigen = await wohnung('Eigentumswohnung');
      final id = await lege(wohnung: eigen, art: Abrechnungsart.hausgeld);
      await (db.update(db.objekte)..where((o) => o.id.equals(eigen)))
          .write(const ObjekteCompanion(quote: Value(1 / 3)));
      expect((await eckdaten(id)).quote, 0.5);
      expect((await eckdaten(await lege(wohnung: await wohnung('Miete')))).quote, isNull);
    });

    test('Vorlage ist die zählende derselben Wohnung und Art mit dem spätesten Ende', () async {
      Future<void> einheiten(int id, int wert) =>
          repo.speichereEckdaten(id, NebenkosteneckdatenCompanion(einheiten: Value(wert)));
      final zuhause = await ersteWohnung(db);
      await einheiten(await lege(jahr: 2024), 4);
      final ursprung = await lege();
      await einheiten(ursprung, 5);
      await einheiten(await repo.legeBerichtigungAn(ursprung), 6);
      await einheiten(await lege(jahr: 2023), 3);
      await einheiten(await lege(jahr: 2026, art: Abrechnungsart.heizkosten), 7);
      final ferien = await wohnungAnlegen(ObjekteCompanion.insert(name: 'Ferienhaus'));
      await einheiten(await lege(jahr: 2026, wohnung: ferien), 8);
      expect((await eckdaten(await lege(jahr: 2026, wohnung: zuhause))).einheiten, 6);
    });

    test('eine nicht lesbare Abrechnung stört das Anlegen nicht', () async {
      await lege();
      await db.customStatement("UPDATE nebenkosteneckdaten SET von = 'gestern' WHERE id = 1");
      expect(await lege(jahr: 2026, kostenarten: Kostenartenwahl.vonDerLetzten), 2);
      expect(await positionen(2), isEmpty);
    });
  });

  group('eine Berichtigung', () {
    test('beginnt mit allem, was die ursprüngliche nicht selbst erst nennt', () async {
      await lege();
      await repo.speichereEckdaten(
        1,
        NebenkosteneckdatenCompanion(
          erhaltenAm: Value(tag(2026, 10, 15)),
          vorauszahlungMonat: const Value(340),
          vorauszahlungAngerechnet: const Value(3000),
          ergebnisLautAbrechnung: const Value(-300),
          nutzungBis: Value(tag(2025, 9, 30)),
        ),
      );
      await position(1, 'Müllabfuhr', 1140);
      await db.customStatement(
          "UPDATE nebenkostenpositionen SET anteil_laut_abrechnung = 61, vorjahr_anteil = 55");
      await ErledigteTermineRepository(db)
          .pruefungAbschliessen(eckdatenId: 1, am: _heute, bezeichnung: 'Einwendungsfrist');
      final vorher = await inhalt();

      final id = await repo.legeBerichtigungAn(1);
      final nachher = await inhalt();
      expect(nachher['nebenkosteneckdaten']!.first, vorher['nebenkosteneckdaten']!.single);
      expect(nachher['nebenkostenpositionen']!.first, vorher['nebenkostenpositionen']!.single);
      expect(nachher['erledigte_termine'], vorher['erledigte_termine']);

      final e = await eckdaten(id);
      expect((e.id, e.abrechnungNr, e.berichtigtId, e.objektId), (2, 2, 1, 1));
      expect((e.von, e.bis, e.vorauszahlungAngerechnet, e.nutzungBis),
          (tag(2025, 1, 1), tag(2025, 12, 31), 3000, tag(2025, 9, 30)));
      expect((e.erhaltenAm, e.ergebnisLautAbrechnung, e.erledigtAm), (null, null, null));
      final p = (await positionen(id)).single;
      expect((p.kostenart, p.kostenHaus, p.vorjahrAnteil, p.anteilLautAbrechnung),
          ('Müllabfuhr', 1140, 55, null));

      double nachgerechnet(NebenkosteneckdatenZeile e, NebenkostenpositionZeile p) =>
          berechneNebenkosten(
            eckdaten: eckdatenAus(e),
            positionen: [kostenpositionAus(p)],
            saetze: (jahr: 2026, haushaltsnah: 0.2, handwerker: 0.2, vorlaeufig: const {}),
          ).nachgerechnet;
      expect(nachgerechnet(e, p), nachgerechnet(await eckdaten(), (await positionen()).single));
    });

    test('nur die letzte Fassung, und nur mit Zeitraum', () async {
      await lege();
      final zweite = await repo.legeBerichtigungAn(1);
      await expectLater(repo.legeBerichtigungAn(1), throwsA(isA<SchonBerichtigt>()));
      expect((await eckdaten(await repo.legeBerichtigungAn(zweite))).berichtigtId, zweite);
      await expectLater(repo.legeBerichtigungAn(99), throwsA(isA<AbrechnungFehlt>()));
      final ohneTage = await repo.legeUeblicheKostenartenAn(
          wohnungId: await wohnungAnlegen(ObjekteCompanion.insert(name: 'Ferienhaus')));
      await expectLater(repo.legeBerichtigungAn(ohneTage), throwsArgumentError);
    });
  });

  group('Belege einer früheren Abrechnung', () {
    final jahr2024 = (von: tag(2024, 1, 1), bis: tag(2024, 12, 31));

    setUp(() async {
      await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion(
            id: const Value(1),
            abrechnungNr: const Value(3),
            objektId: Value(await ersteWohnung(db)),
          ));
      await alterBeleg(3, jahr: 2024);
    });

    test('gehören mit „ja“ zur nachgetragenen, mit „nein“ zu keiner', () async {
      await alterBeleg(1, jahr: 2024, betrag: 7);
      await alterBeleg(2, jahr: 2024, betrag: 120.4, notiz: 'geändert');
      await alterBeleg(2, jahr: 2024, betrag: 80, am: tag(2025, 11, 21));
      await alterBeleg(2, jahr: 2023, betrag: 1);

      final fund = (await repo.sucheBelege(jahr2024))!;
      expect((fund.nummer, fund.anzahl, fund.summe, fund.fristAbgehakt), (2, 2, 200.4, false));

      final ja = await eckdaten(await lege(jahr: 2024, alteNummer: fund.nummer));
      expect((ja.id, ja.abrechnungNr, ja.paragraf35aFestgehaltenAm), (4, 2, tag(2025, 11, 21)));
      final nein = await eckdaten(await lege(jahr: 2024));
      expect((nein.id, nein.abrechnungNr, nein.paragraf35aFestgehaltenAm), (5, 5, null));

      // Inzwischen vergeben oder ganz ohne Belege: nichts geschrieben.
      final vorher = await inhalt();
      for (final nr in [2, 3, 77]) {
        await expectLater(
            lege(jahr: 2024, alteNummer: nr), throwsA(isA<NummerVergeben>()));
      }
      expect(await inhalt(), vorher);
    });

    test('ohne Tage in den Spalten zählt der Zeitraum in der Notiz', () async {
      expect(await repo.sucheBelege(jahr2024), isNull);
      await alterBeleg(1);
      await alterBeleg(1, notiz: 'aus der Nebenkostenabrechnung 01.01.2023 – 31.12.2023');
      await alterBeleg(1,
          jahr: 2023, notiz: 'aus der Nebenkostenabrechnung 01.01.2024 – 31.12.2024');
      expect(await repo.sucheBelege(jahr2024), isNull);
      await alterBeleg(2, notiz: 'Beleg aus der Nebenkostenabrechnung 01.01.2024 – 31.12.2024');
      expect((await repo.sucheBelege(jahr2024))!.nummer, 2);
    });

    test('auch die Nummer einer nicht lesbaren Abrechnung ist vergeben', () async {
      await alterBeleg(2, jahr: 2024);
      await db.into(db.nebenkosteneckdaten).insert(
          const NebenkosteneckdatenCompanion(id: Value(2), abrechnungNr: Value(2)));
      await db.customStatement("UPDATE nebenkosteneckdaten SET von = 'gestern' WHERE id = 2");
      expect(await repo.sucheBelege(jahr2024), isNull);
    });

    test('ein Haken ohne Nummer kündigt sich an und kommt mit dem Zugang dazu', () async {
      await alterBeleg(2, jahr: 2024);
      final nummer = await haken('', tag(2026, 11, 20));
      expect((await repo.sucheBelege(jahr2024))!.fristAbgehakt, isTrue);

      final id = await lege(jahr: 2024, alteNummer: 2);
      final zugang = NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2025, 11, 20)));
      expect(await repo.speichereEckdaten(id, zugang), Eckdatenfolge.hakenUebernommen);
      expect(await alleHaken(), [(nummer, 'einwendungsfrist', '$id', '2026-11-20')]);
      expect((await eckdaten(id)).erledigtAm, isNull);
      expect(await repo.speichereEckdaten(id, zugang), Eckdatenfolge.gespeichert);
    });

    test('mit einem eigenen Haken an einem anderen Tag kommt keiner dazu', () async {
      final id = await lege(jahr: 2024);
      final alter = await haken('', tag(2026, 11, 20));
      final eigener = await haken('$id', tag(2026, 10, 1));
      expect(
        await repo.speichereEckdaten(
            id, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2025, 11, 20)))),
        Eckdatenfolge.gespeichert,
      );
      expect(await alleHaken(), [
        (alter, 'einwendungsfrist', '', '2026-11-20'),
        (eigener, 'einwendungsfrist', '$id', '2026-10-01'),
      ]);
    });

    test('ein Haken der ersten Abrechnung bleibt bei ihr', () async {
      await alterBeleg(2, jahr: 2024);
      final zugang = NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2025, 11, 20)));
      await repo.speichereEckdaten(1, zugang);
      final nummer = await haken('', tag(2026, 11, 20));
      expect((await repo.sucheBelege(jahr2024))!.fristAbgehakt, isFalse);
      final id = await lege(jahr: 2024);
      expect(await repo.speichereEckdaten(id, zugang), Eckdatenfolge.gespeichert);
      expect(await alleHaken(), [(nummer, 'einwendungsfrist', '', '2026-11-20')]);
    });
  });

  group('nur Kostenarten, noch keine Eckdaten:', () {
    final anlaesse = <String, Future<void> Function()>{
      'Eckdaten speichern': () =>
          repo.speichereEckdaten(1, const NebenkosteneckdatenCompanion()),
      'nach § 35a festhalten': () => halteFest(von: [betraege.first]),
      'Prüfung abschließen': () => ErledigteTermineRepository(db)
          .pruefungAbschliessen(eckdatenId: 1, am: _heute, bezeichnung: ''),
      'Einwendung festhalten': () => repo.halteEinwendungFest(eckdatenId: 1, am: _heute),
      'eine Kostenart speichern': () => position(1, 'Aufzug', 0),
      'eine neue Abrechnung': () => lege(jahr: 2026),
    };
    for (final MapEntry(key: name, value: anlass) in anlaesse.entries) {
      for (final nutzung in ['Miete', 'Eigenheim']) {
        test('$name legt die Zeile an, ohne einen Betrag zu ändern ($nutzung)', () async {
          await db.update(db.objekte).write(ObjekteCompanion(
                wohnform: Value(nutzung),
                personen: const Value(2),
                wohnflaeche: const Value(78.5),
              ));
          final muell = await ohneEckdaten();
          await (nutzung == 'Miete' || name != 'eine neue Abrechnung'
              ? anlass()
              : lege(jahr: 2026, art: Abrechnungsart.hauskosten));
          final e = await eckdaten();
          expect(e.objektId, await ersteWohnung(db));
          expect((e.wohnform, e.personen, e.wohnflaeche, e.von, e.quote),
              ('Miete', 1, 0, null, null));
          final p = (await repo.beobachtePositionen().first).firstWhere((p) => p.id == muell);
          expect(
            berechneNebenkosten(
              eckdaten: eckdatenAus(e),
              positionen: [kostenpositionAus(p)],
              saetze: (jahr: 2026, haushaltsnah: 0.2, handwerker: 0.2, vorlaeufig: const {}),
            ).positionen.single.meinAnteil,
            240,
          );
        });
      }
    }

    test('auch ohne Kostenarten fehlt die Abrechnung, und lösen legt nie eine an', () async {
      for (final name in [
        'Eckdaten speichern', 'nach § 35a festhalten', 'Prüfung abschließen',
        'Einwendung festhalten', 'eine Kostenart speichern', //
      ]) {
        await expectLater(anlaesse[name]!(), throwsA(isA<AbrechnungFehlt>()), reason: name);
      }
      await expectLater(repo.loeseParagraf35a(1), throwsA(isA<AbrechnungFehlt>()));
      await ohneEckdaten();
      await repo.loeseParagraf35a(1);
      await repo.entferneEinwendung(1);
      await ErledigteTermineRepository(db).pruefungOeffnen(1);
      expect(await alleEckdaten(), isEmpty);
    });
  });

  group('Eckdaten speichern', () {
    test('ändert nur die genannten Spalten und schreibt die wirksame Art mit', () async {
      await db.into(db.nebenkosteneckdaten).insert(const NebenkosteneckdatenCompanion(
            id: Value(1),
            verbrauchsanteilHeizung: Value(0.7),
            co2Kosten: Value(12.5),
          ));
      await repo.speichereEckdaten(1, const NebenkosteneckdatenCompanion(personen: Value(4)));
      var e = await eckdaten();
      expect((e.personen, e.verbrauchsanteilHeizung, e.co2Kosten, e.art),
          (4, 0.7, 12.5, 'beides'));
      for (final (wohnform, art) in [
        ('Eigentumswohnung', 'hausgeld'),
        ('Eigenheim', 'hauskosten'),
        ('Miete', 'beides'),
      ]) {
        await repo.speichereEckdaten(
            1, NebenkosteneckdatenCompanion(wohnform: Value(wohnform)));
        e = await eckdaten();
        expect((e.art, e.co2Kosten), (art, 12.5));
      }
      await repo.speichereEckdaten(
          1, const NebenkosteneckdatenCompanion(art: Value('heizkosten')));
      await repo.speichereEckdaten(
          1, const NebenkosteneckdatenCompanion(wohnform: Value('Miete')));
      expect((await eckdaten()).art, 'heizkosten');
    });

    test('Beträge auf den Cent, Anteile und Flächen unverändert, nichts Unendliches', () async {
      await lege();
      await repo.speichereEckdaten(
        1,
        const NebenkosteneckdatenCompanion(
          vorauszahlungSumme: Value(120.005),
          ergebnisLautAbrechnung: Value(-0.001),
          quote: Value(1 / 3),
          wohnflaeche: Value(78.123),
        ),
      );
      final e = await eckdaten();
      expect((e.vorauszahlungSumme, e.quote, e.wohnflaeche), (120.01, 1 / 3, 78.123));
      expect(e.ergebnisLautAbrechnung!.isNegative, isFalse);
      for (final wert in [double.nan, double.infinity, double.negativeInfinity]) {
        for (final daten in [
          NebenkosteneckdatenCompanion(wohnflaeche: Value(wert)),
          NebenkosteneckdatenCompanion(vergleichswert: Value(wert)),
          NebenkosteneckdatenCompanion(vorauszahlungRuecklage: Value(wert)),
          NebenkosteneckdatenCompanion(quote: Value(wert)),
          NebenkosteneckdatenCompanion(co2MengeKg: Value(wert)),
        ]) {
          await expectLater(repo.speichereEckdaten(1, daten), throwsArgumentError);
        }
      }
      expect(await eckdaten(), e);
    });

    test('eine Vorauszahlung im Jahr bleibt ein genaues Zwölftel, auch berichtigt', () async {
      await lege();
      await repo.speichereEckdaten(
          1, const NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(1000 / 12)));
      final vorher = await eckdaten();
      expect(vorher.vorauszahlungMonat, 1000 / 12);
      await repo.speichereEckdaten(1, vorher.toCompanion(false));
      expect(await eckdaten(), vorher);
      await repo.legeBerichtigungAn(1);
      expect((await eckdaten(2)).vorauszahlungMonat, 1000 / 12);
      // Eine neue Abrechnung beginnt mit ganzen Cent.
      await lege(jahr: 2026);
      expect((await eckdaten(3)).vorauszahlungMonat, 83.33);
    });

    test('unverändert gespeicherte Kosten bleiben, geänderte werden ganze Cent', () async {
      await lege();
      final id = await position(1, 'Aufzug', 0);
      await db.update(db.nebenkostenpositionen).write(const NebenkostenpositionenCompanion(
          kostenHaus: Value(1234.567), vorjahrAnteil: Value(98.765)));
      final vorher = (await positionen()).single;
      await repo.speicherePosition(vorher.toCompanion(false), eckdatenId: 1, id: id);
      expect((await positionen()).single, vorher);
      await repo.speicherePosition(
        const NebenkostenpositionenCompanion(
            kostenHaus: Value(1234.568), vorjahrAnteil: Value(98.764)),
        eckdatenId: 1,
        id: id,
      );
      final danach = (await positionen()).single;
      expect((danach.kostenHaus, danach.vorjahrAnteil), (1234.57, 98.76));
    });

    test('ein eingetragener Tag des Zeitraums lässt sich nicht leeren', () async {
      await lege();
      for (final daten in [
        const NebenkosteneckdatenCompanion(von: Value(null)),
        const NebenkosteneckdatenCompanion(bis: Value(null), personen: Value(9)),
      ]) {
        await expectLater(repo.speichereEckdaten(1, daten), throwsArgumentError);
      }
      final e = await eckdaten();
      expect((e.von, e.bis, e.personen), (tag(2025, 1, 1), tag(2025, 12, 31), 1));
    });

    group('mit abgeschlossener Prüfung', () {
      Future<void> zugang(DateTime? am) =>
          repo.speichereEckdaten(1, NebenkosteneckdatenCompanion(erhaltenAm: Value(am)));
      Future<void> abschliessen() => ErledigteTermineRepository(db)
          .pruefungAbschliessen(eckdatenId: 1, am: _heute, bezeichnung: 'Einwendungsfrist');

      setUp(() => lege());

      test('zieht der Haken mit und behält seine Nummer', () async {
        await zugang(tag(2026, 10, 15));
        final fremder = await haken('', tag(2027, 10, 21));
        await abschliessen();
        final eigener = (await alleHaken()).last.$1;
        await zugang(tag(2026, 10, 21));
        expect(fremder, isNot(eigener));
        expect(await alleHaken(), [(eigener, 'einwendungsfrist', '', '2027-10-21')]);
      });

      test('verschwindet der Haken mit dem Zugang, der Prüfstand bleibt', () async {
        await zugang(tag(2026, 10, 15));
        await abschliessen();
        await zugang(null);
        expect(await alleHaken(), isEmpty);
        expect((await eckdaten()).erledigtAm, _heute);
        // Nachträglich entsteht keiner.
        await zugang(tag(2026, 10, 15));
        expect(await alleHaken(), isEmpty);
      });

      test('wechselt der Haken mit der Nutzung seine Art', () async {
        await repo.speichereEckdaten(
          1,
          NebenkosteneckdatenCompanion(
            erhaltenAm: Value(tag(2026, 10, 15)),
            beschlussAm: Value(tag(2026, 5, 20)),
          ),
        );
        await abschliessen();
        await repo.speichereEckdaten(
            1, const NebenkosteneckdatenCompanion(wohnform: Value('Eigentumswohnung')));
        expect((await alleHaken()).single.$2, 'beschlussPruefen');
        expect((await alleHaken()).single.$3, '1');
      });

      test('ohne Prüfstand bleibt ein Haken, wie er ist', () async {
        await zugang(tag(2026, 10, 15));
        final nummer = await haken('', tag(2027, 10, 15));
        await zugang(tag(2026, 10, 21));
        expect(await alleHaken(), [(nummer, 'einwendungsfrist', '', '2027-10-15')]);
      });
    });

    test('festgehaltene Belege ändern sich nie', () async {
      await abrechnung2025();
      await halteFest();
      final vorher = await belege();
      await repo.speichereEckdaten(
          1, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2027, 1, 5))));
      expect(await belege(), vorher);
    });
  });

  test('eine Einwendung gibt es nur bei einer gemieteten Wohnung', () async {
    await lege();
    await repo.halteEinwendungFest(
      eckdatenId: 1,
      am: DateTime.utc(2026, 11, 20, 15),
      notiz: '  Aufzug  ',
      einsicht: (verlangtAm: tag(2026, 11, 1), genommenAm: null),
    );
    var e = await eckdaten();
    expect((e.einwendungAm, e.einwendungNotiz, e.einsichtVerlangtAm),
        (tag(2026, 11, 20), 'Aufzug', tag(2026, 11, 1)));
    await repo.halteEinwendungFest(eckdatenId: 1, am: tag(2026, 11, 21));
    e = await eckdaten();
    expect((e.einwendungNotiz, e.einsichtVerlangtAm), (null, tag(2026, 11, 1)));
    await repo.entferneEinwendung(1);
    e = await eckdaten();
    expect((e.einwendungAm, e.einwendungNotiz), (null, null));
    await repo.speichereEckdaten(
        1, const NebenkosteneckdatenCompanion(wohnform: Value('Eigenheim')));
    await expectLater(
        repo.halteEinwendungFest(eckdatenId: 1, am: _heute), throwsArgumentError);
  });

  group('ersetzen beim Festhalten', () {
    test('räumt die Belege jeder früheren Fassung', () async {
      await abrechnung2025();
      await repo.legeBerichtigungAn(1);
      await repo.legeBerichtigungAn(2);
      await halteFest();
      expect(
        await repo.halteParagraf35aFest(
          eckdatenId: 3,
          steuerjahr: 2026,
          betraege: const [],
          am: _heute,
          ersetzen: true,
        ),
        0,
      );
      // Ohne neue Beträge verschwindet auch nichts.
      expect(await belege(), hasLength(2));
      await repo.halteParagraf35aFest(
        eckdatenId: 3,
        steuerjahr: 2026,
        betraege: betraege,
        am: _heute,
        ersetzen: true,
      );
      expect([for (final b in await belege()) b.nebenkostenNr], [3, 3]);
      expect([for (final e in await alleEckdaten()) e.paragraf35aFestgehaltenAm != null],
          [false, false, true]);
    });
  });

  group('ist eine andere Fassung festgehalten,', () {
    /// Die ursprüngliche und so viele Berichtigungen, dass es [anzahl] Fassungen sind.
    Future<void> fassungen(int anzahl) async {
      await abrechnung2025();
      for (var id = 1; id < anzahl; id++) {
        await repo.legeBerichtigungAn(id);
      }
    }

    Future<void> erwarteAblehnung(int eckdatenId, {bool ersetzen = false}) async {
      final vorher = await inhalt();
      await expectLater(
        halteFest(eckdatenId: eckdatenId, ersetzen: ersetzen),
        throwsA(isA<AndereFassungFestgehalten>()),
      );
      expect(await inhalt(), vorher);
    }

    /// Die zweite Fassung lässt sich danach nicht mehr lesen.
    Future<void> beschaedigeZweite() async {
      await db.customStatement("UPDATE nebenkosteneckdaten SET von = 'gestern' WHERE id = 2");
      expect((await repo.beobachteAbrechnungen().first)[1], isA<UnlesbareEckdaten>());
    }

    /// Die zweite und die dritte berichtigen beide die ursprüngliche.
    Future<void> zweiBerichtigungenDerErsten() async {
      await fassungen(3);
      await db.customStatement('UPDATE nebenkosteneckdaten SET berichtigt_id = 1 WHERE id = 3');
    }

    /// Welche Fassungen festgehalten sind.
    Future<List<int>> festgehalten() async => [
          for (final z in await db
              .customSelect('SELECT id FROM nebenkosteneckdaten '
                  'WHERE paragraf35a_festgehalten_am IS NOT NULL ORDER BY id')
              .get())
            z.read<int>('id'),
        ];

    for (final (anzahl, zuerst, dann) in [
      (2, 1, 2), (2, 2, 1), //
      (3, 1, 2), (3, 1, 3), (3, 2, 1), (3, 2, 3), (3, 3, 1), (3, 3, 2),
    ]) {
      test('von $anzahl die $zuerst., lehnt die $dann. ab, bis sie gelöst ist', () async {
        await fassungen(anzahl);
        expect(await halteFest(eckdatenId: zuerst), 2);
        await erwarteAblehnung(dann);
        // Dieselbe noch einmal bleibt ohne Wirkung und ohne Fehler.
        expect(await halteFest(eckdatenId: zuerst), 0);

        await repo.loeseParagraf35a(zuerst);
        expect(await halteFest(eckdatenId: dann), 2);
        expect({for (final b in await belege()) b.nebenkostenNr}, {dann});
      });
    }

    for (final (zuerst, dann) in [(1, 3), (3, 1), (2, 1), (2, 3)]) {
      test('gilt das auch mit nicht lesbarer Zwischenfassung ($zuerst., dann $dann.)', () async {
        await fassungen(3);
        await halteFest(eckdatenId: zuerst);
        await beschaedigeZweite();
        await erwarteAblehnung(dann);
      });
    }

    test('gilt das auch für eine zweite Berichtigung derselben ursprünglichen', () async {
      await zweiBerichtigungenDerErsten();
      await halteFest(eckdatenId: 2);
      await erwarteAblehnung(3);
    });

    for (final (anzahl, zuerst, dann) in [(2, 1, 2), (3, 1, 2), (3, 1, 3), (3, 2, 3)]) {
      test('von $anzahl die $zuerst., ersetzt die $dann. sie mit „ersetzen“', () async {
        await fassungen(anzahl);
        await halteFest(eckdatenId: zuerst);
        expect(await halteFest(eckdatenId: dann, ersetzen: true), 2);
        expect([for (final b in await belege()) b.nebenkostenNr], [dann, dann]);
        expect(await festgehalten(), [dann]);

        // Noch einmal bleibt es ohne Wirkung; gelöst lässt sie sich neu festhalten.
        expect(await halteFest(eckdatenId: dann, ersetzen: true), 0);
        await repo.loeseParagraf35a(dann);
        expect(await halteFest(eckdatenId: dann), 2);
        expect(await festgehalten(), [dann]);
      });
    }

    for (final zuerst in [1, 2]) {
      test('ersetzt „ersetzen“ die $zuerst. auch bei nicht lesbarer Zwischenfassung', () async {
        await fassungen(3);
        await halteFest(eckdatenId: zuerst);
        await beschaedigeZweite();
        expect(await halteFest(eckdatenId: 3, ersetzen: true), 2);
        expect([for (final b in await belege()) b.nebenkostenNr], [3, 3]);
        expect(await festgehalten(), [3]);
      });
    }

    for (final (zuerst, dann) in [(3, 2), (3, 1), (2, 1)]) {
      test('von 3 die $zuerst., lehnt die $dann. auch mit „ersetzen“ ab', () async {
        await fassungen(3);
        await halteFest(eckdatenId: zuerst);
        await erwarteAblehnung(dann, ersetzen: true);
        // Ohne Beträge und für die festgehaltene selbst gibt es nichts abzulehnen.
        expect(await halteFest(eckdatenId: dann, von: const [], ersetzen: true), 0);
        expect(await halteFest(eckdatenId: zuerst, ersetzen: true), 0);

        await repo.loeseParagraf35a(zuerst);
        expect(await halteFest(eckdatenId: dann, ersetzen: true), 2);
        expect(await festgehalten(), [dann]);
      });
    }

    for (final (zuerst, dann) in [(3, 1), (2, 1)]) {
      test('gilt das mit „ersetzen“ auch bei nicht lesbarer Zwischenfassung ($zuerst., $dann.)',
          () async {
        await fassungen(3);
        await halteFest(eckdatenId: zuerst);
        await beschaedigeZweite();
        await erwarteAblehnung(dann, ersetzen: true);
      });
    }

    for (final (zuerst, dann) in [(2, 3), (3, 2)]) {
      test('gilt das mit „ersetzen“ auch für zwei Berichtigungen der ersten ($zuerst., $dann.)',
          () async {
        await zweiBerichtigungenDerErsten();
        await halteFest(eckdatenId: zuerst);
        await erwarteAblehnung(dann, ersetzen: true);
      });
    }

    test('bleibt mit „ersetzen“ auch die frühere stehen, wenn eine spätere stört', () async {
      await fassungen(3);
      await halteFest(eckdatenId: 3);
      // So kann es aus einer beschädigten Datei kommen: beide zugleich.
      await db.customStatement('UPDATE nebenkosteneckdaten SET paragraf35a_festgehalten_am = '
          '(SELECT paragraf35a_festgehalten_am FROM nebenkosteneckdaten WHERE id = 3) '
          'WHERE id = 1');
      await alterBeleg(1);
      await erwarteAblehnung(2, ersetzen: true);
    });

    for (final zuerst in [1, 2, 3]) {
      test('übergeht die Abgabe der Erklärung alle still (die $zuerst. von 3)', () async {
        await fassungen(3);
        for (final id in [2, 3]) {
          await repo.speichereEckdaten(
              id, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 11, 2))));
        }
        await halteFest(eckdatenId: zuerst);
        final vorher = await inhalt();
        expect(
          await halteParagraf35aFuerAbgabeIn(
            db,
            steuerjahr: 2026,
            abrechnungen: [for (final id in [1, 2, 3]) (abrechnungId: id, betraege: betraege)],
            am: _heute,
          ),
          0,
        );
        expect(await inhalt(), vorher);
      });
    }

    test('stört das keine getrennte Abrechnung derselben Wohnung und keine andere', () async {
      final erste = await ersteWohnung(db);
      final haus = await wohnungAnlegen(ObjekteCompanion.insert(name: 'Ferienhaus'));
      final nummern = [
        await lege(wohnung: erste, art: Abrechnungsart.betriebskosten),
        await lege(wohnung: erste, art: Abrechnungsart.heizkosten),
        await lege(wohnung: haus),
      ];
      for (final id in nummern) {
        expect(await halteFest(eckdatenId: id), 2);
      }
      expect({for (final b in await belege()) b.nebenkostenNr}, {...nummern});
    });
  });

  group('löschen', () {
    test('nimmt die Kostenarten mit und die Belege nur auf Wunsch', () async {
      await abrechnung2025();
      await lege(jahr: 2026);
      await position(1, 'Aufzug', 100);
      await position(2, 'Aufzug', 200);
      await halteFest();
      await halteFest(eckdatenId: 2, steuerjahr: 2027);
      final nummer = await haken('2', tag(2027, 10, 15));

      await repo.loescheAbrechnung(1);
      expect([for (final e in await alleEckdaten()) e.id], [2]);
      expect([for (final p in await repo.beobachtePositionen().first) p.eckdatenId], [2]);
      expect(await belege(), hasLength(4));

      await repo.loescheAbrechnung(2, belegeMitloeschen: true);
      expect([for (final b in await belege()) b.nebenkostenNr], [1, 1]);
      // Der Haken bleibt im Verlauf.
      expect((await alleHaken()).single.$1, nummer);
      expect(await db.einstellung(Einstellung.nebenkostenHoechsteNr), '2');
      await expectLater(repo.loescheAbrechnung(2), throwsA(isA<AbrechnungFehlt>()));
      await expectLater(repo.loeschangaben(2), throwsA(isA<AbrechnungFehlt>()));
    });

    test('der Haken der ersten trägt danach ihre Nummer und geht an keine andere', () async {
      await lege();
      final zugang = NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 2, 1)));
      await repo.speichereEckdaten(1, zugang);
      final eigener = await haken('', tag(2027, 2, 1));
      final frueherer = await haken('', tag(2026, 11, 20));

      await repo.loescheAbrechnung(1);
      expect(await alleHaken(), [
        (eigener, 'einwendungsfrist', '1', '2027-02-01'),
        (frueherer, 'einwendungsfrist', '', '2026-11-20'),
      ]);
      // Eine andere mit demselben Zugang beginnt ohne Haken.
      final andere = await lege(jahr: 2026);
      expect(await repo.speichereEckdaten(andere, zugang), Eckdatenfolge.gespeichert);
      expect(await alleHaken(), [
        (eigener, 'einwendungsfrist', '1', '2027-02-01'),
        (frueherer, 'einwendungsfrist', '', '2026-11-20'),
      ]);
      // Ein früherer Haken ohne Nummer kommt weiterhin dazu.
      expect(
        await repo.speichereEckdaten(
            andere, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2025, 11, 20)))),
        Eckdatenfolge.hakenUebernommen,
      );
      expect((await alleHaken()).last, (frueherer, 'einwendungsfrist', '$andere', '2026-11-20'));
    });

    test('ein einmaliger Posten bleibt, ohne seine Herkunft', () async {
      await lege();
      for (final kennung in ['1', '2']) {
        await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
              name: 'Nachzahlung',
              betrag: -242.25,
              herkunft: const Value(belegherkunftNebenkosten),
              herkunftKennung: Value(kennung),
              herkunftBetrag: const Value(-242.25),
              herkunftFaelligAm: Value(tag(2026, 11, 15)),
            ));
      }
      expect((await repo.loeschangaben(1)).hatPosten, isTrue);
      await repo.loescheAbrechnung(1);
      final [eigener, fremder] = await db.select(db.abrechnungen).get();
      expect(
        (eigener.herkunft, eigener.herkunftKennung, eigener.herkunftBetrag,
            eigener.herkunftFaelligAm, eigener.betrag),
        (null, null, null, null, -242.25),
      );
      expect(fremder.herkunftKennung, '2');
    });

    for (final (geloescht, verweise, summe) in [
      (1, {2: null, 3: 2}, -120.0),
      (2, {1: null, 3: 1}, -120.0),
      (3, {1: null, 2: 1}, -250.0),
    ]) {
      test('von drei Fassungen die $geloescht. – es zählt weiter genau eine', () async {
        await lege();
        await repo.legeBerichtigungAn(1);
        await repo.legeBerichtigungAn(2);
        for (final (i, betrag) in [-300.0, -250.0, -120.0].indexed) {
          await repo.speichereEckdaten(
              i + 1, NebenkosteneckdatenCompanion(ergebnisLautAbrechnung: Value(betrag)));
        }
        await repo.loescheAbrechnung(geloescht);
        final uebrig = await alleEckdaten();
        expect({for (final e in uebrig) e.id: e.berichtigtId}, verweise);
        final staende = berechneAbrechnungen([
          for (final e in uebrig)
            (
              id: e.id,
              wohnungId: e.objektId,
              berichtigtId: e.berichtigtId,
              eckdaten: eckdatenAus(e),
              positionen: const [],
              saetze: (jahr: 2026, haushaltsnah: null, handwerker: null, vorlaeufig: const {}),
            ),
        ]);
        expect(nebenkostensumme(staende, 2025).betrag, summe);
      });
    }

    group('nennen sich Abrechnungen im Kreis,', () {
      Future<void> kreis(Map<int, int> verweise) async {
        for (final _ in verweise.keys) {
          await lege();
        }
        for (final MapEntry(key: id, value: ziel) in verweise.entries) {
          await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id)))
              .write(NebenkosteneckdatenCompanion(berichtigtId: Value(ziel)));
        }
      }

      Future<Map<int, int?>> verweise() async =>
          {for (final e in await alleEckdaten()) e.id: e.berichtigtId};

      for (final (geloescht, uebrig) in [(1, 2), (2, 1)]) {
        test('bleibt von zweien nach dem Löschen der $geloescht. eine ohne Verweis', () async {
          await kreis({1: 2, 2: 1});
          await repo.loescheAbrechnung(geloescht);
          expect(await verweise(), {uebrig: null});
        });
      }

      test('bleibt von dreien erst ein Kreis aus zweien, dann eine ohne Verweis', () async {
        await kreis({1: 3, 2: 1, 3: 2});
        await repo.loescheAbrechnung(1);
        expect(await verweise(), {2: 3, 3: 2});
        await repo.loescheAbrechnung(3);
        expect(await verweise(), {2: null});
      });

      test('lässt sich die zählende berichtigen, die andere nicht', () async {
        await kreis({1: 2, 2: 1});
        final zaehlende = await repo.loeschangaben(2);
        expect((zaehlende.berichtigtId, zaehlende.hatNachfolger), (1, false));
        final ersetzte = await repo.loeschangaben(1);
        expect((ersetzte.berichtigtId, ersetzte.hatNachfolger), (null, true));
        await expectLater(repo.legeBerichtigungAn(1), throwsA(isA<SchonBerichtigt>()));
        expect(await repo.legeBerichtigungAn(2), 3);
      });
    });

    test('ein Verweis auf sich selbst gilt nicht und geht nicht auf andere über', () async {
      await lege();
      await repo.legeBerichtigungAn(1);
      await db.customStatement('UPDATE nebenkosteneckdaten SET berichtigt_id = 1 WHERE id = 1');
      await repo.loescheAbrechnung(1);
      expect((await eckdaten(2)).berichtigtId, isNull);
    });

    test('eine nicht lesbare Abrechnung, auch als einzige', () async {
      await lege();
      await repo.legeBerichtigungAn(1);
      await repo.legeBerichtigungAn(2);
      await alterBeleg(2, betrag: 12.5);
      await position(2, 'Aufzug', 5);
      await db.customStatement(
          "UPDATE nebenkosteneckdaten SET von = 'gestern', berichtigt_id = 'eins' WHERE id = 2");
      expect(await repo.loeschangaben(2), (
        kostenarten: 1,
        belegeLesbar: true,
        belege: 1,
        belegsumme: 12.5,
        hatPosten: false,
        berichtigtId: null,
        hatNachfolger: true,
      ));
      await repo.loescheAbrechnung(2, belegeMitloeschen: true);
      expect(await belege(), isEmpty);
      expect({for (final e in await alleEckdaten()) e.id: e.berichtigtId}, {1: null, 3: null});
      await repo.loescheAbrechnung(3);
      await db.customStatement(
          "UPDATE nebenkosteneckdaten SET bis = 'gestern', abrechnung_nr = 'x' WHERE id = 1");
      expect((await repo.loeschangaben(1)).belegeLesbar, isFalse);
      await expectLater(
          repo.loescheAbrechnung(1, belegeMitloeschen: true), throwsStateError);
      await repo.loescheAbrechnung(1);
      expect(await repo.beobachteAbrechnungen().first, isEmpty);
    });

    test('nur Kostenarten ohne Eckdaten', () async {
      await ohneEckdaten();
      expect((await repo.loeschangaben(1)).kostenarten, 1);
      await repo.loescheAbrechnung(1);
      expect(await repo.beobachtePositionen().first, isEmpty);
      expect(await lege(), 2);
    });

    test('die Angaben nennen beide Nachbarn der Kette', () async {
      await abrechnung2025();
      await repo.legeBerichtigungAn(1);
      await repo.legeBerichtigungAn(2);
      await halteFest();
      final erste = await repo.loeschangaben(1);
      expect((erste.belege, erste.belegsumme, erste.berichtigtId, erste.hatNachfolger),
          (2, 500.4, null, true));
      final mitte = await repo.loeschangaben(2);
      expect((mitte.belege, mitte.berichtigtId, mitte.hatNachfolger), (0, 1, true));
      expect((await repo.loeschangaben(3)).hatNachfolger, isFalse);
    });
  });

  test('eine beschädigte Zeile nimmt die übrigen nicht mit', () async {
    for (final jahr in [2024, 2025, 2026]) {
      await lege(jahr: jahr);
    }
    await repo.legeBerichtigungAn(2);
    for (final wert in ["'gestern'", '9000000000000000000']) {
      await db.customStatement('UPDATE nebenkosteneckdaten SET von = $wert WHERE id = 4');
      final alle = await repo.beobachteAbrechnungen().first;
      expect([for (final a in alle) a is LesbareEckdaten], [true, true, true, false],
          reason: wert);
      final kaputt = alle.last as UnlesbareEckdaten;
      expect((kaputt.id, kaputt.wohnungId, kaputt.abrechnungNr, kaputt.berichtigtId),
          (4, await ersteWohnung(db), 4, 2));
      expect(kaputt.nummerLesbar, isTrue);
      expect(kaputt.fehler, isNotNull);
    }
  });

  group('scheitert der letzte Schritt, ist nichts geschrieben:', () {
    for (final (name, wann, tabelle, vorgang) in <(
      String,
      String,
      String,
      Future<Object?> Function()
    )>[
      (
        'neue Abrechnung',
        'INSERT',
        'nebenkostenpositionen',
        () => lege(jahr: 2027, kostenarten: Kostenartenwahl.vonDerLetzten),
      ),
      ('Berichtigung', 'INSERT', 'nebenkostenpositionen', () => repo.legeBerichtigungAn(1)),
      (
        'übliche Kostenarten',
        'INSERT',
        'nebenkostenpositionen',
        () => repo.legeUeblicheKostenartenAn(wohnungId: 2),
      ),
      (
        'Eckdaten mit Haken',
        'UPDATE',
        'erledigte_termine',
        () => repo.speichereEckdaten(
            1, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 10, 21)))),
      ),
      (
        'löschen',
        'DELETE',
        'nebenkosteneckdaten',
        () => repo.loescheAbrechnung(1, belegeMitloeschen: true),
      ),
      (
        'ersetzen',
        'INSERT',
        'steuerbelege',
        () => repo.halteParagraf35aFest(
              eckdatenId: 2,
              steuerjahr: 2026,
              betraege: betraege,
              am: _heute,
              ersetzen: true,
            ),
      ),
    ]) {
      test(name, () async {
        await abrechnung2025();
        await position(1, 'Aufzug', 100);
        await halteFest();
        await ErledigteTermineRepository(db)
            .pruefungAbschliessen(eckdatenId: 1, am: _heute, bezeichnung: 'Einwendungsfrist');
        await wohnungAnlegen(ObjekteCompanion.insert(name: 'Ferienhaus'));
        if (name == 'ersetzen') await repo.legeBerichtigungAn(1);
        final vorher = await inhalt();
        await stoere(wann, tabelle);
        await expectLater(vorgang(), throwsA(anything));
        expect(await inhalt(), vorher);
      });
    }
  });

  test('eine Datenbank der Version 4 bekommt die Tabellen der Nebenkosten nachgerüstet', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v4.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    await alt.customStatement('DROP TABLE nebenkostenpositionen');
    await alt.customStatement('DROP TABLE nebenkosteneckdaten');
    await alt.customStatement('PRAGMA user_version = 4');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(neu.close);
    final neuesRepo = NebenkostenRepository(neu);
    final id = await neuesRepo.legeUeblicheKostenartenAn(wohnungId: await ersteWohnung(neu));
    await neuesRepo.speichereEckdaten(
      id,
      const NebenkosteneckdatenCompanion(wohnflaeche: Value(85)),
    );
    expect((await neu.select(neu.nebenkosteneckdaten).getSingle()).wohnflaeche, 85);
    expect(await neuesRepo.beobachtePositionen().first, hasLength(16));
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
