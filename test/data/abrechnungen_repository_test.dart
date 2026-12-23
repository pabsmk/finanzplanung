import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late AbrechnungenRepository repo;

  AbrechnungenCompanion abrechnung(String name, DateTime? faelligAm, double betrag) =>
      AbrechnungenCompanion(
        name: Value(name),
        faelligAm: Value(faelligAm),
        betrag: Value(betrag),
      );

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = AbrechnungenRepository(db);
  });
  tearDown(() => db.close());

  test('Abrechnungen kommen nach Fälligkeit; neue zählen ohne Angabe im Plan', () async {
    await repo.speichern(abrechnung('Nebenkosten', DateTime.utc(2026, 11, 14), -242.25));
    await repo.speichern(abrechnung('Steuer', DateTime.utc(2026, 6, 30), 420));

    final liste = await repo.beobachteAbrechnungen().first;
    expect(liste.map((a) => a.name), ['Steuer', 'Nebenkosten']);
    expect(liste.every((a) => a.beruecksichtigen), isTrue);
  });

  test('Ändern und Löschen treffen nur die eine Abrechnung', () async {
    await repo.speichern(abrechnung('Nebenkosten', DateTime.utc(2026, 11, 14), -242.25));
    await repo.speichern(abrechnung('Steuer', DateTime.utc(2026, 6, 30), 420));
    final steuer = (await repo.beobachteAbrechnungen().first).first;

    await repo.speichern(
      AbrechnungenCompanion(
        name: const Value('Steuererstattung'),
        faelligAm: Value(DateTime.utc(2026, 7, 15)),
        betrag: const Value(450),
        beruecksichtigen: const Value(false),
      ),
      id: steuer.id,
    );
    var liste = await repo.beobachteAbrechnungen().first;
    final geaendert = liste.firstWhere((a) => a.id == steuer.id);
    expect((geaendert.name, geaendert.betrag, geaendert.beruecksichtigen),
        ('Steuererstattung', 450, false));

    await repo.loeschen(steuer.id);
    liste = await repo.beobachteAbrechnungen().first;
    expect(liste.single.name, 'Nebenkosten');
  });

  group('uebernehmen', () {
    test('trägt alle ein, nennt ihre Zahl und lässt die alten unverändert', () async {
      await repo.speichern(abrechnung('Nebenkosten 2025', DateTime.utc(2026, 11, 14), -242.25));
      await repo.speichern(AbrechnungenCompanion(
        name: const Value('Kfz-Steuer'),
        faelligAm: Value(DateTime.utc(2026, 10, 15)),
        betrag: const Value(-35),
        quelle: const Value('Bescheid'),
        beruecksichtigen: const Value(false),
      ));
      final vorher = await repo.beobachteAbrechnungen().first;

      final anzahl = await repo.uebernehmen([
        abrechnung('Nebenkosten 2026', DateTime.utc(2027, 11, 14), -242.25),
        AbrechnungenCompanion(
          name: const Value('Kfz-Steuer'),
          faelligAm: Value(DateTime.utc(2027, 10, 15)),
          betrag: const Value(-40),
          quelle: const Value('Bescheid'),
          beruecksichtigen: const Value(false),
        ),
      ]);

      expect(anzahl, 2);
      final nachher = await repo.beobachteAbrechnungen().first;
      expect(nachher, hasLength(4));
      for (final alt in vorher) {
        expect(nachher.firstWhere((a) => a.id == alt.id), alt);
      }
      final neu = nachher.where((a) => !vorher.any((v) => v.id == a.id)).toList();
      expect(
        neu.map((a) => (a.name, a.faelligAm, a.betrag, a.quelle, a.beruecksichtigen)),
        [
          ('Kfz-Steuer', DateTime.utc(2027, 10, 15), -40, 'Bescheid', false),
          ('Nebenkosten 2026', DateTime.utc(2027, 11, 14), -242.25, '', true),
        ],
      );
    });

    test('ohne Zeilen trägt es nichts ein', () async {
      expect(await repo.uebernehmen([]), 0);
      expect(await repo.beobachteAbrechnungen().first, isEmpty);
    });

    test('scheitert eine Zeile, entsteht keine', () async {
      await repo.speichern(abrechnung('Strom', DateTime.utc(2026, 3, 15), -86));

      await expectLater(
        repo.uebernehmen([
          abrechnung('Strom', DateTime.utc(2027, 3, 15), -86),
          // Ohne Namen lässt sich keine Abrechnung anlegen.
          AbrechnungenCompanion(
            faelligAm: Value(DateTime.utc(2027, 9, 15)),
            betrag: const Value(-1),
          ),
        ]),
        throwsA(anything),
      );

      final liste = await repo.beobachteAbrechnungen().first;
      expect(liste.map((a) => (a.name, a.faelligAm)), [('Strom', DateTime.utc(2026, 3, 15))]);
    });
  });

  /// Legt einen Posten an und gibt seine Nummer zurück.
  Future<int> lege(String name, double betrag, {DateTime? faelligAm}) =>
      db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
            name: name,
            faelligAm: Value(faelligAm ?? DateTime.utc(2026, 11, 14)),
            betrag: betrag,
          ));

  Future<AbrechnungZeile> zeile(int id) =>
      (db.select(db.abrechnungen)..where((a) => a.id.equals(id))).getSingle();

  Future<List<AbrechnungZeile>> alle() => db.select(db.abrechnungen).get();

  group('alsBezahltAbhaken', () {
    test('schreibt den Tag ohne Uhrzeit und den tatsächlichen Betrag', () async {
      final id = await lege('Nebenkosten', -200);
      final andere = await lege('Steuer', 420);

      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime(2026, 12, 5, 23, 30), istBetrag: -238.9);

      final z = await zeile(id);
      expect(z.bezahltAm, DateTime.utc(2026, 12, 5));
      expect(z.istBetrag, -238.9);
      expect((z.name, z.betrag, z.faelligAm), ('Nebenkosten', -200, DateTime.utc(2026, 11, 14)));
      // Der andere Posten bleibt offen.
      final b = await zeile(andere);
      expect((b.bezahltAm, b.istBetrag), (null, null));
    });

    test('ohne Betrag gilt der geplante – ein früher festgehaltener fällt weg', () async {
      final id = await lege('Nebenkosten', -200);
      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: -238.9);

      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 7));

      final z = await zeile(id);
      expect((z.bezahltAm, z.istBetrag), (DateTime.utc(2026, 12, 7), null));
    });

    test('ein zweiter Haken mit Betrag ersetzt Tag und Betrag', () async {
      final id = await lege('Nebenkosten', -200);
      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 5));

      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 8), istBetrag: -210);

      final z = await zeile(id);
      expect((z.bezahltAm, z.istBetrag), (DateTime.utc(2026, 12, 8), -210));
    });

    test('der Betrag 0 und ein Betrag in Gegenrichtung bleiben, wie sie sind', () async {
      final nullBetrag = await lege('Wasser', -200);
      final gegen = await lege('Heizung', -200);

      await repo.alsBezahltAbhaken(nullBetrag, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: 0);
      await repo.alsBezahltAbhaken(gegen, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: 30);

      expect((await zeile(nullBetrag)).istBetrag, 0);
      expect((await zeile(gegen)).istBetrag, 30);
    });

    for (final (name, wert) in [
      ('unendlich', double.infinity),
      ('minus unendlich', double.negativeInfinity),
      ('NaN', double.nan),
    ]) {
      test('ein Betrag $name wird abgelehnt, und es steht nichts in der Datenbank', () async {
        final offen = await lege('Nebenkosten', -200);
        final bezahlt = await lege('Steuer', 420);
        await repo.alsBezahltAbhaken(bezahlt, bezahltAm: DateTime.utc(2026, 7, 1), istBetrag: 400);
        final vorher = await alle();

        await expectLater(
          repo.alsBezahltAbhaken(offen, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: wert),
          throwsArgumentError,
        );
        await expectLater(
          repo.alsBezahltAbhaken(bezahlt, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: wert),
          throwsArgumentError,
        );

        expect(await alle(), vorher);
      });
    }

    test('einen Posten, den es nicht gibt, meldet es – und schreibt nichts', () async {
      final id = await lege('Nebenkosten', -200);
      final vorher = await alle();

      await expectLater(
        repo.alsBezahltAbhaken(id + 1, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: -1),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', 'Den einmaligen Posten gibt es nicht mehr.')),
      );

      expect(await alle(), vorher);
    });
  });

  group('speichern einer Abrechnung, die es nicht gibt', () {
    test('meldet es – und schreibt nichts', () async {
      final id = await lege('Nebenkosten', -200);
      final vorher = await alle();

      await expectLater(
        repo.speichern(const AbrechnungenCompanion(name: Value('Neu')), id: id + 1),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', 'Den einmaligen Posten gibt es nicht mehr.')),
      );

      expect(await alle(), vorher);
    });
  });

  group('bezahltZuruecknehmen', () {
    test('leert Tag und Betrag und gibt die Zeile von vorher zurück', () async {
      final id = await lege('Nebenkosten', -200);
      final andere = await lege('Steuer', 420);
      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: -238.9);
      await repo.alsBezahltAbhaken(andere, bezahltAm: DateTime.utc(2026, 7, 1));
      final vorher = await zeile(id);
      final anderePosten = await zeile(andere);

      final zurueck = await repo.bezahltZuruecknehmen(id);

      expect(zurueck, vorher);
      expect((zurueck!.bezahltAm, zurueck.istBetrag), (DateTime.utc(2026, 12, 5), -238.9));
      final z = await zeile(id);
      expect((z.bezahltAm, z.istBetrag), (null, null));
      expect((z.name, z.betrag, z.faelligAm), (vorher.name, vorher.betrag, vorher.faelligAm));
      expect(await zeile(andere), anderePosten);
    });

    test('einen Posten, den es nicht gibt, beantwortet es mit null', () async {
      final id = await lege('Nebenkosten', -200);
      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 5));
      final vorher = await alle();

      expect(await repo.bezahltZuruecknehmen(id + 1), isNull);
      expect(await alle(), vorher);
    });
  });

  group('speichern mit „bezahlt am“ und tatsächlichem Betrag', () {
    test('ein tatsächlicher Betrag ohne „bezahlt am“ wird abgelehnt – auch beim Anlegen',
        () async {
      await expectLater(
        repo.speichern(AbrechnungenCompanion(
          name: const Value('Nebenkosten'),
          betrag: const Value(-200),
          istBetrag: const Value(-210),
        )),
        throwsA(isA<ArgumentError>().having(
            (e) => e.message, 'message', 'Ein tatsächlicher Betrag braucht „bezahlt am“.')),
      );
      expect(await alle(), isEmpty);
    });

    test('nur ein tatsächlicher Betrag an einem bezahlten Posten wird abgelehnt', () async {
      final id = await lege('Nebenkosten', -200);
      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: -238.9);
      final vorher = await zeile(id);

      await expectLater(
        repo.speichern(const AbrechnungenCompanion(istBetrag: Value(-250)), id: id),
        throwsArgumentError,
      );
      await expectLater(
        repo.speichern(
          const AbrechnungenCompanion(bezahltAm: Value(null), istBetrag: Value(-250)),
          id: id,
        ),
        throwsArgumentError,
      );

      expect(await zeile(id), vorher);
    });

    test('wird „bezahlt am“ geleert, fällt der tatsächliche Betrag mit', () async {
      final id = await lege('Nebenkosten', -200);
      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: -238.9);

      await repo.speichern(const AbrechnungenCompanion(bezahltAm: Value(null)), id: id);

      final z = await zeile(id);
      expect((z.bezahltAm, z.istBetrag), (null, null));
    });

    test('ein nicht endlicher Betrag wird abgelehnt', () async {
      final id = await lege('Nebenkosten', -200);
      final vorher = await zeile(id);

      for (final wert in [double.nan, double.infinity, double.negativeInfinity]) {
        await expectLater(
          repo.speichern(
            AbrechnungenCompanion(
              bezahltAm: Value(DateTime.utc(2026, 12, 5)),
              istBetrag: Value(wert),
            ),
            id: id,
          ),
          throwsArgumentError,
        );
      }

      expect(await zeile(id), vorher);
    });

    test('was nicht mitkommt, bleibt stehen', () async {
      final id = await lege('Nebenkosten', -200);
      await repo.alsBezahltAbhaken(id, bezahltAm: DateTime.utc(2026, 12, 5), istBetrag: -238.9);

      await repo.speichern(
        const AbrechnungenCompanion(name: Value('Nebenkosten 2025'), betrag: Value(-220)),
        id: id,
      );

      final z = await zeile(id);
      expect((z.name, z.betrag), ('Nebenkosten 2025', -220));
      expect((z.bezahltAm, z.istBetrag), (DateTime.utc(2026, 12, 5), -238.9));
    });

    test('mit beiden Werten wird der Posten bezahlt gespeichert', () async {
      final id = await lege('Nebenkosten', -200);

      await repo.speichern(
        AbrechnungenCompanion(
          bezahltAm: Value(DateTime.utc(2026, 12, 5)),
          istBetrag: const Value(-238.9),
        ),
        id: id,
      );
      var z = await zeile(id);
      expect((z.bezahltAm, z.istBetrag), (DateTime.utc(2026, 12, 5), -238.9));

      // Ein leeres Feld „Tatsächlicher Betrag“ heißt „wie geplant“.
      await repo.speichern(
        AbrechnungenCompanion(
          bezahltAm: Value(DateTime.utc(2026, 12, 6)),
          istBetrag: const Value(null),
        ),
        id: id,
      );
      z = await zeile(id);
      expect((z.bezahltAm, z.istBetrag), (DateTime.utc(2026, 12, 6), null));
    });
  });

  group('uebernehmen bezahlter Posten', () {
    for (final (name, bezahlt) in [
      (
        'mit „bezahlt am“',
        AbrechnungenCompanion(
          name: const Value('Nebenkosten 2026'),
          betrag: const Value(-200),
          bezahltAm: Value(DateTime.utc(2026, 12, 5)),
        ),
      ),
      (
        'mit tatsächlichem Betrag',
        const AbrechnungenCompanion(
          name: Value('Nebenkosten 2026'),
          betrag: Value(-200),
          istBetrag: Value(-210),
        ),
      ),
    ]) {
      test('eine Zeile $name wird abgelehnt, und es wird nichts eingetragen', () async {
        await lege('Strom', -86);
        final vorher = await alle();

        await expectLater(
          repo.uebernehmen([
            abrechnung('Strom 2027', DateTime.utc(2027, 3, 15), -86),
            bezahlt,
          ]),
          throwsArgumentError,
        );
        expect(await alle(), vorher);

        // Auch allein trägt sie nichts ein.
        await expectLater(repo.uebernehmen([bezahlt]), throwsArgumentError);
        expect(await alle(), vorher);
      });
    }

    test('ausdrücklich leere Werte sind kein Haken', () async {
      final anzahl = await repo.uebernehmen([
        const AbrechnungenCompanion(
          name: Value('Nebenkosten 2026'),
          betrag: Value(-200),
          bezahltAm: Value(null),
          istBetrag: Value(null),
        ),
      ]);

      expect(anzahl, 1);
      final z = (await alle()).single;
      expect((z.bezahltAm, z.istBetrag), (null, null));
    });
  });

  test('eine Einstellung lässt sich ändern, ohne die anderen zu berühren', () async {
    await db.setzeEinstellung(Einstellung.anfangssaldo, '2500.0');

    expect(await db.einstellung(Einstellung.anfangssaldo), '2500.0');
    expect(await db.einstellung(Einstellung.warnfristTage), '60');
  });
}
