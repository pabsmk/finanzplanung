import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _uhr() => DateTime.utc(2026, 12, 23, 9);

final _heute = DateTime.utc(2026, 12, 23);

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

  test('Eckdaten: erst leer, dann eine Zeile, die sich stückweise ändern lässt', () async {
    expect(await repo.beobachteEckdaten().first, isNull);

    await repo.speichereEckdaten(NebenkosteneckdatenCompanion(
      von: Value(DateTime.utc(2025, 1, 1)),
      bis: Value(DateTime.utc(2025, 12, 31)),
      wohnflaeche: const Value(85),
      wohnflaecheHaus: const Value(640),
    ));
    var e = (await repo.beobachteEckdaten().first)!;
    // Nicht genannte Felder starten mit ihren Vorgaben.
    expect((e.wohnform, e.personen, e.einheiten, e.vorauszahlungMonat, e.erhaltenAm),
        ('Miete', 1, 1, 0, null));

    await repo.speichereEckdaten(const NebenkosteneckdatenCompanion(
      vorauszahlungMonat: Value(340),
      personen: Value(3),
    ));
    e = (await repo.beobachteEckdaten().first)!;
    expect((e.vorauszahlungMonat, e.personen, e.wohnflaeche, e.bis),
        (340, 3, 85, DateTime.utc(2025, 12, 31)));
    expect(await db.select(db.nebenkosteneckdaten).get(), hasLength(1));
  });

  test('Positionen: anlegen mit Vorgaben, ändern, löschen', () async {
    await repo.speicherePosition(NebenkostenpositionenCompanion.insert(
      kostenart: 'Grundsteuer',
      schluessel: 'Wohnfläche',
      kostenHaus: const Value(3200),
    ));
    await repo.speicherePosition(
        NebenkostenpositionenCompanion.insert(kostenart: 'Aufzug', schluessel: 'Einheiten'));
    var liste = await repo.beobachtePositionen().first;
    expect(liste.map((p) => (p.kostenart, p.umlagefaehig, p.art35a, p.vorjahrAnteil)),
        [('Grundsteuer', true, '–', null), ('Aufzug', true, '–', null)]);

    await repo.speicherePosition(
      const NebenkostenpositionenCompanion(umlagefaehig: Value(false), kostenHaus: Value(800)),
      id: liste.last.id,
    );
    await repo.loeschePosition(liste.first.id);
    liste = await repo.beobachtePositionen().first;
    expect((liste.single.kostenart, liste.single.umlagefaehig, liste.single.kostenHaus),
        ('Aufzug', false, 800));
  });

  test('die Vorlage legt die üblichen Kostenarten ohne Beträge an', () async {
    await repo.standardkostenartenAnlegen();

    final liste = await repo.beobachtePositionen().first;
    expect(liste, hasLength(16));
    expect(liste.every((p) => p.kostenHaus == 0 && p.vorjahrAnteil == null), isTrue);
    final grundsteuer = liste.first;
    expect((grundsteuer.kostenart, grundsteuer.betrkv, grundsteuer.schluessel),
        ('Grundsteuer', '§ 2 Nr. 1', 'Wohnfläche'));
    // Verwaltung und Kabel-TV sind als nicht umlagefähig vorbelegt.
    expect(liste.where((p) => !p.umlagefaehig).map((p) => p.kostenart),
        ['Kabel-TV (Sammelvertrag)', 'Verwaltungskosten']);
    expect(liste.firstWhere((p) => p.kostenart == 'Hausreinigung').art35a, 'Haushaltsnah');
  });

  /// Die Abrechnung 2025, zugegangen am 15.10.2026.
  Future<void> abrechnung2025() => repo.speichereEckdaten(NebenkosteneckdatenCompanion(
        von: Value(DateTime.utc(2025, 1, 1)),
        bis: Value(DateTime.utc(2025, 12, 31)),
        erhaltenAm: Value(DateTime.utc(2026, 10, 15)),
        wohnflaeche: const Value(85),
      ));

  const betraege = <Paragraf35aBetrag>[
    (art: Paragraf35a.haushaltsnah, betrag: 320.4),
    (art: Paragraf35a.handwerker, betrag: 180),
  ];

  Future<List<SteuerbelegZeile>> belege() =>
      (db.select(db.steuerbelege)..orderBy([(b) => OrderingTerm(expression: b.id)])).get();

  Future<NebenkosteneckdatenZeile> eckdaten() => db.select(db.nebenkosteneckdaten).getSingle();

  Future<int> halteFest({
    int steuerjahr = 2026,
    List<Paragraf35aBetrag> von = betraege,
    DateTime? am,
  }) =>
      repo.halteParagraf35aFest(steuerjahr: steuerjahr, betraege: von, am: am ?? _heute);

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
      expect((e.abrechnungNr, e.paragraf35aFestgehaltenAm), (null, null));
    });

    test('ohne Eckdaten entsteht ihre Zeile mit, und der Beleg trägt den Tag', () async {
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
      final tag = DateTime.utc(2025, 7, 1);
      for (final (von, bis) in [(tag, null), (null, tag)]) {
        await repo.speichereEckdaten(
          NebenkosteneckdatenCompanion(von: Value(von), bis: Value(bis)),
        );
        await halteFest(von: [betraege.first]);
        final beleg = (await belege()).single;
        expect(beleg.notiz, 'aus der Nebenkostenabrechnung');
        expect((beleg.zeitraumVon, beleg.zeitraumBis), (von, bis));
        await repo.loeseParagraf35a();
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
          betraege: betraege,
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
      await repo.speichereEckdaten(NebenkosteneckdatenCompanion(
        von: Value(DateTime.utc(2026, 1, 1)),
        bis: Value(DateTime.utc(2026, 12, 31)),
      ));
      expect(await fuerErklaerung(2026), 0);
      expect(await belege(), isEmpty);
    });
  });

  group('§ 35a lösen', () {
    test('löscht nur die festgehaltenen Belege der laufenden Abrechnung', () async {
      await abrechnung2025();
      await halteFest();
      await repo.beginneAbrechnung(const NebenkosteneckdatenCompanion(), am: _heute);
      await halteFest(steuerjahr: 2027);
      // Von Hand erfasst, wenn auch mit einer Nummer: kein festgehaltener Beleg.
      await SteuerRepository(db).speichereBeleg(SteuerbelegeCompanion.insert(
        datum: _heute,
        beschreibung: 'Treppenhaus',
        steuerkategorie: 'Haushaltsnahe Dienstleistungen',
        betrag: 40,
        nebenkostenNr: const Value(2),
      ));

      await repo.loeseParagraf35a();
      expect(
        [for (final b in await belege()) (b.beschreibung, b.nebenkostenNr, b.steuerjahr)],
        [
          ('Nebenkostenabrechnung – haushaltsnahe Dienstleistungen', 1, 2026),
          ('Nebenkostenabrechnung – Handwerkerleistungen', 1, 2026),
          ('Treppenhaus', 2, null),
        ],
      );
      final e = await eckdaten();
      expect((e.abrechnungNr, e.paragraf35aFestgehaltenAm), (2, null));
      // Danach lässt sich neu festhalten.
      expect(await halteFest(steuerjahr: 2027), 2);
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
      await repo.loeseParagraf35a();
      expect(await belege(), isEmpty);
    });

    test('ohne Eckdaten geschieht nichts', () async {
      await repo.loeseParagraf35a();
      expect(await db.select(db.nebenkosteneckdaten).get(), isEmpty);
    });

    test('lässt sich der Tag nicht leeren, bleiben die Belege', () async {
      await abrechnung2025();
      await halteFest();
      await stoere('UPDATE', 'nebenkosteneckdaten');
      await expectLater(repo.loeseParagraf35a(), throwsA(anything));
      expect(await belege(), hasLength(2));
      expect((await eckdaten()).paragraf35aFestgehaltenAm, _heute);
    });
  });

  group('neue Abrechnung', () {
    final neueEckdaten = NebenkosteneckdatenCompanion(
      von: Value(DateTime.utc(2026, 1, 1)),
      bis: Value(DateTime.utc(2026, 12, 31)),
      erhaltenAm: Value(DateTime.utc(2027, 2, 10)),
    );
    late int hausreinigung;
    late int grundsteuer;

    setUp(() async {
      await abrechnung2025();
      Future<int> position(String art, double kosten) =>
          db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
                kostenart: art,
                schluessel: 'Wohnfläche',
                kostenHaus: Value(kosten),
                vorjahrAnteil: const Value(99),
              ));
      hausreinigung = await position('Hausreinigung', 3200);
      grundsteuer = await position('Grundsteuer', 800);
    });

    /// Kosten und Vorjahr je Kostenart.
    Future<Map<String, (double, double?)>> kosten() async => {
          for (final p in await repo.beobachtePositionen().first)
            p.kostenart: (p.kostenHaus, p.vorjahrAnteil),
        };

    test('hält vorher die bisherigen Beträge fest und macht Anteile zum Vorjahr', () async {
      expect(
        await repo.beginneAbrechnung(
          neueEckdaten,
          vorherFesthalten: (steuerjahr: 2026, betraege: betraege),
          anteileAlsVorjahr: {hausreinigung: 425.005, grundsteuer: 0.001},
          am: _heute,
        ),
        2,
      );
      // Festgehalten mit Nummer und Tagen der bisherigen Abrechnung.
      for (final b in await belege()) {
        expect((b.nebenkostenNr, b.steuerjahr, b.datum), (1, 2026, DateTime.utc(2026, 10, 15)));
        expect(b.zeitraumBis, DateTime.utc(2025, 12, 31));
      }
      expect(await kosten(), {'Hausreinigung': (0.0, 425.01), 'Grundsteuer': (0.0, null)});
      final e = await eckdaten();
      expect((e.abrechnungNr, e.paragraf35aFestgehaltenAm), (2, null));
      expect((e.von, e.bis, e.erhaltenAm),
          (DateTime.utc(2026, 1, 1), DateTime.utc(2026, 12, 31), DateTime.utc(2027, 2, 10)));
      // Nicht Genanntes behält seinen Wert.
      expect(e.wohnflaeche, 85);
    });

    test('ohne Wünsche ändern sich nur Eckdaten und Nummer', () async {
      expect(await repo.beginneAbrechnung(neueEckdaten, am: _heute), 0);
      expect(await belege(), isEmpty);
      expect(await kosten(), {'Hausreinigung': (3200.0, 99.0), 'Grundsteuer': (800.0, 99.0)});
      expect((await eckdaten()).abrechnungNr, 2);
      await repo.beginneAbrechnung(neueEckdaten, am: _heute);
      expect((await eckdaten()).abrechnungNr, 3);
    });

    test('schon Festgehaltenes bleibt und entsteht nicht ein zweites Mal', () async {
      await halteFest(steuerjahr: 2025);
      expect(
        await repo.beginneAbrechnung(
          neueEckdaten,
          vorherFesthalten: (steuerjahr: 2026, betraege: betraege),
          am: _heute,
        ),
        0,
      );
      expect([for (final b in await belege()) b.steuerjahr], [2025, 2025]);
      expect((await eckdaten()).paragraf35aFestgehaltenAm, isNull);
    });

    test('zwei Abrechnungen im selben Steuerjahr zählen beide', () async {
      await halteFest(von: const [(art: Paragraf35a.haushaltsnah, betrag: 300)]);
      await repo.beginneAbrechnung(neueEckdaten, am: _heute);
      expect(await halteFest(von: const [(art: Paragraf35a.haushaltsnah, betrag: 320.4)]), 1);
      expect(
        [for (final b in await belege()) (b.nebenkostenNr, b.steuerjahr, b.betrag)],
        [(1, 2026, 300), (2, 2026, 320.4)],
      );
    });

    test('ohne bisherige Eckdaten beginnt sie mit Nummer 2', () async {
      await db.delete(db.nebenkosteneckdaten).go();
      expect(
        await repo.beginneAbrechnung(
          neueEckdaten,
          vorherFesthalten: (steuerjahr: 2025, betraege: betraege),
          am: _heute,
        ),
        2,
      );
      final e = await eckdaten();
      expect((e.id, e.abrechnungNr, e.paragraf35aFestgehaltenAm), (1, 2, null));
      expect({for (final b in await belege()) b.nebenkostenNr}, {1});
    });

    test('unendliche Beträge weist es ab, und nichts ist geschrieben', () async {
      await expectLater(
        repo.beginneAbrechnung(
          neueEckdaten,
          vorherFesthalten: (steuerjahr: 2026, betraege: betraege),
          anteileAlsVorjahr: {hausreinigung: 1, grundsteuer: double.nan},
          am: _heute,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repo.beginneAbrechnung(
          neueEckdaten,
          vorherFesthalten: (
            steuerjahr: 2026,
            betraege: const [(art: Paragraf35a.haushaltsnah, betrag: double.infinity)],
          ),
          anteileAlsVorjahr: {hausreinigung: 1},
          am: _heute,
        ),
        throwsArgumentError,
      );
      expect(await belege(), isEmpty);
      expect((await kosten())['Hausreinigung'], (3200.0, 99.0));
      expect((await eckdaten()).abrechnungNr, isNull);
    });

    test('unendliche Werte in den neuen Eckdaten weist es ab, und nichts ist geschrieben',
        () async {
      final vorher = await eckdaten();
      for (final wert in [double.nan, double.infinity, double.negativeInfinity]) {
        for (final neu in [
          NebenkosteneckdatenCompanion(vorauszahlungMonat: Value(wert)),
          NebenkosteneckdatenCompanion(vergleichswert: Value(wert)),
          NebenkosteneckdatenCompanion(wohnflaeche: Value(wert)),
          NebenkosteneckdatenCompanion(wohnflaecheHaus: Value(wert)),
        ]) {
          await expectLater(
            repo.beginneAbrechnung(
              neu,
              vorherFesthalten: (steuerjahr: 2026, betraege: betraege),
              anteileAlsVorjahr: {hausreinigung: 425},
              am: _heute,
            ),
            throwsArgumentError,
          );
        }
      }
      expect(await eckdaten(), vorher);
      expect(await belege(), isEmpty);
      expect(await kosten(), {'Hausreinigung': (3200.0, 99.0), 'Grundsteuer': (800.0, 99.0)});
    });

    test('die Vorauszahlung steht auf den Cent da, Richtwert und Flächen wie eingegeben',
        () async {
      await repo.beginneAbrechnung(
        const NebenkosteneckdatenCompanion(
          vorauszahlungMonat: Value(120.005),
          vergleichswert: Value(2.875),
          wohnflaeche: Value(85.125),
          wohnflaecheHaus: Value(640.375),
        ),
        am: _heute,
      );
      final e = await eckdaten();
      expect(
        (e.vorauszahlungMonat, e.vergleichswert, e.wohnflaeche, e.wohnflaecheHaus),
        (120.01, 2.875, 85.125, 640.375),
      );
    });

    test('scheitern die neuen Eckdaten, bleibt alles wie vorher', () async {
      final vorher = await eckdaten();
      // Nur der letzte Schritt scheitert: Das Festhalten davor setzt Nummer 1.
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON nebenkosteneckdaten '
          "WHEN NEW.abrechnung_nr = 2 BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(
        repo.beginneAbrechnung(
          neueEckdaten,
          vorherFesthalten: (steuerjahr: 2026, betraege: betraege),
          anteileAlsVorjahr: {hausreinigung: 425, grundsteuer: 85},
          am: _heute,
        ),
        throwsA(anything),
      );
      expect(await eckdaten(), vorher);
      expect(await belege(), isEmpty);
      expect(await kosten(), {'Hausreinigung': (3200.0, 99.0), 'Grundsteuer': (800.0, 99.0)});
    });
  });

  test('der Strom der festgehaltenen Belege folgt der laufenden Abrechnung', () async {
    final anzahlen = <int>[];
    var letzte = <SteuerbelegZeile>[];
    final abo = repo.beobachteFestgehaltene35a().listen((b) {
      letzte = b;
      anzahlen.add(b.length);
    });
    addTearDown(abo.cancel);
    Future<void> bis(int anzahl) async {
      for (var i = 0; i < 200 && (anzahlen.isEmpty || anzahlen.last != anzahl); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(anzahlen.last, anzahl);
    }

    await bis(0);
    // Noch ohne Nummer in den Eckdaten zählt die Abrechnung als Nummer 1.
    await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: _heute,
          beschreibung: 'Hausreinigung',
          steuerkategorie: 'Haushaltsnahe Dienstleistungen',
          betrag: 50,
          herkunft: const Value(belegherkunftNebenkosten),
          nebenkostenNr: const Value(1),
        ));
    await bis(1);
    await abrechnung2025();
    await halteFest();
    await bis(3);
    // Hier ändern sich nur die Eckdaten, kein Beleg.
    await repo.beginneAbrechnung(const NebenkosteneckdatenCompanion(), am: _heute);
    await bis(0);
    // Von Hand erfasst, wenn auch mit der laufenden Nummer: nicht festgehalten.
    await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: _heute,
          beschreibung: 'Treppenhaus',
          steuerkategorie: 'Haushaltsnahe Dienstleistungen',
          betrag: 40,
          nebenkostenNr: const Value(2),
        ));
    await halteFest(steuerjahr: 2027);
    await bis(2);
    expect(
      [for (final b in letzte) (b.beschreibung, b.nebenkostenNr, b.steuerjahr)],
      [
        ('Nebenkostenabrechnung – haushaltsnahe Dienstleistungen', 2, 2027),
        ('Nebenkostenabrechnung – Handwerkerleistungen', 2, 2027),
      ],
    );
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
    await neuesRepo.speichereEckdaten(const NebenkosteneckdatenCompanion(wohnflaeche: Value(85)));
    await neuesRepo.standardkostenartenAnlegen();
    expect((await neuesRepo.beobachteEckdaten().first)!.wohnflaeche, 85);
    expect(await neuesRepo.beobachtePositionen().first, hasLength(16));
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
