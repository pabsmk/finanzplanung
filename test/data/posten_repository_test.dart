import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  late AppDatenbank db;
  late PostenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = PostenRepository(db);
  });
  tearDown(() => db.close());

  test('Einnahmen und Ausgaben liegen getrennt und kommen nach Bezeichnung sortiert', () async {
    for (final name in ['Zinsen', 'gehalt', 'Kindergeld']) {
      await repo.speichern(Posten(
        art: Postenart.einnahme,
        bezeichnung: name,
        kategorie: 'Gehalt',
        betrag: 100,
        intervall: 'monatlich',
      ));
    }
    await repo.speichern(const Posten(
      art: Postenart.ausgabe,
      bezeichnung: 'Miete',
      kategorie: 'Wohnen',
      kostenart: 'Fix',
      betrag: 1150,
      intervall: 'monatlich',
    ));

    final einnahmen = await repo.beobachte(Postenart.einnahme).first;
    expect(einnahmen.map((p) => p.bezeichnung), ['gehalt', 'Kindergeld', 'Zinsen']);
    expect(einnahmen.every((p) => p.kostenart == null), isTrue);

    final ausgaben = await repo.beobachte(Postenart.ausgabe).first;
    expect(ausgaben.single.bezeichnung, 'Miete');
    expect(ausgaben.single.kostenart, 'Fix');
  });

  test('Ändern überschreibt alle Felder – auch ein entferntes Enddatum', () async {
    await repo.speichern(Posten(
      art: Postenart.einnahme,
      bezeichnung: 'Nebenjob',
      kategorie: 'Nebeneinkommen',
      betrag: 450,
      intervall: 'monatlich',
      ende: DateTime.utc(2026, 6, 30),
      notiz: 'befristet',
    ));
    final alt = (await repo.beobachte(Postenart.einnahme).first).single;
    expect(alt.ende, DateTime.utc(2026, 6, 30));

    await repo.speichern(Posten(
      id: alt.id,
      art: Postenart.einnahme,
      bezeichnung: 'Nebenjob',
      kategorie: 'Nebeneinkommen',
      betrag: 520,
      intervall: 'monatlich',
      beginn: DateTime.utc(2026, 1, 1),
    ));

    final neu = (await repo.beobachte(Postenart.einnahme).first).single;
    expect(neu.id, alt.id);
    expect(neu.betrag, 520);
    expect(neu.beginn, DateTime.utc(2026, 1, 1));
    expect(neu.ende, isNull);
    expect(neu.notiz, '');
  });

  test('Löschen entfernt nur den einen Posten', () async {
    for (final name in ['Miete', 'Tanken']) {
      await repo.speichern(Posten(
        art: Postenart.ausgabe,
        bezeichnung: name,
        kategorie: 'Wohnen',
        kostenart: 'Variabel',
        betrag: 100,
        intervall: 'monatlich',
      ));
    }
    final miete = (await repo.beobachte(Postenart.ausgabe).first).first;

    await repo.loeschen(miete);

    expect((await repo.beobachte(Postenart.ausgabe).first).map((p) => p.bezeichnung), ['Tanken']);
  });

  group('Löschen samt Betragsänderungen', () {
    Future<int> einnahme() => db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
          bezeichnung: 'Gehalt',
          kategorie: 'Gehalt',
          betrag: 3000,
          intervall: 'monatlich',
        ));
    Future<int> ausgabe() => db.into(db.ausgaben).insert(AusgabenCompanion.insert(
          bezeichnung: 'Miete',
          kategorie: 'Wohnen',
          art: 'Fix',
          betrag: 1000,
          intervall: 'monatlich',
        ));
    Future<int> einnahmestand(int einnahme, int monat) => db.into(db.einnahmenstaende).insert(
          EinnahmenstaendeCompanion.insert(
            einnahmeId: einnahme,
            gueltigAb: DateTime.utc(2027, monat, 1),
            betrag: 3000.0 + monat,
          ),
        );
    Future<int> ausgabestand(int ausgabe, int monat) => db.into(db.ausgabenstaende).insert(
          AusgabenstaendeCompanion.insert(
            ausgabeId: ausgabe,
            gueltigAb: DateTime.utc(2027, monat, 1),
            betrag: 1000.0 + monat,
          ),
        );
    Future<List<(int, int)>> einnahmestaende() async => [
          for (final s in await db.select(db.einnahmenstaende).get()) (s.id, s.einnahmeId),
        ];
    Future<List<(int, int)>> ausgabestaende() async => [
          for (final s in await db.select(db.ausgabenstaende).get()) (s.id, s.ausgabeId),
        ];
    const zweiteEinnahme = Posten(
      id: 2,
      art: Postenart.einnahme,
      bezeichnung: 'Gehalt',
      kategorie: 'Gehalt',
      betrag: 3000,
      intervall: 'monatlich',
    );

    test('Löschen nimmt die Betragsänderungen des Postens mit, sonst keine', () async {
      // Gleiche Bezeichnung, und Einnahmen und Ausgaben zählen ihre ids getrennt:
      // Es gibt je eine Einnahme und eine Ausgabe mit den ids 1 und 2.
      expect([await einnahme(), await einnahme()], [1, 2]);
      expect([await ausgabe(), await ausgabe()], [1, 2]);
      for (final id in [1, 2]) {
        await einnahmestand(id, 1);
        await einnahmestand(id, 7);
        await ausgabestand(id, 1);
        await ausgabestand(id, 7);
      }
      expect(await einnahmestaende(), [(1, 1), (2, 1), (3, 2), (4, 2)]);

      await repo.loeschen(zweiteEinnahme);

      expect([for (final e in await db.select(db.einnahmen).get()) e.id], [1]);
      expect(await einnahmestaende(), [(1, 1), (2, 1)]);
      expect(await ausgabestaende(), [(1, 1), (2, 1), (3, 2), (4, 2)]);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);

      // Weder die id des Postens noch die seiner Betragsänderungen kommt wieder.
      await repo.speichern(const Posten(
        art: Postenart.einnahme,
        bezeichnung: 'Bonus',
        kategorie: 'Gehalt',
        betrag: 500,
        intervall: 'jährlich',
      ));
      final bonus = (await repo.beobachte(Postenart.einnahme).first)
          .singleWhere((p) => p.bezeichnung == 'Bonus');
      expect(bonus.id, 3);
      expect(await einnahmestaende(), [(1, 1), (2, 1)]);
      expect(await einnahmestand(3, 4), 5);

      // Bei einer Ausgabe ebenso: nur ihre Betragsänderungen gehen, keine id kommt wieder.
      await repo.loeschen(const Posten(
        id: 2,
        art: Postenart.ausgabe,
        bezeichnung: 'Miete',
        kategorie: 'Wohnen',
        betrag: 1000,
        intervall: 'monatlich',
      ));
      expect([for (final a in await db.select(db.ausgaben).get()) a.id], [1]);
      expect(await ausgabestaende(), [(1, 1), (2, 1)]);
      expect(await einnahmestaende(), [(1, 1), (2, 1), (5, 3)]);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
      expect(await ausgabe(), 3);
      expect(await ausgabestand(3, 4), 5);
    });

    test('ohne id löscht es nichts', () async {
      await einnahme();
      await einnahmestand(1, 1);

      await repo.loeschen(const Posten(
        art: Postenart.einnahme,
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 3000,
        intervall: 'monatlich',
      ));

      expect(await db.select(db.einnahmen).get(), hasLength(1));
      expect(await einnahmestaende(), [(1, 1)]);
    });

    test('scheitert das Löschen, bleiben Posten und Betragsänderungen', () async {
      await einnahme();
      await einnahme();
      await einnahmestand(2, 1);
      await einnahmestand(2, 7);
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON einnahmen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.loeschen(zweiteEinnahme),
        throwsA(predicate((e) => '$e'.contains('gestört'))),
      );

      expect([for (final e in await db.select(db.einnahmen).get()) e.id], [1, 2]);
      expect(await einnahmestaende(), [(1, 2), (2, 2)]);
    });
  });

  Future<List<(int, DateTime, double)>> einnahmestaende() async => [
        for (final s in await (db.select(db.einnahmenstaende)
              ..orderBy([(s) => OrderingTerm(expression: s.gueltigAb)]))
            .get())
          (s.einnahmeId, s.gueltigAb, s.betrag),
      ];
  Future<List<(int, DateTime, double)>> ausgabestaende() async => [
        for (final s in await (db.select(db.ausgabenstaende)
              ..orderBy([(s) => OrderingTerm(expression: s.gueltigAb)]))
            .get())
          (s.ausgabeId, s.gueltigAb, s.betrag),
      ];

  test('ein neuer Betrag ab einem Monat schreibt einen Stand', () async {
    await repo.speichern(Posten(
      art: Postenart.einnahme,
      bezeichnung: 'Altersrente',
      kategorie: 'Rente',
      betrag: 1086.86,
      intervall: 'monatlich',
      beginn: DateTime.utc(2025, 6, 1),
      notiz: 'netto',
    ));
    await repo.speichern(const Posten(
      art: Postenart.einnahme,
      bezeichnung: 'Gehalt',
      kategorie: 'Gehalt',
      betrag: 3250,
      intervall: 'monatlich',
    ));
    final rente = (await repo.beobachte(Postenart.einnahme).first).first;

    // Ein Tag mitten im Monat zählt wie der Monatserste.
    await repo.betragAendern(rente, betrag: 1127.51, ab: DateTime.utc(2026, 7, 15));

    final alle = await repo.beobachte(Postenart.einnahme).first;
    expect(alle.map((p) => p.bezeichnung), ['Altersrente', 'Gehalt']);
    final alt = alle.first;
    expect((alt.id, alt.betrag, alt.beginn, alt.ende, alt.notiz), (
      rente.id,
      1086.86,
      DateTime.utc(2025, 6, 1),
      null,
      'netto',
    ));
    expect(await einnahmestaende(), [(rente.id!, DateTime.utc(2026, 7, 1), 1127.51)]);
    // Der andere Posten bleibt unberührt.
    expect((alle.last.betrag, alle.last.ende), (3250, null));
  });

  test('der Stand einer Ausgabe lässt Kostenart und Ende des Postens stehen', () async {
    await repo.speichern(Posten(
      art: Postenart.ausgabe,
      bezeichnung: 'Kita-Beitrag',
      kategorie: 'Kinder',
      kostenart: 'Variabel',
      betrag: 220,
      intervall: 'monatlich',
      ende: DateTime.utc(2027, 7, 31),
    ));
    final kita = (await repo.beobachte(Postenart.ausgabe).first).single;

    await repo.betragAendern(kita, betrag: 240, ab: DateTime.utc(2027, 1, 1));

    final alle = await repo.beobachte(Postenart.ausgabe).first;
    expect((alle.single.id, alle.single.betrag, alle.single.kostenart, alle.single.ende), (
      kita.id,
      220,
      'Variabel',
      DateTime.utc(2027, 7, 31),
    ));
    expect(await ausgabestaende(), [(kita.id!, DateTime.utc(2027, 1, 1), 240.0)]);
    expect(await db.select(db.einnahmen).get(), isEmpty);
    expect(await einnahmestaende(), isEmpty);
  });

  group('Betragsänderungen schreiben', () {
    // Einnahme und Ausgabe tragen beide die id 1: Schreibt eine Methode in die
    // falsche Tabelle, fällt es auf.
    late Posten einnahme;
    late Posten ausgabe;

    setUp(() async {
      await repo.speichern(Posten(
        art: Postenart.einnahme,
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 3000,
        intervall: 'monatlich',
        beginn: DateTime.utc(2026, 1, 1),
        notiz: 'netto',
      ));
      await repo.speichern(const Posten(
        art: Postenart.einnahme,
        bezeichnung: 'Kindergeld',
        kategorie: 'Kindergeld',
        betrag: 255,
        intervall: 'monatlich',
      ));
      await repo.speichern(const Posten(
        art: Postenart.ausgabe,
        bezeichnung: 'Miete',
        kategorie: 'Wohnen',
        kostenart: 'Fix',
        betrag: 1000,
        intervall: 'monatlich',
      ));
      einnahme = (await repo.beobachte(Postenart.einnahme).first).first;
      ausgabe = (await repo.beobachte(Postenart.ausgabe).first).single;
      expect((einnahme.id, ausgabe.id), (1, 1));
    });

    Future<List<Object?>> einnahmezeile() async {
      final z = (await (db.select(db.einnahmen)..where((e) => e.id.equals(1))).getSingle());
      return [z.bezeichnung, z.kategorie, z.betrag, z.intervall, z.beginn, z.ende, z.notiz];
    }

    test('ein Tag mitten im Monat wird zum Monatsersten', () async {
      final vorher = await einnahmezeile();
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 7, 15), betrag: 3100);

      expect(await einnahmestaende(), [(1, DateTime.utc(2026, 7, 1), 3100.0)]);
      expect(await ausgabestaende(), isEmpty);
      expect(await einnahmezeile(), vorher);
    });

    test('ein zweiter Stand im selben Monat ersetzt den ersten', () async {
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 7, 1), betrag: 3100);
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2027, 1, 1), betrag: 3300);
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 7, 31), betrag: 3150);

      expect(await einnahmestaende(), [
        (1, DateTime.utc(2026, 7, 1), 3150.0),
        (1, DateTime.utc(2027, 1, 1), 3300.0),
      ]);
    });

    test('ein Stand, der nicht am Monatsersten steht, wird im selben Monat ersetzt und '
        'über seinen eigenen Tag verschoben und gelöscht', () async {
      // So stehen Stände nur in Daten, die nicht über die App geschrieben wurden.
      Future<void> stand(DateTime ab, double betrag) => db.into(db.einnahmenstaende).insert(
          EinnahmenstaendeCompanion.insert(einnahmeId: 1, gueltigAb: ab, betrag: betrag));
      await stand(DateTime.utc(2026, 7, 15), 3100);
      await stand(DateTime.utc(2026, 8, 15), 3200);
      await stand(DateTime.utc(2026, 10, 15), 3400);

      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 7, 20), betrag: 3150);
      expect(await einnahmestaende(), [
        (1, DateTime.utc(2026, 7, 1), 3150.0),
        (1, DateTime.utc(2026, 8, 15), 3200.0),
        (1, DateTime.utc(2026, 10, 15), 3400.0),
      ]);

      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 9, 1), betrag: 3250, bisherAb: DateTime.utc(2026, 8, 15));
      await repo.standLoeschen(Postenart.einnahme, 1, DateTime.utc(2026, 10, 15));
      expect(await einnahmestaende(), [
        (1, DateTime.utc(2026, 7, 1), 3150.0),
        (1, DateTime.utc(2026, 9, 1), 3250.0),
      ]);
    });

    test('mit dem bisherigen Tag wird der Stand verschoben', () async {
      final vorher = await einnahmezeile();
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 7, 1), betrag: 3100);
      await repo.standSpeichern(Postenart.einnahme, 2,
          gueltigAb: DateTime.utc(2026, 7, 1), betrag: 260);

      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 9, 20), betrag: 3120, bisherAb: DateTime.utc(2026, 7, 1));

      expect(await einnahmestaende(), [
        (2, DateTime.utc(2026, 7, 1), 260.0),
        (1, DateTime.utc(2026, 9, 1), 3120.0),
      ]);
      expect(await einnahmezeile(), vorher);
    });

    test('Löschen nimmt den Stand an diesem Tag; ohne Treffer geschieht nichts', () async {
      final vorher = await einnahmezeile();
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 7, 1), betrag: 3100);
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2027, 1, 1), betrag: 3300);
      await repo.standSpeichern(Postenart.ausgabe, 1,
          gueltigAb: DateTime.utc(2026, 7, 1), betrag: 1100);

      await repo.standLoeschen(Postenart.einnahme, 1, DateTime.utc(2026, 7, 1));
      expect(await einnahmestaende(), [(1, DateTime.utc(2027, 1, 1), 3300.0)]);
      expect(await ausgabestaende(), [(1, DateTime.utc(2026, 7, 1), 1100.0)]);

      // Kein Stand an diesem Tag, und keiner für die zweite Einnahme.
      await repo.standLoeschen(Postenart.einnahme, 1, DateTime.utc(2027, 2, 1));
      await repo.standLoeschen(Postenart.einnahme, 2, DateTime.utc(2027, 1, 1));
      expect(await einnahmestaende(), [(1, DateTime.utc(2027, 1, 1), 3300.0)]);
      expect(await einnahmezeile(), vorher);
    });

    test('Speichern des Postens lässt seine Stände unberührt', () async {
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2026, 7, 1), betrag: 3100);

      await repo.speichern(Posten(
        id: 1,
        art: Postenart.einnahme,
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 2900,
        intervall: 'monatlich',
        beginn: DateTime.utc(2026, 8, 1),
        ende: DateTime.utc(2026, 12, 31),
      ));

      expect(await einnahmestaende(), [(1, DateTime.utc(2026, 7, 1), 3100.0)]);
    });

    test('ohne id wirft „Betrag ändern“ einen ArgumentError', () async {
      await expectLater(
        repo.betragAendern(
          const Posten(
            art: Postenart.einnahme,
            bezeichnung: 'Bonus',
            kategorie: 'Gehalt',
            betrag: 500,
            intervall: 'jährlich',
          ),
          betrag: 600,
          ab: DateTime.utc(2027, 1, 1),
        ),
        throwsArgumentError,
      );
      expect(await einnahmestaende(), isEmpty);
    });

    test('ohne Posten in der Tabelle der Art wirft es und schreibt nichts', () async {
      // Die Einnahme 2 gibt es, die Ausgabe 2 nicht.
      await expectLater(
        repo.standSpeichern(Postenart.ausgabe, 2,
            gueltigAb: DateTime.utc(2027, 1, 1), betrag: 1100),
        throwsStateError,
      );
      await expectLater(
        repo.standSpeichern(Postenart.einnahme, 3,
            gueltigAb: DateTime.utc(2027, 1, 1), betrag: 100),
        throwsStateError,
      );
      expect(await ausgabestaende(), isEmpty);
      expect(await einnahmestaende(), isEmpty);

      await repo.standSpeichern(Postenart.einnahme, 2,
          gueltigAb: DateTime.utc(2027, 1, 1), betrag: 260);
      expect(await einnahmestaende(), [(2, DateTime.utc(2027, 1, 1), 260.0)]);
    });
  });

  test('die Betragsänderungen kommen je Posten, nach Tag sortiert und je Art getrennt', () async {
    for (final name in ['Gehalt', 'Kindergeld', 'Zinsen']) {
      await repo.speichern(Posten(
        art: Postenart.einnahme,
        bezeichnung: name,
        kategorie: 'Gehalt',
        betrag: 100,
        intervall: 'monatlich',
      ));
    }
    await repo.speichern(const Posten(
      art: Postenart.ausgabe,
      bezeichnung: 'Miete',
      kategorie: 'Wohnen',
      kostenart: 'Fix',
      betrag: 1150,
      intervall: 'monatlich',
    ));
    expect(await repo.beobachteStaende(Postenart.einnahme).first, isEmpty);
    expect(await repo.beobachteStaende(Postenart.ausgabe).first, isEmpty);

    Future<void> einnahme(int id, DateTime ab, double betrag) => db
        .into(db.einnahmenstaende)
        .insert(EinnahmenstaendeCompanion.insert(einnahmeId: id, gueltigAb: ab, betrag: betrag));
    // Absichtlich nicht in der Reihenfolge der Tage geschrieben.
    await einnahme(2, DateTime.utc(2026, 7, 1), 3400);
    await einnahme(2, DateTime.utc(2026, 1, 1), 3300);
    await einnahme(1, DateTime.utc(2027, 3, 1), 110);
    // Die Ausgabe hat dieselbe id 1 wie die erste Einnahme.
    await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
        ausgabeId: 1, gueltigAb: DateTime.utc(2027, 1, 1), betrag: 1190));

    final einnahmen = await repo.beobachteStaende(Postenart.einnahme).first;
    expect(einnahmen, {
      1: [Stand(gueltigAb: DateTime.utc(2027, 3, 1), wert: 110.0)],
      2: [
        Stand(gueltigAb: DateTime.utc(2026, 1, 1), wert: 3300.0),
        Stand(gueltigAb: DateTime.utc(2026, 7, 1), wert: 3400.0),
      ],
    });
    // Die dritte Einnahme hat keine Betragsänderung und fehlt.
    expect(einnahmen.containsKey(3), isFalse);
    expect(await repo.beobachteStaende(Postenart.ausgabe).first, {
      1: [Stand(gueltigAb: DateTime.utc(2027, 1, 1), wert: 1190.0)],
    });
  });

  group('Geteilte Einträge zusammenführen', () {
    /// Die Warmmiete, zweimal mit „Betrag ändern ab …“ geteilt (ids 1 bis 3),
    /// dazu eine Ausgabe und eine Einnahme, die nicht dazugehören.
    Future<void> warmmiete({
      double zweiterBetrag = 1086.86,
      String ersteNotiz = '',
      String zweiteNotiz = 'Staffel',
      String dritteNotiz = ' Staffel ',
    }) async {
      Future<void> glied(double betrag, DateTime? beginn, DateTime? ende, String notiz) =>
          repo.speichern(Posten(
            art: Postenart.ausgabe,
            bezeichnung: 'Warmmiete',
            kategorie: 'Wohnen',
            kostenart: 'Fix',
            betrag: betrag,
            intervall: 'monatlich',
            beginn: beginn,
            ende: ende,
            notiz: notiz,
          ));
      await glied(1050, DateTime.utc(2024), DateTime.utc(2025, 6, 30), ersteNotiz);
      await glied(
          zweiterBetrag, DateTime.utc(2025, 7), DateTime.utc(2026, 10, 31), zweiteNotiz);
      await glied(1127.51, DateTime.utc(2026, 11), null, dritteNotiz);
      await repo.speichern(const Posten(
        art: Postenart.ausgabe,
        bezeichnung: 'Strom',
        kategorie: 'Wohnen',
        kostenart: 'Variabel',
        betrag: 95,
        intervall: 'monatlich',
      ));
      // Die Einnahme trägt die id 1 wie das erste Glied.
      await repo.speichern(const Posten(
        art: Postenart.einnahme,
        bezeichnung: 'Gehalt',
        kategorie: 'Gehalt',
        betrag: 3000,
        intervall: 'monatlich',
      ));
      await repo.standSpeichern(Postenart.einnahme, 1,
          gueltigAb: DateTime.utc(2027), betrag: 3100);
    }

    Future<List<Object?>> ausgaben() async => [
          for (final a in await (db.select(db.ausgaben)
                ..orderBy([(a) => OrderingTerm(expression: a.id)]))
              .get())
            [
              a.id,
              a.bezeichnung,
              a.kategorie,
              a.art,
              a.intervall,
              a.betrag,
              a.beginn,
              a.ende,
              a.notiz,
            ],
        ];

    test('die Kette wird ein Eintrag mit Betragsänderungen ab dem Beginn jedes Glieds',
        () async {
      await warmmiete();

      expect(await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]), 2);

      expect(await ausgaben(), [
        [1, 'Warmmiete', 'Wohnen', 'Fix', 'monatlich', 1050.0, DateTime.utc(2024), null, 'Staffel'],
        [4, 'Strom', 'Wohnen', 'Variabel', 'monatlich', 95.0, null, null, ''],
      ]);
      expect(await ausgabestaende(), [
        (1, DateTime.utc(2025, 7, 1), 1086.86),
        (1, DateTime.utc(2026, 11, 1), 1127.51),
      ]);
      // Die Einnahme mit derselben id bleibt, wie sie war.
      expect((await db.select(db.einnahmen).get()).single.notiz, '');
      expect(await einnahmestaende(), [(1, DateTime.utc(2027, 1, 1), 3100.0)]);
    });

    test('eigene Betragsänderungen hängen am ersten Glied, gleiche Beträge zählen mit',
        () async {
      await warmmiete(zweiterBetrag: 1050, ersteNotiz: 'Staffel', zweiteNotiz: ' Index');
      await repo.standSpeichern(Postenart.ausgabe, 2,
          gueltigAb: DateTime.utc(2026), betrag: 1090);
      await repo.standSpeichern(Postenart.ausgabe, 3,
          gueltigAb: DateTime.utc(2027, 3), betrag: 1150);

      expect(await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]), 2);

      final [warm, strom] = await ausgaben();
      expect((warm as List)[0], 1);
      expect(warm[7], isNull);
      expect(warm[8], 'Staffel · Index');
      expect((strom as List)[0], 4);
      expect(await ausgabestaende(), [
        (1, DateTime.utc(2025, 7, 1), 1050.0),
        (1, DateTime.utc(2026, 1, 1), 1090.0),
        (1, DateTime.utc(2026, 11, 1), 1127.51),
        (1, DateTime.utc(2027, 3, 1), 1150.0),
      ]);
    });

    test('ist es keine Kette mehr, wirft es und ändert nichts', () async {
      await warmmiete();
      await repo.standSpeichern(Postenart.ausgabe, 3,
          gueltigAb: DateTime.utc(2027, 3), betrag: 1150);
      final zeilen = await ausgaben();
      final staende = await ausgabestaende();

      // Die Glieder in anderer Reihenfolge sind keine Kette.
      await expectLater(
        repo.zusammenfuehren(Postenart.ausgabe, [1, 3, 2]),
        throwsA(isA<PostenketteGeaendert>()),
      );
      // Ein Teil der Kette auch nicht.
      await expectLater(
        repo.zusammenfuehren(Postenart.ausgabe, [1, 2]),
        throwsA(isA<PostenketteGeaendert>()),
      );
      // Und auch die Ausgaben nicht, wenn die Kette bei den Einnahmen gesucht wird.
      await expectLater(
        repo.zusammenfuehren(Postenart.einnahme, [1, 2, 3]),
        throwsA(isA<PostenketteGeaendert>()),
      );
      expect(await ausgaben(), zeilen);
      expect(await ausgabestaende(), staende);

      // Ein Glied bekommt inzwischen eine andere Kategorie.
      await (db.update(db.ausgaben)..where((a) => a.id.equals(2)))
          .write(const AusgabenCompanion(kategorie: Value('Nebenkosten')));
      final geaendert = await ausgaben();
      Object? fehler;
      try {
        await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]);
      } catch (e) {
        fehler = e;
      }
      expect(fehler, isA<PostenketteGeaendert>());
      expect('$fehler', 'Die Einträge haben sich geändert – es wurde nichts zusammengeführt.');
      expect(await ausgaben(), geaendert);
      expect(await ausgabestaende(), staende);
    });

    Future<List<(int, String, int?)>> zielkonten() async => [
          for (final a in await (db.select(db.ausgaben)
                ..orderBy([(a) => OrderingTerm(expression: a.id)]))
              .get())
            (a.id, a.bezeichnung, a.zielkontoId),
        ];

    // Früher blieb das Zielkonto des ersten Glieds, auch wenn die übrigen
    // keines trugen. Jetzt bilden nur Glieder mit demselben Zielkonto eine
    // Kette; tragen es alle, bleibt es nach dem Zusammenführen.
    test('Zusammenführen behält das gemeinsame Zielkonto aller Glieder', () async {
      await warmmiete();
      await db.customStatement('UPDATE ausgaben SET zielkonto_id = 2 WHERE id IN (1, 2, 3)');

      expect(await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]), 2);

      expect(await zielkonten(), [(1, 'Warmmiete', 2), (4, 'Strom', null)]);
      expect(await ausgabestaende(), [
        (1, DateTime.utc(2025, 7, 1), 1086.86),
        (1, DateTime.utc(2026, 11, 1), 1127.51),
      ]);
    });

    test('ein Zielkonto nur am ersten Glied trennt es von den übrigen', () async {
      await warmmiete();
      await db.customStatement('UPDATE ausgaben SET zielkonto_id = 2 WHERE id = 1');
      final zeilen = await ausgaben();

      await expectLater(
        repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]),
        throwsA(isA<PostenketteGeaendert>()),
      );
      expect(await ausgaben(), zeilen);
      expect(await zielkonten(), [
        (1, 'Warmmiete', 2),
        (2, 'Warmmiete', null),
        (3, 'Warmmiete', null),
        (4, 'Strom', null),
      ]);
      expect(await ausgabestaende(), isEmpty);

      // Die beiden Glieder ohne Zielkonto bilden für sich eine Kette.
      expect(await repo.zusammenfuehren(Postenart.ausgabe, [2, 3]), 1);
      expect(await zielkonten(), [
        (1, 'Warmmiete', 2),
        (2, 'Warmmiete', null),
        (4, 'Strom', null),
      ]);
      expect(await ausgabestaende(), [(2, DateTime.utc(2026, 11, 1), 1127.51)]);
    });

    test('verschiedene Zielkonten bilden keine Kette, gleiche schon', () async {
      await warmmiete();
      await db.customStatement('UPDATE ausgaben SET zielkonto_id = 2 WHERE id = 1');
      await db.customStatement('UPDATE ausgaben SET zielkonto_id = 3 WHERE id IN (2, 3)');
      final zeilen = await ausgaben();

      await expectLater(
        repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]),
        throwsA(isA<PostenketteGeaendert>()),
      );
      await expectLater(
        repo.zusammenfuehren(Postenart.ausgabe, [1, 2]),
        throwsA(isA<PostenketteGeaendert>()),
      );
      expect(await ausgaben(), zeilen);
      expect(await ausgabestaende(), isEmpty);

      expect(await repo.zusammenfuehren(Postenart.ausgabe, [2, 3]), 1);
      expect(await ausgaben(), [
        [
          1,
          'Warmmiete',
          'Wohnen',
          'Fix',
          'monatlich',
          1050.0,
          DateTime.utc(2024),
          DateTime.utc(2025, 6, 30),
          '',
        ],
        [2, 'Warmmiete', 'Wohnen', 'Fix', 'monatlich', 1086.86, DateTime.utc(2025, 7), null,
          'Staffel'],
        [4, 'Strom', 'Wohnen', 'Variabel', 'monatlich', 95.0, null, null, ''],
      ]);
      expect(await zielkonten(), [
        (1, 'Warmmiete', 2),
        (2, 'Warmmiete', 3),
        (4, 'Strom', null),
      ]);
      expect(await ausgabestaende(), [(2, DateTime.utc(2026, 11, 1), 1127.51)]);
    });
  });

  group('Zielkonto am Posten', () {
    Future<int?> zielkontoInDerZeile(int id) async =>
        (await (db.select(db.ausgaben)..where((a) => a.id.equals(id))).getSingle()).zielkontoId;
    Posten sparrate({int? id, String bezeichnung = 'Sparrate', int? zielkontoId}) => Posten(
          id: id,
          art: Postenart.ausgabe,
          bezeichnung: bezeichnung,
          kategorie: 'Sparen',
          kostenart: 'Fix',
          betrag: 300,
          intervall: 'monatlich',
          zielkontoId: zielkontoId,
        );

    test('mit Wunsch wird es geschrieben und gelesen, auch entfernt', () async {
      await repo.speichern(sparrate(zielkontoId: 3), mitZielkonto: true);
      await repo.speichern(sparrate(bezeichnung: 'Urlaub'), mitZielkonto: true);
      expect(await zielkontoInDerZeile(1), 3);
      expect(await zielkontoInDerZeile(2), isNull);

      final gelesen = await repo.beobachte(Postenart.ausgabe).first;
      expect([for (final p in gelesen) (p.id, p.bezeichnung, p.zielkontoId)], [
        (1, 'Sparrate', 3),
        (2, 'Urlaub', null),
      ]);

      // Ein anderes Konto ersetzt es, null entfernt es.
      await repo.speichern(sparrate(id: 1, zielkontoId: 4), mitZielkonto: true);
      expect(await zielkontoInDerZeile(1), 4);
      await repo.speichern(sparrate(id: 1, bezeichnung: 'Sparrate neu'), mitZielkonto: true);
      expect(await zielkontoInDerZeile(1), isNull);
      expect((await repo.beobachte(Postenart.ausgabe).first).first.zielkontoId, isNull);
    });

    test('ohne Wunsch bleibt die Spalte, wie sie ist', () async {
      // Beim Anlegen bleibt sie leer, auch wenn der Posten eines nennt.
      await repo.speichern(sparrate(zielkontoId: 3));
      expect(await zielkontoInDerZeile(1), isNull);

      await repo.speichern(sparrate(id: 1, zielkontoId: 3), mitZielkonto: true);
      // Ändern ohne Wunsch lässt das gespeicherte Konto stehen – mit anderem
      // Wert im Posten ebenso wie ohne.
      await repo.speichern(sparrate(id: 1, bezeichnung: 'Sparrate Tagesgeld', zielkontoId: 4));
      expect(await zielkontoInDerZeile(1), 3);
      await repo.speichern(sparrate(id: 1, bezeichnung: 'Sparrate Tagesgeld'));
      expect(await zielkontoInDerZeile(1), 3);
      final gelesen = (await repo.beobachte(Postenart.ausgabe).first).single;
      expect((gelesen.bezeichnung, gelesen.zielkontoId), ('Sparrate Tagesgeld', 3));
    });

    test('eine Einnahme ignoriert es', () async {
      await repo.speichern(
        const Posten(
          art: Postenart.einnahme,
          bezeichnung: 'Gehalt',
          kategorie: 'Gehalt',
          betrag: 4000,
          intervall: 'monatlich',
          zielkontoId: 3,
        ),
        mitZielkonto: true,
      );

      final einnahme = (await repo.beobachte(Postenart.einnahme).first).single;
      expect((einnahme.bezeichnung, einnahme.betrag, einnahme.zielkontoId), ('Gehalt', 4000, null));
      expect(await db.select(db.ausgaben).get(), isEmpty);
    });
  });

  group('Verweise von Vorauszahlungen und bewilligten Leistungen', () {
    Future<void> posten(Postenart art, String name, {DateTime? beginn, DateTime? ende}) =>
        repo.speichern(Posten(
          art: art,
          bezeichnung: name,
          kategorie: art == Postenart.einnahme ? 'Kindergeld & Zuschüsse' : 'Steuern',
          kostenart: art == Postenart.einnahme ? null : 'Fix',
          betrag: 275,
          intervall: 'vierteljährlich',
          beginn: beginn,
          ende: ende,
        ));

    /// Drei Glieder einer geteilten Reihe (ids 1 bis 3) und ein Posten daneben
    /// (id 4) – bei Einnahmen und Ausgaben gleich, damit die Nummern beider
    /// Seiten übereinstimmen.
    Future<void> reihen() async {
      for (final art in Postenart.values) {
        await posten(art, 'Reihe', beginn: DateTime.utc(2026), ende: DateTime.utc(2026, 6, 30));
        await posten(art, 'Reihe',
            beginn: DateTime.utc(2026, 7), ende: DateTime.utc(2026, 12, 31));
        await posten(art, 'Reihe', beginn: DateTime.utc(2027));
        await posten(art, 'Daneben');
      }
    }

    Future<void> rate(int? ausgabe) =>
        db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
              steuerjahr: 2027,
              person: 'Person 2',
              faelligAm: DateTime.utc(2027, 3, 10),
              einkommensteuer: const Value(250),
              soli: const Value(10),
              kirchensteuer: const Value(15),
              bezahltAm: Value(DateTime.utc(2027, 3, 9)),
              ausgabeId: Value(ausgabe),
              notiz: const Value('Bescheid'),
            ));

    Future<void> bewilligung(int? einnahme) =>
        db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
              art: 'wohngeld',
              von: Value(DateTime.utc(2027)),
              bis: Value(DateTime.utc(2027, 6, 30)),
              betragMonat: const Value(301),
              beantragtAm: Value(DateTime.utc(2026, 11, 2)),
              bescheidVom: Value(DateTime.utc(2026, 12, 10)),
              einnahmeId: Value(einnahme),
              notiz: const Value('Az. 1'),
            ));

    Future<List<SteuervorauszahlungZeile>> raten() => (db.select(db.steuervorauszahlungen)
          ..orderBy([(r) => OrderingTerm(expression: r.id)]))
        .get();
    Future<List<BewilligungZeile>> bewilligungen() => (db.select(db.bewilligungen)
          ..orderBy([(b) => OrderingTerm(expression: b.id)]))
        .get();

    Posten nr(Postenart art, int id) => Posten(
          id: id,
          art: art,
          bezeichnung: 'Reihe',
          kategorie: '',
          betrag: 275,
          intervall: 'vierteljährlich',
        );

    setUp(() async {
      await reihen();
      for (final ziel in [2, 3, 3, 4, null]) {
        await rate(ziel);
        await bewilligung(ziel);
      }
    });

    test('gezählt wird je Art, wie viele auf den Posten zeigen', () async {
      // Eine Rate mehr als Bewilligungen: So fiele eine vertauschte Seite auf.
      await rate(4);
      for (final (id, ausgabe, einnahme) in [
        (1, 0, 0),
        (2, 1, 1),
        (3, 2, 2),
        (4, 2, 1),
        (9, 0, 0),
      ]) {
        expect(await repo.anzahlVerweise(Postenart.ausgabe, id), ausgabe, reason: '$id');
        expect(await repo.anzahlVerweise(Postenart.einnahme, id), einnahme, reason: '$id');
      }
    });

    test('Löschen einer Ausgabe leert den Verweis ihrer Raten, sonst ändert sich nichts',
        () async {
      final ratenVorher = await raten();
      final bewilligungenVorher = await bewilligungen();

      await repo.loeschen(nr(Postenart.ausgabe, 3));

      expect([for (final a in await db.select(db.ausgaben).get()) a.id], [1, 2, 4]);
      expect(await raten(), [
        for (final r in ratenVorher)
          r.ausgabeId == 3 ? r.copyWith(ausgabeId: const Value(null)) : r,
      ]);
      expect([for (final r in await raten()) r.ausgabeId], [2, null, null, 4, null]);
      expect(await bewilligungen(), bewilligungenVorher);
    });

    test('Löschen einer Einnahme leert den Verweis ihrer Bewilligungen, sonst ändert sich nichts',
        () async {
      final ratenVorher = await raten();
      final bewilligungenVorher = await bewilligungen();

      await repo.loeschen(nr(Postenart.einnahme, 3));

      expect([for (final e in await db.select(db.einnahmen).get()) e.id], [1, 2, 4]);
      expect(await bewilligungen(), [
        for (final b in bewilligungenVorher)
          b.einnahmeId == 3 ? b.copyWith(einnahmeId: const Value(null)) : b,
      ]);
      expect([for (final b in await bewilligungen()) b.einnahmeId], [2, null, null, 4, null]);
      expect(await raten(), ratenVorher);
    });

    test('scheitert das Löschen, bleiben die Verweise', () async {
      final ratenVorher = await raten();
      final bewilligungenVorher = await bewilligungen();
      for (final tabelle in ['ausgaben', 'einnahmen']) {
        await db.customStatement('CREATE TRIGGER stoerung_$tabelle BEFORE DELETE ON $tabelle '
            "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      }

      for (final art in Postenart.values) {
        await expectLater(
          repo.loeschen(nr(art, 3)),
          throwsA(predicate((e) => '$e'.contains('gestört'))),
        );
        // Ebenso, wenn das Zusammenführen mittendrin scheitert.
        await expectLater(
          repo.zusammenfuehren(art, [1, 2, 3]),
          throwsA(predicate((e) => '$e'.contains('gestört'))),
        );
      }
      expect(await raten(), ratenVorher);
      expect(await bewilligungen(), bewilligungenVorher);
    });

    test('Zusammenführen von Ausgaben setzt die Raten der übrigen Glieder auf das erste',
        () async {
      await rate(1);
      final bewilligungenVorher = await bewilligungen();
      final ratenVorher = await raten();

      expect(await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]), 2);

      expect([for (final r in await raten()) r.ausgabeId], [1, 1, 1, 4, null, 1]);
      expect(await raten(), [
        for (final r in ratenVorher)
          r.ausgabeId == 2 || r.ausgabeId == 3 ? r.copyWith(ausgabeId: const Value(1)) : r,
      ]);
      expect(await bewilligungen(), bewilligungenVorher);
    });

    test('Zusammenführen von Einnahmen setzt die Bewilligungen der übrigen Glieder auf das erste',
        () async {
      await bewilligung(1);
      final ratenVorher = await raten();
      final bewilligungenVorher = await bewilligungen();

      expect(await repo.zusammenfuehren(Postenart.einnahme, [1, 2, 3]), 2);

      expect([for (final b in await bewilligungen()) b.einnahmeId], [1, 1, 1, 4, null, 1]);
      expect(await bewilligungen(), [
        for (final b in bewilligungenVorher)
          b.einnahmeId == 2 || b.einnahmeId == 3 ? b.copyWith(einnahmeId: const Value(1)) : b,
      ]);
      expect(await raten(), ratenVorher);
    });

    test('ist es keine Kette mehr, bleibt jeder Verweis', () async {
      final ratenVorher = await raten();
      final bewilligungenVorher = await bewilligungen();
      for (final art in Postenart.values) {
        await expectLater(
          repo.zusammenfuehren(art, [1, 3, 2]),
          throwsA(isA<PostenketteGeaendert>()),
        );
      }
      expect(await raten(), ratenVorher);
      expect(await bewilligungen(), bewilligungenVorher);
    });

    test('ein Verweis ins Leere bleibt stehen und trifft keinen neuen Posten', () async {
      // Der Posten 4 verschwindet, ohne dass jemand den Verweis leert.
      await (db.delete(db.ausgaben)..where((a) => a.id.equals(4))).go();
      await (db.delete(db.einnahmen)..where((e) => e.id.equals(4))).go();

      for (final art in Postenart.values) {
        await posten(art, 'Neu');
        await repo.loeschen(nr(art, 1));
        expect(await repo.anzahlVerweise(art, 4), 1, reason: '$art');
      }
      expect([for (final a in await db.select(db.ausgaben).get()) a.id], [2, 3, 5]);
      expect([for (final e in await db.select(db.einnahmen).get()) e.id], [2, 3, 5]);
      expect([for (final r in await raten()) r.ausgabeId], [2, 3, 3, 4, null]);
      expect([for (final b in await bewilligungen()) b.einnahmeId], [2, 3, 3, 4, null]);
    });

    test('Löschen und Zusammenführen melden sich an den Strömen der Raten und Bewilligungen',
        () async {
      final ausRaten = StreamIterator(db.select(db.steuervorauszahlungen).watch());
      final ausBewilligungen = StreamIterator(db.select(db.bewilligungen).watch());
      addTearDown(ausRaten.cancel);
      addTearDown(ausBewilligungen.cancel);
      Future<List<int?>> naechsteRaten() async {
        expect(await ausRaten.moveNext().timeout(const Duration(seconds: 10)), isTrue);
        return [for (final r in ausRaten.current) r.ausgabeId];
      }

      Future<List<int?>> naechsteBewilligungen() async {
        expect(await ausBewilligungen.moveNext().timeout(const Duration(seconds: 10)), isTrue);
        return [for (final b in ausBewilligungen.current) b.einnahmeId];
      }

      expect(await naechsteRaten(), [2, 3, 3, 4, null]);
      expect(await naechsteBewilligungen(), [2, 3, 3, 4, null]);

      await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]);
      expect(await naechsteRaten(), [1, 1, 1, 4, null]);
      await repo.loeschen(nr(Postenart.ausgabe, 1));
      expect(await naechsteRaten(), [null, null, null, 4, null]);

      await repo.zusammenfuehren(Postenart.einnahme, [1, 2, 3]);
      expect(await naechsteBewilligungen(), [1, 1, 1, 4, null]);
      await repo.loeschen(nr(Postenart.einnahme, 1));
      expect(await naechsteBewilligungen(), [null, null, null, 4, null]);
    });

    group('und von Zählern, Wohnungen und Renten', () {
      // Eine Eingabe gibt es für diese Spalten nicht; sie sind direkt gefüllt.
      late int wohnung;

      Future<void> zaehler(String name, {int? ausgabe, int? einnahme, int? vertrag}) =>
          db.into(db.zaehler).insert(ZaehlerCompanion.insert(
                name: name,
                medium: 'Strom',
                objektId: Value(wohnung),
                vertragId: Value(vertrag),
                ausgabeId: Value(ausgabe),
                einnahmeId: Value(einnahme),
              ));

      Future<void> renten(String person, int? gesetzlich, int? betrieb, int? privat) =>
          db.into(db.rentenangaben).insert(RentenangabenCompanion.insert(
                person: person,
                gesetzlicheRente: const Value(1400),
                gesetzlicheEinnahmeId: Value(gesetzlich),
                betriebsEinnahmeId: Value(betrieb),
                privateEinnahmeId: Value(privat),
              ));

      /// Alle Zeilen der drei Tabellen, je Tabelle nach ihrem Schlüssel.
      Future<(List<ZaehlerZeile>, List<ObjektZeile>, List<RentenangabenZeile>)>
          alles() async => (
                await (db.select(db.zaehler)
                      ..orderBy([(z) => OrderingTerm(expression: z.id)]))
                    .get(),
                await (db.select(db.objekte)
                      ..orderBy([(o) => OrderingTerm(expression: o.id)]))
                    .get(),
                await (db.select(db.rentenangaben)
                      ..orderBy([(r) => OrderingTerm(expression: r.person)]))
                    .get(),
              );

      /// Die Wohnung je Ausgabe.
      Future<Map<int, int?>> wohnungen() async => {
            for (final a in await db.select(db.ausgaben).get()) a.id: a.objektId,
          };

      Future<void> wohnungDerAusgabe(int id, int? wohnung) =>
          (db.update(db.ausgaben)..where((a) => a.id.equals(id)))
              .write(AusgabenCompanion(objektId: Value(wohnung)));

      setUp(() async {
        wohnung = await ersteWohnung(db);
        // Ausgaben, Einnahmen und Verträge tragen dieselben Nummern: So fiele
        // auf, wenn der Verweis einer anderen Spalte geleert würde.
        for (final id in [1, 2, 3, 4]) {
          await zaehler('Ausgabe $id', ausgabe: id);
          await zaehler('Einnahme $id', einnahme: id);
          await zaehler('Vertrag $id', vertrag: id);
        }
        await db.update(db.objekte).write(const ObjekteCompanion(zahlungAusgabeId: Value(3)));
        await db.into(db.objekte).insert(ObjekteCompanion.insert(
              name: 'Ferienhaus',
              zahlungAusgabeId: const Value(4),
            ));
        await db.into(db.objekte).insert(ObjekteCompanion.insert(
              name: 'Wohnung Lindenstraße',
              zahlungVertragId: const Value(3),
            ));
        await renten('Person 1', 3, 4, 3);
        await renten('Person 2', 2, 3, null);
      });

      test('Löschen einer Ausgabe leert den Verweis ihres Zählers und ihrer Wohnung, sonst '
          'keinen', () async {
        final (zaehlerVorher, wohnungenVorher, rentenVorher) = await alles();

        await repo.loeschen(nr(Postenart.ausgabe, 3));

        final (zaehlerNachher, wohnungenNachher, rentenNachher) = await alles();
        expect(zaehlerNachher, [
          for (final z in zaehlerVorher)
            z.name == 'Ausgabe 3' ? z.copyWith(ausgabeId: const Value(null)) : z,
        ]);
        expect([for (final z in zaehlerNachher) ?z.ausgabeId], [1, 2, 4]);
        expect([for (final o in wohnungenNachher) o.zahlungAusgabeId], [null, 4, null]);
        expect(wohnungenNachher, [
          wohnungenVorher.first.copyWith(zahlungAusgabeId: const Value(null)),
          ...wohnungenVorher.skip(1),
        ]);
        expect(rentenNachher, rentenVorher);
      });

      test('Löschen einer Einnahme leert den Verweis ihres Zählers und jede Rente, die sie '
          'nennt', () async {
        final (zaehlerVorher, wohnungenVorher, rentenVorher) = await alles();

        await repo.loeschen(nr(Postenart.einnahme, 3));

        final (zaehlerNachher, wohnungenNachher, rentenNachher) = await alles();
        expect(zaehlerNachher, [
          for (final z in zaehlerVorher)
            z.name == 'Einnahme 3' ? z.copyWith(einnahmeId: const Value(null)) : z,
        ]);
        expect([for (final z in zaehlerNachher) ?z.einnahmeId], [1, 2, 4]);
        expect(wohnungenNachher, wohnungenVorher);
        // Die Rente, die eine andere Einnahme nennt, behält sie.
        expect(rentenNachher, [
          rentenVorher.first.copyWith(
            gesetzlicheEinnahmeId: const Value(null),
            privateEinnahmeId: const Value(null),
          ),
          rentenVorher.last.copyWith(betriebsEinnahmeId: const Value(null)),
        ]);
        expect(
          [
            for (final r in rentenNachher)
              (r.gesetzlicheEinnahmeId, r.betriebsEinnahmeId, r.privateEinnahmeId),
          ],
          [(null, 4, null), (2, null, null)],
        );
      });

      test('nach dem Zusammenführen von Ausgaben zeigen Zähler und Wohnung auf das erste '
          'Glied', () async {
        final (zaehlerVorher, wohnungenVorher, rentenVorher) = await alles();

        expect(await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]), 2);

        final (zaehlerNachher, wohnungenNachher, rentenNachher) = await alles();
        expect(zaehlerNachher, [
          for (final z in zaehlerVorher)
            z.name == 'Ausgabe 2' || z.name == 'Ausgabe 3'
                ? z.copyWith(ausgabeId: const Value(1))
                : z,
        ]);
        expect([for (final z in zaehlerNachher) ?z.ausgabeId], [1, 1, 1, 4]);
        expect(wohnungenNachher, [
          wohnungenVorher.first.copyWith(zahlungAusgabeId: const Value(1)),
          ...wohnungenVorher.skip(1),
        ]);
        expect(rentenNachher, rentenVorher);
      });

      test('nach dem Zusammenführen von Einnahmen zeigen Zähler und Renten auf das erste '
          'Glied', () async {
        final (zaehlerVorher, wohnungenVorher, _) = await alles();

        expect(await repo.zusammenfuehren(Postenart.einnahme, [1, 2, 3]), 2);

        final (zaehlerNachher, wohnungenNachher, rentenNachher) = await alles();
        expect(zaehlerNachher, [
          for (final z in zaehlerVorher)
            z.name == 'Einnahme 2' || z.name == 'Einnahme 3'
                ? z.copyWith(einnahmeId: const Value(1))
                : z,
        ]);
        expect([for (final z in zaehlerNachher) ?z.einnahmeId], [1, 1, 1, 4]);
        expect(wohnungenNachher, wohnungenVorher);
        expect(
          [
            for (final r in rentenNachher)
              (r.gesetzlicheEinnahmeId, r.betriebsEinnahmeId, r.privateEinnahmeId),
          ],
          [(1, 4, 1), (1, 1, null)],
        );
      });

      for (final (glieder, ergebnis) in [
        ([null, 2, 1], 2),
        ([1, 2, null], 1),
        ([null, null, 3], 3),
        ([null, null, null], null),
      ]) {
        test('Glieder mit den Wohnungen $glieder ergeben nach dem Zusammenführen $ergebnis',
            () async {
          for (final (i, wohnung) in glieder.indexed) {
            await wohnungDerAusgabe(i + 1, wohnung);
          }
          // Die Ausgabe daneben behält ihre eigene.
          await wohnungDerAusgabe(4, 3);

          expect(await repo.zusammenfuehren(Postenart.ausgabe, [1, 2, 3]), 2);

          expect(await wohnungen(), {1: ergebnis, 4: 3});
        });
      }

      test('sind frühere Glieder nachgetragen, zählt die Reihenfolge der Kette, nicht die der '
          'Nummern', () async {
        const art = Postenart.ausgabe;
        await posten(art, 'Nachgetragen', beginn: DateTime.utc(2027));
        await posten(art, 'Nachgetragen',
            beginn: DateTime.utc(2026, 7), ende: DateTime.utc(2026, 12, 31));
        await posten(art, 'Nachgetragen',
            beginn: DateTime.utc(2026), ende: DateTime.utc(2026, 6, 30));
        await wohnungDerAusgabe(5, 1);
        await wohnungDerAusgabe(6, 2);
        await zaehler('Ausgabe 5', ausgabe: 5);
        await zaehler('Ausgabe 6', ausgabe: 6);
        await (db.update(db.objekte)..where((o) => o.name.equals('Ferienhaus')))
            .write(const ObjekteCompanion(zahlungAusgabeId: Value(5)));

        expect(await repo.zusammenfuehren(art, [7, 6, 5]), 2);

        expect(await wohnungen(), {1: null, 2: null, 3: null, 4: null, 7: 2});
        final (zaehlerNachher, wohnungenNachher, _) = await alles();
        expect([for (final z in zaehlerNachher) ?z.ausgabeId], [1, 2, 3, 4, 7, 7]);
        expect([for (final o in wohnungenNachher) o.zahlungAusgabeId], [3, 7, null]);
      });

      test('scheitert das Löschen oder Zusammenführen oder ist es keine Kette mehr, bleibt '
          'jeder Verweis', () async {
        await wohnungDerAusgabe(2, 2);
        final (zaehlerVorher, wohnungenVorher, rentenVorher) = await alles();
        Future<void> unveraendert() async {
          final (zaehlerNachher, wohnungenNachher, rentenNachher) = await alles();
          expect(zaehlerNachher, zaehlerVorher);
          expect(wohnungenNachher, wohnungenVorher);
          expect(rentenNachher, rentenVorher);
          expect(await wohnungen(), {1: null, 2: 2, 3: null, 4: null});
        }

        for (final art in Postenart.values) {
          await expectLater(
            repo.zusammenfuehren(art, [1, 3, 2]),
            throwsA(isA<PostenketteGeaendert>()),
          );
        }
        await unveraendert();

        final gestoert = throwsA(predicate((e) => '$e'.contains('gestört')));
        for (final tabelle in ['ausgaben', 'einnahmen']) {
          await db.customStatement('CREATE TRIGGER stoerung_$tabelle BEFORE DELETE ON $tabelle '
              "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
        }
        for (final art in Postenart.values) {
          await expectLater(repo.loeschen(nr(art, 3)), gestoert);
          await expectLater(repo.zusammenfuehren(art, [1, 2, 3]), gestoert);
        }
        await unveraendert();
      });

      test('gezählt werden sie nicht', () async {
        for (final (id, anzahl) in [(1, 0), (2, 1), (3, 2), (4, 1)]) {
          for (final art in Postenart.values) {
            expect(await repo.anzahlVerweise(art, id), anzahl, reason: '$art $id');
          }
        }
      });
    });
  });
}
