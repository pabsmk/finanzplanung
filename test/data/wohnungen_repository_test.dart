import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/wohnungen_repository.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  late AppDatenbank db;
  late WohnungenRepository repo;
  late int erste;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
  const ferienhaus = Wohnungseingabe(name: 'Ferienhaus', nutzung: Wohnform.eigenheim);
  final gestoert = throwsA(predicate((e) => '$e'.contains('gestört')));

  Matcher ungueltig(String grund) =>
      throwsA(isA<WohnungUngueltig>().having((f) => '$f', 'Text', grund));

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
    repo = WohnungenRepository(db);
    erste = await ersteWohnung(db);
  });
  tearDown(() => db.close());

  Future<List<ObjektZeile>> zeilen() =>
      (db.select(db.objekte)..orderBy([(o) => OrderingTerm(expression: o.id)])).get();
  Future<ObjektZeile> zeile(int id) =>
      (db.select(db.objekte)..where((o) => o.id.equals(id))).getSingle();
  Future<Wohnung> wohnung(int id) async => wohnungAus(await zeile(id));
  Future<int> zaehler(String name, {int? wohnung, bool vorrat = false}) =>
      ZaehlerRepository(db).speichereZaehler(ZaehlerCompanion.insert(
        name: name,
        medium: 'Strom',
        istVorrat: Value(vorrat),
        objektId: Value(wohnung ?? erste),
      ));
  Future<void> abrechnung(int id, NebenkosteneckdatenCompanion daten) => db
      .into(db.nebenkosteneckdaten)
      .insert(daten.copyWith(id: Value(id), objektId: Value(erste)));
  Future<List<NebenkosteneckdatenZeile>> abrechnungen() => db.select(db.nebenkosteneckdaten).get();
  Future<int> position(String schluessel, double kosten, {int? eckdaten}) =>
      db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
            kostenart: schluessel,
            schluessel: schluessel,
            kostenHaus: Value(kosten),
            eckdatenId: Value(eckdaten),
          ));

  /// Die Angaben der Wohnung, wie der Dialog sie unverändert zurückgibt.
  Wohnungseingabe wie(Wohnung w, {String? name, int? personen, double? flaeche}) =>
      Wohnungseingabe(
        name: name ?? w.name,
        nutzung: w.nutzung,
        wohnflaeche: flaeche ?? w.wohnflaeche,
        personen: personen ?? w.personen,
        quote: w.quote,
        meaEigen: w.meaEigen,
        meaGesamt: w.meaGesamt,
        selbstBewohnt: w.selbstBewohnt,
        hauptsaechlich: w.hauptsaechlich,
        pauschale: w.pauschale,
        eingezogenAm: w.eingezogenAm,
      );

  test('eine neue Datenbank hat genau eine Wohnung, die hauptsächlich bewohnte', () async {
    final w = (await repo.beobachte().first).single;
    expect((w.name, w.nutzung, w.hauptsaechlich, w.selbstBewohnt, w.position),
        ('Wohnung', Wohnform.miete, true, true, 1));
  });

  test('Unbrauchbares in der Zeile gilt als nicht angegeben', () async {
    await db.customStatement("UPDATE objekte SET wohnform = 'Unsinn', wohnflaeche = -1, "
        'personen = 0, quote = 1.5, mea_eigen = 9, mea_gesamt = 3');
    final w = await wohnung(erste);
    expect((w.nutzung, w.wohnflaeche, w.personen, w.quote, w.meaEigen, w.meaGesamt),
        (Wohnform.miete, null, null, null, null, null));
    await repo.aendern(erste, wie(w, name: 'Neu'));
    final z = await zeile(erste);
    expect((z.name, z.wohnform, z.quote, z.meaEigen), ('Neu', 'Miete', null, null));
  });

  group('anlegen', () {
    test('ans Ende, Leeres bleibt NULL, „hauptsächlich“ wandert mit', () async {
      final id = await repo.anlegen(ferienhaus);
      expect(
        await zeile(id),
        ObjektZeile(
          id: id,
          name: 'Ferienhaus',
          wohnform: 'Eigenheim',
          hauptwohnung: false,
          position: 2,
        ),
      );
      expect((await zeile(erste)).hauptwohnung, true);

      final dritte = await repo.anlegen(Wohnungseingabe(
        name: ' Wohnung Lindenstraße ',
        nutzung: Wohnform.miete,
        wohnflaeche: 78.5,
        personen: 2,
        hauptsaechlich: true,
        pauschale: true,
        eingezogenAm: DateTime(2027, 1, 1, 12),
      ));
      final z = await zeile(dritte);
      expect((z.name, z.nebenkostenPauschale, z.selbstBewohnt, z.eingezogenAm, z.position),
          ('Wohnung Lindenstraße', true, null, tag(2027, 1, 1), 3));
      expect([for (final o in await zeilen()) o.hauptwohnung], [false, false, true]);
    });

    test('„selbst“ nein wird ausdrücklich gespeichert', () async {
      final id = await repo.anlegen(
          const Wohnungseingabe(name: 'x', nutzung: Wohnform.miete, selbstBewohnt: false));
      expect((await zeile(id)).selbstBewohnt, false);
    });

    test('ein Fehler schreibt nichts', () async {
      final vorher = await zeilen();
      await expectLater(
        repo.anlegen(const Wohnungseingabe(name: ' ', nutzung: Wohnform.miete)),
        ungueltig('Der Name fehlt.'),
      );
      await expectLater(
        repo.anlegen(const Wohnungseingabe(
            name: ' wohnung', nutzung: Wohnform.miete, hauptsaechlich: true)),
        throwsA(isA<WohnungsnameVergeben>()
            .having((f) => f.name, 'Name', 'wohnung')
            .having((f) => '$f', 'Text', 'Diesen Namen gibt es schon.')),
      );
      // Auch ein Fehler beim letzten Schreiben nimmt alles davor zurück.
      await position('Personen', 240);
      await db.customStatement('CREATE TRIGGER s BEFORE INSERT ON objekte '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(
        repo.anlegen(const Wohnungseingabe(
            name: 'Zweite', nutzung: Wohnform.miete, hauptsaechlich: true)),
        gestoert,
      );
      expect(await zeilen(), vorher);
      expect(await abrechnungen(), isEmpty);
    });
  });

  group('die zweite Wohnung ändert keine Zahl', () {
    Future<List<Object?>> ergebnis() async {
      final container = ProviderContainer(overrides: [
        datenbankProvider.overrideWithValue(db),
        stichtagProvider.overrideWithValue(tag(2026, 12, 3)),
      ]);
      try {
        final abo = container.listen(nebenkostenuebersichtProvider, (_, _) {});
        while (!abo.read().hasValue) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final e = abo.read().requireValue.lesbare.single.ergebnis;
        return [for (final p in e.positionen) p.meinAnteil, e.kostenGesamt, e.nachgerechnet];
      } finally {
        container.dispose();
      }
    }

    for (final (name, nutzung) in [
      ('gemietet mit zwei Personen', Wohnform.miete),
      ('eigenes Haus', Wohnform.eigenheim),
    ]) {
      test(name, () async {
        await repo.aendern(
          erste,
          Wohnungseingabe(name: 'Wohnung', nutzung: nutzung, wohnflaeche: 120, personen: 2),
        );
        await position('Personen', 240);
        await position('Wohnfläche', 3200);
        await position('Einheiten', 90);
        await position('Direkt / Verbrauch', 55.5, eckdaten: 1);
        final vorher = await ergebnis();

        await repo.anlegen(ferienhaus);

        expect(await ergebnis(), vorher);
        final z = (await abrechnungen()).single;
        expect((z.id, z.objektId, z.wohnform, z.personen, z.wohnflaeche, z.abrechnungNr, z.art),
            (1, erste, 'Miete', 1, 0.0, null, null));
      });
    }

    test('ohne Kostenarten entsteht keine Abrechnung', () async {
      await repo.anlegen(ferienhaus);
      expect(await abrechnungen(), isEmpty);
    });

    test('vorhandene Eckdaten bleiben unberührt', () async {
      await abrechnung(1, const NebenkosteneckdatenCompanion(personen: Value(3)));
      await position('Personen', 240, eckdaten: 1);
      final vorher = await abrechnungen();
      await repo.anlegen(ferienhaus);
      expect(await abrechnungen(), vorher);
    });
  });

  group('ändern', () {
    test('unverändert gespeichert bleibt die ganze Zeile gleich', () async {
      await db.customStatement("UPDATE objekte SET wohnform = 'Eigentumswohnung', "
          'wohnflaeche = 78.12345678, personen = 2, quote = 0.3333, mea_eigen = 87.12345678, '
          "mea_gesamt = 1000, eingezogen_am = '2020-05-01', beendet_am = '2026-11-30', "
          'hauptwohnung = 0, position = 4, zahlung_vertrag_id = 7');
      final vorher = await zeile(erste);
      await repo.aendern(erste, wie(await wohnung(erste)));
      expect(await zeile(erste), vorher);
      await repo.aendern(erste, wie(await wohnung(erste), name: 'Ferienhaus'));
      expect(await zeile(erste), vorher.copyWith(name: 'Ferienhaus'));
    });

    test('der Wechsel zu „Gemietet“ leert Anteil und Miteigentumsanteile', () async {
      await db.customStatement("UPDATE objekte SET wohnform = 'Eigentumswohnung', quote = 0.5, "
          'mea_eigen = 87, mea_gesamt = 1000');
      await repo.aendern(
        erste,
        const Wohnungseingabe(
            name: 'Wohnung', nutzung: Wohnform.miete, quote: 0.5, meaEigen: 87, meaGesamt: 1000),
      );
      final z = await zeile(erste);
      expect((z.wohnform, z.quote, z.meaEigen, z.meaGesamt), ('Miete', null, null, null));
    });

    test('höchstens eine ist hauptsächlich bewohnt, und nur eine laufende', () async {
      final zweite = await repo.anlegen(ferienhaus);
      const neu = Wohnungseingabe(
          name: 'Ferienhaus', nutzung: Wohnform.eigenheim, hauptsaechlich: true);
      await repo.aendern(zweite, neu);
      expect([for (final z in await zeilen()) z.hauptwohnung], [false, true]);

      await repo.beenden(zweite, am: tag(2026, 12, 1));
      final vorher = await zeilen();
      await expectLater(repo.aendern(zweite, neu),
          ungueltig('Nur eine laufende Wohnung kann hauptsächlich bewohnt sein.'));
      expect(await zeilen(), vorher);
    });

    test('unbekannte id, fremder Name und Einzug nach dem letzten Tag', () async {
      final zweite = await repo.anlegen(ferienhaus);
      await expectLater(
        repo.aendern(99, ferienhaus),
        throwsA(isA<WohnungFehlt>()
            .having((f) => '$f', 'Text', 'Diese Wohnung gibt es nicht mehr.')),
      );
      await expectLater(
        repo.aendern(zweite, const Wohnungseingabe(name: 'WOHNUNG', nutzung: Wohnform.miete)),
        throwsA(isA<WohnungsnameVergeben>()),
      );
      await repo.beenden(zweite, am: tag(2026, 6, 30));
      await expectLater(
        repo.aendern(
          zweite,
          Wohnungseingabe(
            name: 'Ferienhaus',
            nutzung: Wohnform.eigenheim,
            eingezogenAm: tag(2026, 7, 1),
          ),
        ),
        ungueltig('Der Einzug liegt nach dem letzten Tag.'),
      );
    });
  });

  group('ändern samt Abrechnung', () {
    setUp(() => repo.aendern(
          erste,
          const Wohnungseingabe(
              name: 'Wohnung', nutzung: Wohnform.miete, wohnflaeche: 64, personen: 2),
        ));

    test('nur geänderte Angaben, nur die genannte Abrechnung', () async {
      for (final id in [1, 2]) {
        await abrechnung(
          id,
          const NebenkosteneckdatenCompanion(
            wohnflaeche: Value(60),
            wohnflaecheHaus: Value(300),
            personen: Value(2),
            personenHaus: Value(5),
            mitQuote: Value(false),
          ),
        );
      }
      final vorher = await abrechnungen();
      await repo.aendern(
        erste,
        wie(await wohnung(erste), personen: 3),
        auchAbrechnungen: [2],
      );
      expect(await abrechnungen(), [vorher.first, vorher.last.copyWith(personen: 3)]);
    });

    test('Wohnfläche und Miteigentumsanteile', () async {
      const vorher = Wohnungseingabe(
          name: 'Wohnung', nutzung: Wohnform.eigentumswohnung, wohnflaeche: 60, personen: 2);
      await repo.aendern(erste, vorher);
      await abrechnung(
        1,
        const NebenkosteneckdatenCompanion(
          wohnform: Value('Eigentumswohnung'),
          wohnflaeche: Value(60),
          wohnflaecheHaus: Value(300),
        ),
      );
      final alt = (await abrechnungen()).single;
      await repo.aendern(
        erste,
        const Wohnungseingabe(
          name: 'Wohnung',
          nutzung: Wohnform.eigentumswohnung,
          wohnflaeche: 64,
          personen: 2,
          meaEigen: 87,
          meaGesamt: 1000,
        ),
        auchAbrechnungen: [1],
      );
      expect(
        (await abrechnungen()).single,
        alt.copyWith(
          wohnflaeche: 64,
          meaEigen: const Value(87),
          meaGesamt: const Value(1000),
        ),
      );
    });

    test('die Art folgt der Nutzung, der Anteil nur bei Eigentum', () async {
      await abrechnung(
          1, const NebenkosteneckdatenCompanion(art: Value('heizkosten'), personen: Value(2)));
      const alsHalbe = Wohnungseingabe(
          name: 'Wohnung', nutzung: Wohnform.eigentumswohnung, personen: 2, quote: 0.5);
      await repo.aendern(erste, alsHalbe, auchAbrechnungen: [1]);
      var z = (await abrechnungen()).single;
      // Zwei Personen passen nicht zu einer im Haus – das zählt aber nur, wenn
      // die Änderung sie berührt.
      expect((z.wohnform, z.art, z.quote, z.personen), ('Eigentumswohnung', 'hausgeld', 0.5, 2));

      await repo.aendern(
        erste,
        const Wohnungseingabe(name: 'Wohnung', nutzung: Wohnform.eigentumswohnung, personen: 2),
        auchAbrechnungen: [1],
      );
      expect((await abrechnungen()).single.quote, null, reason: 'gehört jetzt ganz uns');

      await repo.aendern(erste, alsHalbe, auchAbrechnungen: [1]);
      await (db.update(db.nebenkosteneckdaten)).write(
          const NebenkosteneckdatenCompanion(mitQuote: Value(true), personenHaus: Value(4)));
      await repo.aendern(
        erste,
        const Wohnungseingabe(name: 'Wohnung', nutzung: Wohnform.miete, personen: 2),
        auchAbrechnungen: [1],
      );
      z = (await abrechnungen()).single;
      expect((z.wohnform, z.art, z.quote, z.mitQuote), ('Miete', 'beides', null, true));
    });

    test('eine passende Art und ein Anteil an einer gemieteten Abrechnung bleiben', () async {
      await repo.aendern(
          erste, const Wohnungseingabe(name: 'Wohnung', nutzung: Wohnform.eigenheim, personen: 2));
      await abrechnung(1, const NebenkosteneckdatenCompanion(art: Value('heizkosten')));
      final vorher = (await abrechnungen()).single;
      await repo.aendern(
        erste,
        const Wohnungseingabe(
            name: 'Wohnung', nutzung: Wohnform.eigenheim, personen: 2, quote: 0.5),
        auchAbrechnungen: [1],
      );
      expect((await abrechnungen()).single, vorher);
      await repo.aendern(
        erste,
        const Wohnungseingabe(name: 'Wohnung', nutzung: Wohnform.miete, personen: 2),
        auchAbrechnungen: [1],
      );
      expect((await abrechnungen()).single, vorher);
    });

    test('mit der Nutzung zieht der Haken einer abgeschlossenen Prüfung um', () async {
      const miete = Wohnungseingabe(name: 'Wohnung', nutzung: Wohnform.miete);
      const eigentum = Wohnungseingabe(name: 'Wohnung', nutzung: Wohnform.eigentumswohnung);
      final termine = ErledigteTermineRepository(db);
      Future<List<(String, String, String)>> haken() async => [
            for (final h in await db.select(db.erledigteTermine).get())
              (h.art, h.kennung, h.anlass),
          ];
      await abrechnung(2, NebenkosteneckdatenCompanion(erhaltenAm: Value(tag(2026, 10, 15))));
      await termine.pruefungAbschliessen(
          eckdatenId: 2, am: tag(2026, 12, 3), bezeichnung: 'Einwendungsfrist');
      expect(await haken(), [('einwendungsfrist', '2', '2027-10-15')]);

      // Ohne Beschluss gibt es beim Eigentum keinen Prüftermin.
      await repo.aendern(erste, eigentum, auchAbrechnungen: [2]);
      expect(await haken(), isEmpty);
      expect((await abrechnungen()).single.erledigtAm, tag(2026, 12, 3));

      await (db.update(db.nebenkosteneckdaten))
          .write(NebenkosteneckdatenCompanion(beschlussAm: Value(tag(2026, 11, 20))));
      await termine.pruefungAbschliessen(
          eckdatenId: 2, am: tag(2026, 12, 3), bezeichnung: 'Beschluss');
      expect((await haken()).single.$1, 'beschlussPruefen');
      await repo.aendern(erste, miete, auchAbrechnungen: [2]);
      expect(await haken(), [('einwendungsfrist', '2', '2027-10-15')]);

      // Ist die Prüfung offen, bleibt ein Haken, wie er ist.
      await (db.update(db.nebenkosteneckdaten))
          .write(const NebenkosteneckdatenCompanion(erledigtAm: Value(null)));
      await repo.aendern(erste, eigentum, auchAbrechnungen: [2]);
      expect(await haken(), [('einwendungsfrist', '2', '2027-10-15')]);
    });

    test('was nicht zum ganzen Haus passt oder fehlt, lässt auch die Wohnung alt', () async {
      for (final (id, haus) in [(1, 9), (2, 3)]) {
        await abrechnung(
          id,
          NebenkosteneckdatenCompanion(
            personenHaus: Value(haus),
            bis: Value(tag(2025, 12, 31)),
            art: const Value('heizkosten'),
          ),
        );
      }
      final wohnungen = await zeilen();
      final vorher = await abrechnungen();
      final neu = wie(await wohnung(erste), personen: 4);
      await expectLater(
        repo.aendern(erste, neu, auchAbrechnungen: [2]),
        ungueltig('In der Abrechnung stehen 3 Personen im Haus. Ändere zuerst dort die Angaben.'),
      );
      await expectLater(
        repo.aendern(erste, neu, auchAbrechnungen: [1, 2]),
        ungueltig('In „Heizkosten 2025“ stehen 3 Personen im Haus. '
            'Ändere zuerst dort die Angaben.'),
      );
      await expectLater(
        repo.aendern(erste, neu, auchAbrechnungen: [1, 9]),
        throwsA(isA<AbrechnungFehlt>()
            .having((f) => '$f', 'Text', 'Diese Abrechnung gibt es nicht mehr.')),
      );
      await db.customStatement('CREATE TRIGGER s BEFORE UPDATE ON nebenkosteneckdaten '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(repo.aendern(erste, neu, auchAbrechnungen: [1]), gestoert);
      expect(await zeilen(), wohnungen);
      expect(await abrechnungen(), vorher);
    });
  });

  test('hauptsächlich bewohnt: im selben Zug nur eine, nur laufend und selbst bewohnt', () async {
    final zweite = await repo.anlegen(ferienhaus);
    final vermietet = await repo.anlegen(
        const Wohnungseingabe(name: 'x', nutzung: Wohnform.miete, selbstBewohnt: false));
    await repo.hauptsaechlichSetzen(zweite);
    expect([for (final z in await zeilen()) z.hauptwohnung], [false, true, false]);

    const grund = 'Nur eine laufende Wohnung, in der ihr selbst wohnt, kann hauptsächlich '
        'bewohnt sein.';
    await expectLater(repo.hauptsaechlichSetzen(vermietet), ungueltig(grund));
    await repo.beenden(erste, am: tag(2026, 12, 1));
    await expectLater(repo.hauptsaechlichSetzen(erste), ungueltig(grund));
    await expectLater(repo.hauptsaechlichSetzen(99), throwsA(isA<WohnungFehlt>()));
    expect([for (final z in await zeilen()) z.hauptwohnung], [false, true, false]);
  });

  test('verschieben: gleiche Positionen, Rand und beendete dazwischen', () async {
    final b = await repo.anlegen(const Wohnungseingabe(name: 'b', nutzung: Wohnform.miete));
    final c = await repo.anlegen(const Wohnungseingabe(name: 'c', nutzung: Wohnform.miete));
    Future<List<int>> folge() async => [for (final w in await repo.beobachte().first) w.id];
    await db.customStatement('UPDATE objekte SET position = 1');

    await repo.verschieben(c, nachOben: true);
    expect(await folge(), [erste, c, b]);
    await repo.verschieben(erste, nachOben: true);
    await repo.verschieben(b, nachOben: false);
    await repo.verschieben(99, nachOben: true);
    expect(await folge(), [erste, c, b]);

    await repo.beenden(c, am: tag(2026, 12, 1));
    await repo.verschieben(b, nachOben: true);
    expect(await folge(), [b, c, erste]);
    // Die einzige beendete hat keine Nachbarin.
    await repo.verschieben(c, nachOben: true);
    expect(await folge(), [b, c, erste]);
  });

  group('beenden', () {
    late int zweite;
    setUp(() async {
      zweite = await repo.anlegen(Wohnungseingabe(
        name: 'Ferienhaus',
        nutzung: Wohnform.eigenheim,
        eingezogenAm: tag(2026, 5, 1),
      ));
    });

    test('am Einzugstag, davor nicht und nicht zweimal', () async {
      final vorher = await zeilen();
      await expectLater(repo.beenden(zweite, am: tag(2026, 4, 30)),
          ungueltig('Der letzte Tag liegt vor dem Einzug.'));
      await expectLater(repo.beenden(99, am: tag(2026, 5, 1)), throwsA(isA<WohnungFehlt>()));
      expect(await zeilen(), vorher);

      await repo.beenden(zweite, am: DateTime(2026, 5, 1, 18));
      expect((await zeile(zweite)).beendetAm, tag(2026, 5, 1));
      await expectLater(repo.beenden(zweite, am: tag(2026, 12, 1)),
          ungueltig('Die Wohnung ist schon beendet.'));
    });

    test('schließt die gewählten Zähler am selben Tag ab, auch bei der letzten', () async {
      final [a, b, c] = [
        for (final n in ['Strom', 'Gas', 'Wasser']) await zaehler(n),
      ];
      await repo.beenden(erste, am: tag(2026, 12, 1), zaehlerAbschliessen: [a, c]);
      final tage = {
        for (final z in await db.select(db.zaehler).get()) z.id: (z.name, z.abgeschlossenAm),
      };
      expect(tage, {
        a: ('Strom', tag(2026, 12, 1)),
        b: ('Gas', null),
        c: ('Wasser', tag(2026, 12, 1)),
      });
      await repo.beenden(zweite, am: tag(2026, 12, 1));
      expect([for (final w in await repo.beobachte().first) w.istBeendet], [true, true]);
    });

    test('ein Zähler einer anderen Wohnung läuft weiter, ein gelöschter hält auf', () async {
      final eigener = await zaehler('Wasser', wohnung: zweite);
      final fremder = await zaehler('Strom');
      final ohne = await zaehler('Gas');
      await (db.update(db.zaehler)..where((z) => z.id.equals(ohne)))
          .write(const ZaehlerCompanion(objektId: Value(null)));
      await expectLater(
        repo.beenden(zweite, am: tag(2026, 12, 1), zaehlerAbschliessen: [eigener, 99]),
        throwsA(isA<ZaehlerFehlt>()),
      );
      expect((await zeile(zweite)).beendetAm, null);
      await repo.beenden(zweite,
          am: tag(2026, 12, 1), zaehlerAbschliessen: [fremder, ohne, eigener]);
      expect(
        {for (final z in await db.select(db.zaehler).get()) z.id: z.abgeschlossenAm},
        {eigener: tag(2026, 12, 1), fremder: null, ohne: null},
      );
    });

    test('scheitert ein Zähler, ist nichts geschrieben', () async {
      final a = await zaehler('Gas');
      final b = await zaehler('Strom');
      await ZaehlerRepository(db)
          .speichereStand(zaehlerId: b, datum: tag(2026, 12, 5), stand: 1);
      await expectLater(
        repo.beenden(erste,
            am: tag(2026, 12, 1), hauptsaechlichDanach: zweite, zaehlerAbschliessen: [a, b]),
        throwsA(isA<ZaehlerAbschlussUngueltig>().having(
            (f) => '$f', 'Text', 'Strom: Danach gibt es noch eine Ablesung (05.12.2026)')),
      );
      expect((await zeile(erste)).beendetAm, null);
      expect((await zeile(erste)).hauptwohnung, true);
      expect([for (final z in await db.select(db.zaehler).get()) z.abgeschlossenAm], [null, null]);
    });

    test('„hauptsächlich“ geht an die genannte oder bleibt offen', () async {
      await repo.beenden(erste, am: tag(2026, 12, 1), hauptsaechlichDanach: zweite);
      expect([for (final z in await zeilen()) z.hauptwohnung], [false, true]);
      await repo.beenden(zweite, am: tag(2026, 12, 1));
      expect([for (final z in await zeilen()) z.hauptwohnung], [false, false]);
    });

    test('eine unpassende Nachfolgerin hält alles auf', () async {
      final vermietet = await repo.anlegen(
          const Wohnungseingabe(name: 'x', nutzung: Wohnform.miete, selbstBewohnt: false));
      final beendet =
          await repo.anlegen(const Wohnungseingabe(name: 'y', nutzung: Wohnform.miete));
      await repo.beenden(beendet, am: tag(2026, 12, 1));
      final vorher = await zeilen();
      for (final id in [vermietet, beendet, 99, erste]) {
        await expectLater(
          repo.beenden(erste, am: tag(2026, 12, 1), hauptsaechlichDanach: id),
          ungueltig('Dort könnt ihr nicht hauptsächlich wohnen: Die Wohnung ist beendet, '
              'gelöscht oder nicht selbst bewohnt.'),
        );
      }
      expect(await zeilen(), vorher);
      // War es nicht die hauptsächlich bewohnte, zählt die Angabe nicht.
      await repo.beenden(zweite, am: tag(2026, 12, 1), hauptsaechlichDanach: vermietet);
      expect((await zeile(erste)).hauptwohnung, true);
      expect((await zeile(vermietet)).hauptwohnung, false);
    });

    test('wieder öffnen leert nur den letzten Tag', () async {
      final z = await zaehler('Strom');
      await repo.beenden(erste, am: tag(2026, 12, 1), zaehlerAbschliessen: [z]);
      final vorher = await zeile(erste);
      await repo.wiederOeffnen(erste);
      expect(await zeile(erste), vorher.copyWith(beendetAm: const Value(null)));
      expect((await db.select(db.zaehler).getSingle()).abgeschlossenAm, tag(2026, 12, 1));
      await repo.wiederOeffnen(erste);
      await expectLater(repo.wiederOeffnen(99), throwsA(isA<WohnungFehlt>()));
    });
  });

  group('löschen', () {
    test('die einzige nie', () async {
      await expectLater(
        repo.loeschen(erste),
        throwsA(isA<WohnungGesperrt>()
            .having((f) => f.einzige, 'einzige', true)
            .having((f) => '$f', 'Text', 'Die einzige Wohnung lässt sich nicht löschen.')),
      );
      await expectLater(repo.loeschen(99), throwsA(isA<WohnungFehlt>()));
      expect(await zeilen(), hasLength(1));
    });

    test('alles, was an ihr hängt, sperrt', () async {
      final zweite = await repo.anlegen(ferienhaus);
      Future<void> gesperrt(int id, String text) async {
        final verweise = (await repo.beobachteVerweise().first)[id]!;
        expect((verweise.text, verweise.leer), (text, false));
        await expectLater(
          repo.loeschen(id),
          throwsA(isA<WohnungGesperrt>()
              .having((f) => f.einzige, 'einzige', false)
              .having((f) => f.verweise.text, 'Verweise', text)
              .having((f) => '$f', 'Text', 'An der Wohnung hängen noch Einträge.')),
        );
      }

      final strom = await zaehler('Strom', wohnung: zweite);
      await gesperrt(zweite, '1 Zähler');
      await ZaehlerRepository(db).schliesseZaehlerMitWohnung([strom], tag(2026, 12, 1));
      await zaehler('Heizöl', wohnung: zweite, vorrat: true);
      await db.into(db.nebenkosteneckdaten).insert(
          NebenkosteneckdatenCompanion(id: const Value(5), objektId: Value(zweite)));
      await gesperrt(zweite, '1 Zähler · 1 Vorrat · 1 Abrechnung');

      await position('Personen', 1);
      await position('Personen', 1, eckdaten: 5);
      await gesperrt(erste, '1 Kostenart ohne Abrechnung');
    });

    test('Verträge und Ausgaben verlieren den Verweis, die anderer Wohnungen nicht', () async {
      final zweite = await repo.anlegen(ferienhaus);
      for (final (i, id) in [erste, zweite].indexed) {
        await db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Vertrag $i',
              kategorie: 'Wohnen',
              betrag: 1,
              intervall: 'monatlich',
              objektId: Value(id),
            ));
        await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
              bezeichnung: 'Ausgabe $i',
              kategorie: 'Wohnen',
              art: 'Fix',
              betrag: 1,
              intervall: 'monatlich',
              objektId: Value(id),
            ));
      }
      await repo.loeschen(erste, hauptsaechlichDanach: zweite);
      expect([for (final z in await zeilen()) (z.id, z.hauptwohnung)], [(zweite, true)]);
      expect([for (final v in await db.select(db.vertraege).get()) v.objektId], [null, zweite]);
      expect([for (final a in await db.select(db.ausgaben).get()) a.objektId], [null, zweite]);
      // Eine Nummer kommt nie wieder.
      await repo.loeschen(await repo.anlegen(
          const Wohnungseingabe(name: 'x', nutzung: Wohnform.miete)));
      expect(await repo.anlegen(const Wohnungseingabe(name: 'x', nutzung: Wohnform.miete)),
          greaterThan(zweite + 1));
    });

    test('eine unpassende Nachfolgerin hält das Löschen auf', () async {
      await repo.anlegen(ferienhaus);
      await expectLater(
          repo.loeschen(erste, hauptsaechlichDanach: 99), throwsA(isA<WohnungUngueltig>()));
      expect(await zeilen(), hasLength(2));
    });
  });

  test('Verweise in Worten', () {
    expect(const Wohnungsverweise().text, 'nichts eingetragen');
    expect(
      const Wohnungsverweise(zaehler: 2, vorraete: 1, abrechnungen: 3).text,
      '2 Zähler · 1 Vorrat · 3 Abrechnungen',
    );
    expect(const Wohnungsverweise(vorraete: 2, positionenOhneAbrechnung: 5).text,
        '2 Vorräte · 5 Kostenarten ohne Abrechnung');
  });

  test('die erste Wohnung sichern: die kleinste id, ohne Zeile eine neue', () async {
    await repo.anlegen(ferienhaus);
    await db.customStatement('UPDATE objekte SET position = 9 WHERE id = $erste');
    expect(await ersteWohnungSichernIn(db), erste);
    expect(await zeilen(), hasLength(2));

    await db.delete(db.objekte).go();
    final gesehen = <int>[];
    final abo = repo.beobachte().listen((w) => gesehen.add(w.length));
    await pumpEventQueue();
    final id = await db.transaction(() => ersteWohnungSichernIn(db));
    await pumpEventQueue();
    await abo.cancel();
    final z = (await zeilen()).single;
    expect((z.id, z.name, z.hauptwohnung), (id, 'Wohnung', true));
    expect(gesehen, [0, 1], reason: 'die Oberfläche erfährt davon');
  });
}
