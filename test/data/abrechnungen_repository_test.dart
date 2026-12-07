import 'package:drift/drift.dart';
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

  test('eine Einstellung lässt sich ändern, ohne die anderen zu berühren', () async {
    await db.setzeEinstellung(Einstellung.anfangssaldo, '2500.0');

    expect(await db.einstellung(Einstellung.anfangssaldo), '2500.0');
    expect(await db.einstellung(Einstellung.warnfristTage), '60');
  });
}
