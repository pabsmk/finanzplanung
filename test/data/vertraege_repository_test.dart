import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  late AppDatenbank db;
  late VertraegeRepository repo;

  VertraegeCompanion vertrag(String name, {double betrag = 95}) => VertraegeCompanion(
        name: Value(name),
        kategorie: const Value('Energie'),
        betrag: Value(betrag),
        intervall: const Value('monatlich'),
      );

  /// Eine offene Importzeile, die von Hand auf [zuordnung] gebucht werden soll.
  Future<void> handwahl(String text, String zahlungsart, String zuordnung) =>
      db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 12, 1),
            verwendungszweck: text,
            betrag: -95,
            kategorieManuell: const Value('Energie'),
            zielManuell: const Value('Zahlungen'),
            zahlungsart: Value(zahlungsart),
            zuordnung: Value(zuordnung),
          ));

  /// Je Importzeile, was von Hand gewählt ist: Kategorie, Ziel, Zahlungsart, Zuordnung.
  Future<Map<String, (String, String, String, String)>> handwahlen() async => {
        for (final z in await db.select(db.importzeilen).get())
          z.verwendungszweck: (z.kategorieManuell, z.zielManuell, z.zahlungsart, z.zuordnung),
      };

  /// Legt das Stichwort [text] an, das sich [zuordnung] mit der Art
  /// [zahlungsart] gemerkt hat.
  Future<void> stichwort(String text, String? zahlungsart, String? zuordnung) async {
    final position = (await db.select(db.stichworte).get()).length + 1;
    await db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: position,
          stichwort: text,
          kategorie: 'Energie',
          ziel: const Value('Zahlungen'),
          zahlungsart: Value(zahlungsart),
          zuordnung: Value(zuordnung),
        ));
  }

  /// Je Stichwort die gemerkte Zahlungsart und Zuordnung.
  Future<Map<String, (String?, String?)>> gemerkt() async => {
        for (final s in await db.select(db.stichworte).get())
          s.stichwort: (s.zahlungsart, s.zuordnung),
      };

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = VertraegeRepository(db);
  });
  tearDown(() => db.close());

  test('Verträge kommen nach Namen sortiert, ohne Rücksicht auf Großschreibung', () async {
    for (final name in ['strom', 'Internet', 'Zeitung', 'Auto']) {
      await repo.speichern(vertrag(name));
    }
    final namen = (await repo.beobachteVertraege().first).map((v) => v.name);
    expect(namen, ['Auto', 'Internet', 'strom', 'Zeitung']);
  });

  test('ein vergebener Name wird beim Anlegen und beim Umbenennen abgelehnt', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    final gas = (await repo.beobachteVertraege().first).first;

    expect(() => repo.speichern(vertrag('Strom')), throwsA(isA<VertragsnameVergeben>()));
    expect(
      () => repo.speichern(vertrag('Strom'), bisher: gas),
      throwsA(isA<VertragsnameVergeben>()),
    );
    // Den eigenen Namen darf ein Vertrag beim Ändern behalten.
    await repo.speichern(vertrag('Gas', betrag: 70), bisher: gas);
    expect((await repo.beobachteVertraege().first).first.betrag, 70);
  });

  test('beim Umbenennen ziehen nur die Zahlungen dieses Vertrags mit um', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
    // Ein Kredit darf denselben Namen tragen; seine Zahlungen bleiben unberührt.
    await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 15),
          zahlungsart: 'Kreditrate',
          zuordnung: 'Strom',
          betrag: 200,
        ));
    final strom = (await repo.beobachteVertraege().first).single;

    await repo.speichern(vertrag('Ökostrom'), bisher: strom);

    final zahlungen = await db.select(db.zahlungen).get();
    expect({for (final z in zahlungen) z.zahlungsart: z.zuordnung},
        {'Vertragszahlung': 'Ökostrom', 'Kreditrate': 'Strom'});
    expect((await repo.beobachteZahlungen().first).single.zuordnung, 'Ökostrom');
  });

  test('Löschen entfernt den Vertrag und seine Zahlungen, sonst nichts', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
    await repo.zahlungErfassen(vertrag: 'Gas', datum: DateTime.utc(2026, 11, 3), betrag: 60);
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.loeschen(strom);

    expect((await repo.beobachteVertraege().first).map((v) => v.name), ['Gas']);
    expect((await repo.beobachteZahlungen().first).map((z) => z.zuordnung), ['Gas']);
  });

  group('Löschen samt Beitragsänderungen', () {
    Future<void> beitragsaenderungen(VertragZeile v, double betrag) async {
      for (final (monat, plus) in [(1, 0.0), (7, 5.0)]) {
        await db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
              vertragId: v.id,
              gueltigAb: DateTime.utc(2027, monat, 1),
              betrag: betrag + plus,
              erhoehungDurchAnbieter: Value(monat == 7),
            ));
      }
    }

    Future<List<(int, double, bool)>> aenderungen() async => [
          for (final b in await db.select(db.beitragsaenderungen).get())
            (b.vertragId, b.betrag, b.erhoehungDurchAnbieter),
        ];

    Future<Map<String, VertragZeile>> vertraege() async => {
          for (final v in await repo.beobachteVertraege().first) v.name: v,
        };

    test('Löschen nimmt Zahlungen und Beitragsänderungen des Vertrags mit, sonst nichts',
        () async {
      await repo.speichern(vertrag('Strom'));
      await repo.speichern(vertrag('Gas'));
      final bisher = await vertraege();
      expect((bisher['Strom']!.id, bisher['Gas']!.id), (1, 2));
      await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      await repo.zahlungErfassen(vertrag: 'Gas', datum: DateTime.utc(2026, 11, 3), betrag: 60);
      await beitragsaenderungen(bisher['Strom']!, 100);
      await beitragsaenderungen(bisher['Gas']!, 65);
      await handwahl('Abschlag Strom', zahlungsartVertrag, 'Strom');
      await handwahl('Abschlag Gas', zahlungsartVertrag, 'Gas');

      await repo.loeschen(bisher['Gas']!);

      expect((await vertraege()).keys, ['Strom']);
      expect((await repo.beobachteZahlungen().first).map((z) => z.zuordnung), ['Strom']);
      expect(await handwahlen(), {
        'Abschlag Strom': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Strom'),
        'Abschlag Gas': ('Energie', 'Zahlungen', '', ''),
      });
      expect(await aenderungen(), [(1, 100.0, false), (1, 105.0, true)]);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);

      // Die id des gelöschten Vertrags kommt nicht wieder.
      await repo.speichern(vertrag('Wasser'));
      expect((await vertraege())['Wasser']!.id, 3);
      expect((await aenderungen()).where((a) => a.$1 == 3), isEmpty);
      // Auch die ids der gelöschten Beitragsänderungen (3 und 4) kommen nicht wieder.
      final neu = await db.into(db.beitragsaenderungen).insert(
            BeitragsaenderungenCompanion.insert(
              vertragId: 3,
              gueltigAb: DateTime.utc(2027, 1, 1),
              betrag: 30,
            ),
          );
      expect(neu, 5);
    });

    test('scheitert das Löschen, bleibt alles stehen', () async {
      await repo.speichern(vertrag('Strom'));
      final strom = (await vertraege())['Strom']!;
      await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      await beitragsaenderungen(strom, 100);
      await handwahl('Abschlag Strom', zahlungsartVertrag, 'Strom');
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON vertraege '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.loeschen(strom),
        throwsA(predicate((e) => '$e'.contains('gestört'))),
      );

      expect((await vertraege()).keys, ['Strom']);
      expect((await repo.beobachteZahlungen().first).map((z) => z.zuordnung), ['Strom']);
      expect(await handwahlen(), {
        'Abschlag Strom': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Strom'),
      });
      expect(await aenderungen(), [(1, 100.0, false), (1, 105.0, true)]);
    });
  });

  group('Löschen und Verweise von Zählern und Wohnungen', () {
    late VertragZeile strom;

    // Eine Eingabe gibt es für diese Spalten nicht; sie sind direkt gefüllt.
    setUp(() async {
      await repo.speichern(vertrag('Strom'));
      await repo.speichern(vertrag('Gas'));
      final vertraege = {for (final v in await repo.beobachteVertraege().first) v.name: v};
      strom = vertraege['Strom']!;
      expect((strom.id, vertraege['Gas']!.id), (1, 2));

      final wohnung = await ersteWohnung(db);
      Future<void> zaehler(String name, {int? vertrag, int? ausgabe, int? einnahme}) =>
          db.into(db.zaehler).insert(ZaehlerCompanion.insert(
                name: name,
                medium: 'Strom',
                objektId: Value(wohnung),
                vertragId: Value(vertrag),
                ausgabeId: Value(ausgabe),
                einnahmeId: Value(einnahme),
              ));
      await zaehler('Haushalt', vertrag: 1);
      await zaehler('Therme', vertrag: 2);
      // Dieselbe Nummer, aber eine Ausgabe und eine Einnahme.
      await zaehler('Garage', ausgabe: 1);
      await zaehler('Solar', einnahme: 1);
      await db.update(db.objekte).write(const ObjekteCompanion(zahlungVertragId: Value(1)));
      await db.into(db.objekte).insert(
          ObjekteCompanion.insert(name: 'Ferienhaus', zahlungVertragId: const Value(2)));
      await db.into(db.objekte).insert(ObjekteCompanion.insert(
          name: 'Wohnung Lindenstraße', zahlungAusgabeId: const Value(1)));
    });

    Future<List<ZaehlerZeile>> zaehlerzeilen() => (db.select(db.zaehler)
          ..orderBy([(z) => OrderingTerm(expression: z.id)]))
        .get();
    Future<List<ObjektZeile>> wohnungen() => (db.select(db.objekte)
          ..orderBy([(o) => OrderingTerm(expression: o.id)]))
        .get();

    test('beide verlieren nur den Verweis auf diesen Vertrag', () async {
      final zaehlerVorher = await zaehlerzeilen();
      final wohnungenVorher = await wohnungen();

      await repo.loeschen(strom);

      expect((await repo.beobachteVertraege().first).map((v) => v.name), ['Gas']);
      expect([for (final z in await zaehlerzeilen()) z.vertragId], [null, 2, null, null]);
      expect(await zaehlerzeilen(), [
        zaehlerVorher.first.copyWith(vertragId: const Value(null)),
        ...zaehlerVorher.skip(1),
      ]);
      expect([for (final o in await wohnungen()) o.zahlungVertragId], [null, 2, null]);
      expect(await wohnungen(), [
        wohnungenVorher.first.copyWith(zahlungVertragId: const Value(null)),
        ...wohnungenVorher.skip(1),
      ]);
    });

    test('scheitert das Löschen, bleiben die Verweise', () async {
      final zaehlerVorher = await zaehlerzeilen();
      final wohnungenVorher = await wohnungen();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON vertraege '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.loeschen(strom),
        throwsA(predicate((e) => '$e'.contains('gestört'))),
      );

      expect(await zaehlerzeilen(), zaehlerVorher);
      expect(await wohnungen(), wohnungenVorher);
    });
  });

  test('beim Umbenennen zieht die Handwahl offener Importzeilen mit um', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await handwahl('Abschlag Strom', zahlungsartVertrag, 'Strom');
    await handwahl('Abschlag Gas', zahlungsartVertrag, 'Gas');
    // Ein Kredit darf denselben Namen tragen; seine Zuordnung bleibt unberührt.
    await handwahl('Rate', 'Kreditrate', 'Strom');
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.speichern(vertrag('Ökostrom'), bisher: strom);

    expect(await handwahlen(), {
      'Abschlag Strom': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Ökostrom'),
      'Abschlag Gas': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Gas'),
      'Rate': ('Energie', 'Zahlungen', 'Kreditrate', 'Strom'),
    });
  });

  test('Löschen leert die Handwahl offener Importzeilen', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await handwahl('Abschlag Strom', zahlungsartVertrag, 'Strom');
    await handwahl('Abschlag Gas', zahlungsartVertrag, 'Gas');
    await handwahl('Rate', 'Kreditrate', 'Strom');
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.loeschen(strom);

    expect(await handwahlen(), {
      // Kategorie und Ziel bleiben gewählt; nur der Vertrag steht wieder auf „nach Vorschlag“.
      'Abschlag Strom': ('Energie', 'Zahlungen', '', ''),
      'Abschlag Gas': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Gas'),
      'Rate': ('Energie', 'Zahlungen', 'Kreditrate', 'Strom'),
    });
  });

  test('beim Umbenennen ziehen die Stichwörter mit, die sich den Vertrag gemerkt haben',
      () async {
    await db.delete(db.stichworte).go();
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await stichwort('Stadtwerke', zahlungsartVertrag, 'Strom');
    await stichwort('Gaswerk', zahlungsartVertrag, 'Gas');
    // Ein gleichnamiger Kredit, ein Wert ohne Art und ein automatisches Stichwort bleiben.
    await stichwort('Darlehen', 'Kreditrate', 'Strom');
    await stichwort('Ohne Art', null, 'Strom');
    await stichwort('Automatisch', null, null);
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.speichern(vertrag('Ökostrom'), bisher: strom);

    expect(await gemerkt(), {
      'Stadtwerke': (zahlungsartVertrag, 'Ökostrom'),
      'Gaswerk': (zahlungsartVertrag, 'Gas'),
      'Darlehen': ('Kreditrate', 'Strom'),
      'Ohne Art': (null, 'Strom'),
      'Automatisch': (null, null),
    });
  });

  test('Löschen nimmt den Stichwörtern den Vertrag, sonst nichts', () async {
    await db.delete(db.stichworte).go();
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await stichwort('Stadtwerke', zahlungsartVertrag, 'Strom');
    await stichwort('Gaswerk', zahlungsartVertrag, 'Gas');
    await stichwort('Darlehen', 'Kreditrate', 'Strom');
    await stichwort('Ohne Art', null, 'Strom');
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.loeschen(strom);

    expect(await gemerkt(), {
      'Stadtwerke': (null, null),
      'Gaswerk': (zahlungsartVertrag, 'Gas'),
      'Darlehen': ('Kreditrate', 'Strom'),
      'Ohne Art': (null, 'Strom'),
    });
  });

  test('eine Zahlung auf einen unbekannten Vertrag wird abgelehnt', () async {
    await repo.speichern(vertrag('Strom'));
    // Ein gleichnamiger Kredit ist kein Vertrag.
    await db.into(db.kredite).insert(KrediteCompanion.insert(
          name: 'Auto',
          kreditsumme: 18000,
          zinssatz: 0.049,
          laufzeitMonate: 60,
          ersteRate: DateTime.utc(2024, 4, 15),
        ));

    for (final name in ['Gas', 'Auto', 'strom', '']) {
      await expectLater(
        repo.zahlungErfassen(vertrag: name, datum: DateTime.utc(2026, 11, 2), betrag: 95),
        throwsA(isA<ZahlungszielFehlt>()
            .having((f) => f.kredit, 'kredit', isFalse)
            .having((f) => f.name, 'name', name)
            .having((f) => '$f', 'Text', 'Den Vertrag „$name“ gibt es nicht mehr.')),
      );
    }
    expect(await db.select(db.zahlungen).get(), isEmpty);
  });

  group('Beitragsänderungen und geprüfte Frist schreiben', () {
    DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

    late int strom;
    late int gas;

    setUp(() async {
      await repo.speichern(vertrag('Strom'));
      await repo.speichern(vertrag('Gas', betrag: 60));
      final ids = {for (final v in await repo.beobachteVertraege().first) v.name: v.id};
      strom = ids['Strom']!;
      gas = ids['Gas']!;
    });

    /// Je Beitragsänderung: Vertrag, Tag, Betrag, Kennzeichen – nach Vertrag und Tag.
    Future<List<(int, DateTime, double, bool)>> staende() async => [
          for (final b in await repo.beobachteBeitragsaenderungen().first)
            (b.vertragId, b.gueltigAb, b.betrag, b.erhoehungDurchAnbieter),
        ];

    /// Legt eine Beitragsänderung an der App vorbei an, auch an einem Tag, der
    /// kein Monatserster ist.
    Future<void> direkt(int vertragId, DateTime ab, double betrag) =>
        db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
              vertragId: vertragId,
              gueltigAb: ab,
              betrag: betrag,
            ));

    test('eine neue Beitragsänderung gilt ab dem Monatsersten und trägt ihr Kennzeichen', () async {
      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 7, 15), betrag: 105, erhoehungDurchAnbieter: true);
      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 1, 1), betrag: 100, erhoehungDurchAnbieter: false);

      expect(await staende(), [
        (strom, tag(2027, 1, 1), 100.0, false),
        (strom, tag(2027, 7, 1), 105.0, true),
      ]);
      // Die Zeile des Vertrags bleibt, wie sie war.
      final zeile = (await repo.beobachteVertraege().first).firstWhere((v) => v.id == strom);
      expect(zeile.betrag, 95);
    });

    test('mit dem bisherigen Tag wird die Beitragsänderung verschoben', () async {
      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 1, 1), betrag: 100, erhoehungDurchAnbieter: true);
      await repo.beitragSpeichern(gas,
          gueltigAb: tag(2027, 1, 1), betrag: 65, erhoehungDurchAnbieter: false);

      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 3, 1),
          betrag: 102,
          erhoehungDurchAnbieter: false,
          bisherAb: tag(2027, 1, 1));

      expect(await staende(), [
        (strom, tag(2027, 3, 1), 102.0, false),
        (gas, tag(2027, 1, 1), 65.0, false),
      ]);
    });

    test('eine Beitragsänderung im selben Monat wird ersetzt, auch eine vom 15.', () async {
      await direkt(strom, tag(2027, 7, 15), 104);
      await direkt(strom, tag(2027, 8, 1), 110);
      await direkt(gas, tag(2027, 7, 1), 65);

      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 7, 20), betrag: 105, erhoehungDurchAnbieter: true);
      expect(await staende(), [
        (strom, tag(2027, 7, 1), 105.0, true),
        (strom, tag(2027, 8, 1), 110.0, false),
        (gas, tag(2027, 7, 1), 65.0, false),
      ]);

      // Derselbe Monatserste wird ebenfalls ersetzt, nicht doppelt angelegt.
      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 7, 1), betrag: 106, erhoehungDurchAnbieter: false);
      expect((await staende()).where((s) => s.$1 == strom), [
        (strom, tag(2027, 7, 1), 106.0, false),
        (strom, tag(2027, 8, 1), 110.0, false),
      ]);
    });

    test('eine Beitragsänderung außerhalb der Laufzeit wird trotzdem gespeichert', () async {
      final zeile = (await repo.beobachteVertraege().first).firstWhere((v) => v.id == strom);
      await repo.speichern(
        VertraegeCompanion(
          name: const Value('Strom'),
          beginn: Value(tag(2025, 6, 1)),
          endetAm: Value(tag(2026, 12, 31)),
        ),
        bisher: zeile,
      );

      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2025, 1, 1), betrag: 90, erhoehungDurchAnbieter: false);
      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 6, 1), betrag: 110, erhoehungDurchAnbieter: false);

      expect((await staende()).map((s) => s.$2), [tag(2025, 1, 1), tag(2027, 6, 1)]);
    });

    test('für einen unbekannten Vertrag wird nichts geschrieben', () async {
      await repo.beitragSpeichern(strom,
          gueltigAb: tag(2027, 1, 1), betrag: 100, erhoehungDurchAnbieter: false);

      await expectLater(
        repo.beitragSpeichern(99,
            gueltigAb: tag(2027, 1, 1), betrag: 120, erhoehungDurchAnbieter: false),
        throwsStateError,
      );
      // Auch mit dem bisherigen Tag einer vorhandenen Beitragsänderung.
      await expectLater(
        repo.beitragSpeichern(99,
            gueltigAb: tag(2027, 2, 1),
            betrag: 120,
            erhoehungDurchAnbieter: false,
            bisherAb: tag(2027, 1, 1)),
        throwsStateError,
      );
      expect(await staende(), [(strom, tag(2027, 1, 1), 100.0, false)]);
    });

    test('Löschen trifft genau den Tag dieses Vertrags', () async {
      await direkt(strom, tag(2027, 7, 15), 104);
      await direkt(strom, tag(2027, 1, 1), 100);
      await direkt(gas, tag(2027, 1, 1), 65);

      // Ohne Treffer geschieht nichts – auch nicht über den Monatsersten.
      await repo.beitragLoeschen(strom, tag(2027, 7, 1));
      await repo.beitragLoeschen(strom, tag(2027, 3, 1));
      expect(await staende(), hasLength(3));

      await repo.beitragLoeschen(strom, tag(2027, 7, 15));
      await repo.beitragLoeschen(strom, tag(2027, 1, 1));
      expect(await staende(), [(gas, tag(2027, 1, 1), 65.0, false)]);
    });

    test('die geprüfte Frist lässt sich setzen und zurücknehmen; Speichern lässt sie stehen',
        () async {
      Future<VertragZeile> zeile() async =>
          (await repo.beobachteVertraege().first).firstWhere((v) => v.id == strom);

      await repo.fristGeprueftSetzen(strom, tag(2027, 5, 31));
      expect((await zeile()).fristGeprueftBis, tag(2027, 5, 31));
      expect(
        (await repo.beobachteVertraege().first).firstWhere((v) => v.id == gas).fristGeprueftBis,
        isNull,
      );

      // Speichern mit den Feldern des Vertragsdialogs ändert die Prüfung nicht,
      // auch nicht mit Enddatum und ohne Verlängerung.
      await repo.speichern(
        VertraegeCompanion(
          name: const Value('Strom'),
          anbieter: const Value('Stadtwerke'),
          kategorie: const Value('Energie'),
          vertragsnummer: const Value(''),
          betrag: const Value(98),
          intervall: const Value('monatlich'),
          status: const Value(statusAktiv),
          beginn: Value(tag(2025, 6, 1)),
          mindestlaufzeitMonate: const Value(12),
          verlaengerungMonate: const Value(0),
          kuendigungsfristMonate: const Value(1),
          endetAm: Value(tag(2027, 5, 31)),
          jederzeitKuendbar: const Value(null),
          kuendigungsfristTage: const Value(null),
          laufzeitAb: const Value(null),
        ),
        bisher: await zeile(),
      );
      expect((await zeile()).betrag, 98);
      expect((await zeile()).fristGeprueftBis, tag(2027, 5, 31));

      await repo.fristGeprueftSetzen(strom, null);
      final zurueck = await zeile();
      expect(zurueck.fristGeprueftBis, isNull);
      expect(zurueck.betrag, 98);
      expect(zurueck.endetAm, tag(2027, 5, 31));
      // Nur das Feld am Vertrag: In den Verlauf der erledigten Termine
      // schreibt erst ErledigteTermineRepository.
      expect(await db.select(db.erledigteTermine).get(), isEmpty);
    });
  });

  group('Zahlung erfassen mit Konto', () {
    Future<ZahlungZeile> einzige() async => (await db.select(db.zahlungen).get()).single;

    setUp(() => repo.speichern(vertrag('Strom')));

    test('mit eingang steht zufluss true, ohne bleibt die Spalte leer', () async {
      await repo.zahlungErfassen(
          vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 12.49, eingang: true);
      expect((await einzige()).zufluss, isTrue);
      await db.delete(db.zahlungen).go();

      await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      expect((await einzige()).zufluss, isNull);
    });

    test('gezahlt hat der Inhaber des geschriebenen Kontos', () async {
      final karte = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Kreditkarte Muster',
            art: 'Kreditkarte',
            inhaber: const Value('Person 1'),
            position: const Value(2),
          ));
      await repo.zahlungErfassen(
          vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95, kontoId: karte);
      expect(((await einzige()).kontoId, (await einzige()).gezahltVon), (karte, 'Person 1'));
      await db.delete(db.zahlungen).go();

      // Ohne kontoId das Konto aus der Umstellung mit seinem Inhaber.
      await (db.update(db.konten)..where((k) => k.id.equals(1)))
          .write(const KontenCompanion(inhaber: Value('Person 2')));
      await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      expect(((await einzige()).kontoId, (await einzige()).gezahltVon), (1, 'Person 2'));
    });

    test('ohne Konto und ohne Konto aus der Umstellung zahlt „Gemeinsam“', () async {
      await (db.update(db.konten)..where((k) => k.id.equals(1)))
          .write(const KontenCompanion(bestand: Value(false), inhaber: Value('Person 1')));
      await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      expect(((await einzige()).kontoId, (await einzige()).gezahltVon), (null, 'Gemeinsam'));
    });
  });

  group('Löschen und Steuerbelege', () {
    /// Legt einen Beleg mit diesem Verweis an und liefert seine Nummer.
    Future<int> beleg({String? herkunft, int? buchung, int? zahlung}) =>
        db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(2027, 3, 12),
              beschreibung: 'Malerarbeiten',
              steuerkategorie: 'Handwerkerleistungen',
              betrag: 480,
              herkunft: Value(herkunft),
              buchungId: Value(buchung),
              zahlungId: Value(zahlung),
            ));

    /// Alle Belege nach Nummer.
    Future<Map<int, SteuerbelegZeile>> belege() async =>
        {for (final b in await db.select(db.steuerbelege).get()) b.id: b};

    /// Der Beleg [b], wie er ohne Verbindung aussieht: sonst Feld für Feld gleich.
    SteuerbelegZeile geloest(SteuerbelegZeile b) => b.copyWith(
          herkunft: const Value(null),
          buchungId: const Value(null),
          zahlungId: const Value(null),
        );

    /// Zwei Zahlungen auf „Strom“ und eine auf „Gas“, jede mit einem Beleg.
    late List<int> eigene;
    late int fremder;

    setUp(() async {
      await repo.speichern(vertrag('Strom'));
      await repo.speichern(vertrag('Gas'));
      for (final (name, tag) in [('Strom', 1), ('Strom', 2), ('Gas', 3)]) {
        await repo.zahlungErfassen(vertrag: name, datum: DateTime.utc(2027, 3, tag), betrag: 95);
      }
      final zahlungen = await (db.select(db.zahlungen)
            ..orderBy([(z) => OrderingTerm(expression: z.id)]))
          .get();
      final alle = [
        for (final z in zahlungen) await beleg(herkunft: belegherkunftZahlung, zahlung: z.id),
      ];
      eigene = alle.sublist(0, 2);
      fremder = alle.last;
    });

    Future<void> loesche() async => repo.loeschen(
        (await repo.beobachteVertraege().first).firstWhere((x) => x.name == 'Strom'));

    test('die Belege seiner Zahlungen bleiben und sind gelöst, andere bleiben verbunden',
        () async {
      final vorher = await belege();

      await loesche();

      expect((await db.select(db.zahlungen).get()).map((z) => z.zuordnung), ['Gas']);
      expect(await belege(), {
        for (final id in eigene) id: geloest(vorher[id]!),
        fremder: vorher[fremder]!,
      });
    });

    test('auch mit einer Zahlung, deren Datum sich nicht lesen lässt', () async {
      final vorher = await belege();
      await db.customStatement("UPDATE zahlungen SET datum = '' WHERE zuordnung <> 'Gas'");

      await loesche();

      expect((await db.select(db.zahlungen).get()).map((z) => z.zuordnung), ['Gas']);
      expect(await belege(), {
        for (final id in eigene) id: geloest(vorher[id]!),
        fremder: vorher[fremder]!,
      });
    });

    test('scheitert das Löschen, bleiben Zahlungen und Belege, wie sie sind', () async {
      final vorher = await belege();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON vertraege '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(loesche(), throwsA(anything));

      expect(await db.select(db.zahlungen).get(), hasLength(3));
      expect(await belege(), vorher);
    });
  });
}
