import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Merkt sich, wie viele Werte die größte Anweisung getragen hat.
class _Wertezaehler extends QueryInterceptor {
  int groesste = 0;

  void _zaehle(List<Object?> args) {
    if (args.length > groesste) groesste = args.length;
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor executor, String statement, List<Object?> args) {
    _zaehle(args);
    return super.runSelect(executor, statement, args);
  }

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) {
    _zaehle(args);
    return super.runUpdate(executor, statement, args);
  }

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) {
    _zaehle(args);
    return super.runDelete(executor, statement, args);
  }
}

void main() {
  late AppDatenbank db;
  late _Wertezaehler werte;

  setUp(() {
    werte = _Wertezaehler();
    db = AppDatenbank(NativeDatabase.memory().interceptWith(werte));
  });
  tearDown(() => db.close());

  /// Ein Beleg, an dem jede Spalte einen eigenen Wert trägt.
  Future<int> beleg({String? herkunft, int? buchung, int? zahlung}) =>
      db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
            datum: DateTime.utc(2027, 1, 4),
            beschreibung: 'Malerarbeiten Flur',
            steuerkategorie: 'Handwerkerleistungen',
            person: const Value('Person 2'),
            betrag: 480,
            erstattung: const Value(12.5),
            belegVorhanden: const Value(false),
            notiz: const Value('Rechnung im Ordner'),
            herkunft: Value(herkunft),
            nebenkostenNr: const Value(3),
            zeitraumVon: Value(DateTime.utc(2026, 1, 1)),
            zeitraumBis: Value(DateTime.utc(2026, 12, 31)),
            steuerjahr: const Value(2026),
            buchungId: Value(buchung),
            zahlungId: Value(zahlung),
          ));

  Future<Map<int, SteuerbelegZeile>> belege() async =>
      {for (final b in await db.select(db.steuerbelege).get()) b.id: b};

  test('Lösen leert Nummer und Herkunft, jedes andere Feld bleibt', () async {
    final ausBuchung = await beleg(herkunft: belegherkunftBuchung, buchung: 7);
    final ausZahlung = await beleg(herkunft: belegherkunftZahlung, zahlung: 7);
    // Dieselbe Nummer auf der anderen Seite und andere Nummern bleiben.
    await beleg(herkunft: belegherkunftBuchung, buchung: 8);
    await beleg(herkunft: belegherkunftZahlung, zahlung: 8);
    await beleg();
    final vorher = await belege();

    expect(await loeseBelegeIn(db, buchungen: [7]), 1);
    final nachBuchung = {
      ...vorher,
      ausBuchung: vorher[ausBuchung]!
          .copyWith(herkunft: const Value(null), buchungId: const Value(null)),
    };
    expect(await belege(), nachBuchung);

    expect(await loeseBelegeIn(db, zahlungen: [7]), 1);
    expect(await belege(), {
      ...nachBuchung,
      ausZahlung: vorher[ausZahlung]!
          .copyWith(herkunft: const Value(null), zahlungId: const Value(null)),
    });

    expect(await loeseBelegeIn(db, buchungen: [7], zahlungen: [7]), 0);
  });

  test('nennt ein Beleg beide Quellen, geht die Herkunft erst mit der letzten', () async {
    final id = await beleg(herkunft: belegherkunftBuchung, buchung: 7, zahlung: 9);
    final vorher = (await belege())[id]!;

    expect(await loeseBelegeIn(db, buchungen: [7]), 1);
    expect((await belege())[id], vorher.copyWith(buchungId: const Value(null)));
    expect(await loeseBelegeIn(db, zahlungen: [9]), 1);
    final geloest = vorher.copyWith(
        herkunft: const Value(null), buchungId: const Value(null), zahlungId: const Value(null));
    expect((await belege())[id], geloest);

    // In einem Zug zählt er nur einmal.
    final zweiter = await beleg(herkunft: belegherkunftZahlung, buchung: 7, zahlung: 9);
    expect(await loeseBelegeIn(db, buchungen: [7], zahlungen: [9]), 1);
    expect((await belege())[zweiter], geloest.copyWith(id: zweiter));
  });

  test('Löschen nimmt genau die Belege der genannten Quellen', () async {
    final ausBuchung = await beleg(herkunft: belegherkunftBuchung, buchung: 7);
    await beleg(herkunft: belegherkunftZahlung, zahlung: 7);
    final andere = await beleg(herkunft: belegherkunftBuchung, buchung: 8);
    final vonHand = await beleg();
    final vorher = await belege();

    expect(await loescheBelegeZuIn(db, buchungen: [7]), 1);
    expect(await belege(), {...vorher}..remove(ausBuchung));
    expect(await loescheBelegeZuIn(db, zahlungen: [7]), 1);
    expect(await belege(), {andere: vorher[andere]!, vonHand: vorher[vonHand]!});
  });

  test('ein Beleg aus der Nebenkostenabrechnung behält beide Male Herkunft und Inhalt', () async {
    for (final vorgang in [loeseBelegeIn, loescheBelegeZuIn]) {
      final id = await beleg(herkunft: 'nebenkosten', buchung: 7, zahlung: 9);
      final vorher = (await belege())[id]!;

      expect(await vorgang(db, buchungen: [7], zahlungen: [9]), 1);
      expect((await belege())[id],
          vorher.copyWith(buchungId: const Value(null), zahlungId: const Value(null)));
    }
  });

  test('ohne Herkunft oder mit unbekannter zählt der Verweis; Unbekanntes bleibt stehen',
      () async {
    final leer = await beleg(buchung: 7);
    final unbekannt = await beleg(herkunft: 'anderes', buchung: 7);

    expect(await loeseBelegeIn(db, buchungen: [7]), 2);
    final nachher = await belege();
    expect((nachher[leer]!.herkunft, nachher[leer]!.buchungId), (null, null));
    expect((nachher[unbekannt]!.herkunft, nachher[unbekannt]!.buchungId), ('anderes', null));

    await beleg(buchung: 7);
    expect(await loescheBelegeZuIn(db, buchungen: [7]), 1);
    expect(await belege(), nachher);
  });

  test('leere Listen tun nichts', () async {
    await beleg(herkunft: belegherkunftBuchung, buchung: 7);
    await beleg();
    final vorher = await belege();

    expect(await loeseBelegeIn(db), 0);
    expect(await loescheBelegeZuIn(db), 0);
    expect(await loescheBelegeZuIn(db, buchungen: const [], zahlungen: const []), 0);
    expect(await belege(), vorher);
  });

  test('mehrere Belege zur selben Quelle gehen alle mit', () async {
    for (var i = 0; i < 3; i++) {
      await beleg(herkunft: belegherkunftBuchung, buchung: 7);
      await beleg(herkunft: belegherkunftZahlung, zahlung: 9);
    }

    expect(await loeseBelegeIn(db, buchungen: [7, 7]), 3);
    expect((await belege()).values.where((b) => b.buchungId != null), isEmpty);
    expect(await loescheBelegeZuIn(db, zahlungen: [9, 9]), 3);
    expect(await belege(), hasLength(3));
  });

  test('mehr als 500 Nummern: jede zählt, keine Anweisung trägt mehr als 500', () async {
    final nummern = [for (var i = 1; i <= 1201; i++) i];
    Future<void> anlegen() => db.batch((b) => b.insertAll(db.steuerbelege, [
          for (final i in [...nummern, 1202])
            SteuerbelegeCompanion.insert(
              datum: DateTime.utc(2027, 1, 4),
              beschreibung: 'Reinigung',
              steuerkategorie: 'Haushaltshilfe',
              betrag: 85,
              herkunft: const Value(belegherkunftZahlung),
              zahlungId: Value(i),
            ),
        ]));

    await anlegen();
    werte.groesste = 0;
    expect(await loeseBelegeIn(db, zahlungen: nummern), 1201);
    expect(werte.groesste, 500);
    expect((await belege()).values.map((b) => b.zahlungId).nonNulls, [1202]);

    await db.delete(db.steuerbelege).go();
    await anlegen();
    werte.groesste = 0;
    expect(await loescheBelegeZuIn(db, zahlungen: nummern), 1201);
    expect(werte.groesste, 500);
    expect((await belege()).values.map((b) => b.zahlungId), [1202]);
  });

  test('die Liste der Belege liefert nach dem Lösen und nach dem Löschen neu', () async {
    await beleg(herkunft: belegherkunftBuchung, buchung: 7);
    await beleg(herkunft: belegherkunftBuchung, buchung: 8);
    final strom = SteuerRepository(db)
        .beobachteBelege()
        .map((liste) => [for (final b in liste) b.buchungId]);
    final erwartet = expectLater(strom, emitsInOrder([
      [8, 7],
      [8, null],
      [null],
    ]));
    await pumpEventQueue();
    await loeseBelegeIn(db, buchungen: [7]);
    await pumpEventQueue();
    await loescheBelegeZuIn(db, buchungen: [8]);
    await erwartet;
  });

  test('beide gehören zur Transaktion des Aufrufers', () async {
    await beleg(herkunft: belegherkunftBuchung, buchung: 7);
    await beleg(herkunft: belegherkunftZahlung, zahlung: 9);
    final vorher = await belege();

    await expectLater(
      db.transaction(() async {
        await loeseBelegeIn(db, buchungen: [7]);
        await loescheBelegeZuIn(db, zahlungen: [9]);
        throw StateError('gestört');
      }),
      throwsStateError,
    );
    expect(await belege(), vorher);
  });
}
