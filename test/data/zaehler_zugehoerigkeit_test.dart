// Jeder Zähler gehört zu einer Wohnung.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/wohnungen_repository.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenbegriffe.dart';
import 'package:finanzplanung/domain/nebenkosten/wohnung.dart';
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';

void main() {
  late AppDatenbank db;
  late ZaehlerRepository repo;
  late int wohnung;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZaehlerRepository(db);
    wohnung = await ersteWohnung(db);
  });
  tearDown(() => db.close());

  ZaehlerCompanion daten(String name, {Value<int?> objektId = const Value.absent()}) =>
      ZaehlerCompanion.insert(name: name, medium: 'Strom', objektId: objektId);
  Future<List<ZaehlerZeile>> zaehler() => repo.beobachteZaehler().first;
  final ohneWohnung =
      throwsA(isA<ZaehlerOhneWohnung>().having((f) => '$f', 'Text', 'Die Wohnung fehlt.'));

  test('anlegen nur mit einer Wohnung, die es gibt', () async {
    await expectLater(repo.speichereZaehler(daten('Strom')), ohneWohnung);
    await expectLater(
        repo.speichereZaehler(daten('Strom', objektId: const Value(null))), ohneWohnung);
    await expectLater(repo.speichereZaehler(daten('Strom', objektId: const Value(99))),
        throwsA(isA<WohnungFehlt>()));
    expect(await zaehler(), isEmpty);
    await repo.speichereZaehler(daten('Strom', objektId: Value(wohnung)));
    expect((await zaehler()).single.objektId, wohnung);
  });

  test('eine inzwischen gelöschte Wohnung zählt nicht mehr', () async {
    final wohnungen = WohnungenRepository(db);
    final zweite = await wohnungen
        .anlegen(const Wohnungseingabe(name: 'Ferienhaus', nutzung: Wohnform.eigenheim));
    final id = await repo.speichereZaehler(daten('Strom', objektId: Value(wohnung)));
    await wohnungen.loeschen(zweite);
    await expectLater(repo.speichereZaehler(daten('Gas', objektId: Value(zweite))),
        throwsA(isA<WohnungFehlt>()));
    await expectLater(
        repo.speichereZaehler(ZaehlerCompanion(objektId: Value(zweite)), id: id),
        throwsA(isA<WohnungFehlt>()));
    await expectLater(
        repo.speichereZaehler(const ZaehlerCompanion(objektId: Value(null)), id: id),
        ohneWohnung);
    expect((await zaehler()).single.objektId, wohnung);
  });

  test('ein Zähler mit totem Verweis bleibt speicherbar', () async {
    final id = await repo.speichereZaehler(daten('Strom', objektId: Value(wohnung)));
    await db.customStatement('UPDATE zaehler SET objekt_id = 99');
    await repo.speichereZaehler(const ZaehlerCompanion(name: Value('Haushalt')), id: id);
    final z = (await zaehler()).single;
    expect((z.name, z.objektId), ('Haushalt', 99));
  });

  test('ein vergebener Name geht allen Prüfungen vor', () async {
    final id = await repo.speichereZaehler(daten('Strom', objektId: Value(wohnung)));
    for (final objektId in [const Value<int?>.absent(), const Value<int?>(99)]) {
      await expectLater(
        repo.speichereZaehler(daten('Strom', objektId: objektId)),
        throwsA(isA<ZaehlernameVergeben>().having((f) => f.zaehlerId, 'Zähler', id)),
      );
    }
  });

  group('gibt es noch gar keine Wohnung', () {
    setUp(() => db.delete(db.objekte).go());

    test('entsteht mit dem ersten Zähler genau eine', () async {
      await repo.speichereZaehler(daten('Strom'));
      final w = await db.select(db.objekte).getSingle();
      expect((w.name, w.hauptwohnung), ('Wohnung', true));
      expect((await zaehler()).single.objektId, w.id);
      await expectLater(repo.speichereZaehler(daten('Gas')), ohneWohnung);
      expect(await db.select(db.objekte).get(), hasLength(1));
    });

    test('auch wenn schon Zähler da sind; die bleiben, wie sie sind', () async {
      await db.into(db.zaehler).insert(daten('Alt', objektId: const Value(42)));
      await repo.speichereZaehler(daten('Strom', objektId: const Value(null)));
      final neu = await ersteWohnung(db);
      expect([for (final z in await zaehler()) (z.name, z.objektId)],
          [('Alt', 42), ('Strom', neu)]);
    });

    test('scheitert der Zähler, bleibt auch die Wohnung aus', () async {
      await db.customStatement('CREATE TRIGGER s BEFORE INSERT ON zaehler '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(repo.speichereZaehler(daten('Strom')),
          throwsA(predicate((e) => '$e'.contains('gestört'))));
      expect(await db.select(db.objekte).get(), isEmpty);
    });

    test('eine genannte Wohnung, die es nicht gibt, wird nicht ersetzt', () async {
      await expectLater(repo.speichereZaehler(daten('Strom', objektId: const Value(1))),
          throwsA(isA<WohnungFehlt>()));
      expect(await db.select(db.objekte).get(), isEmpty);
    });
  });

  test('mit dem Hauptzähler geht nur die Verbindung seiner Unterzähler', () async {
    final haupt = await repo.speichereZaehler(daten('Haus', objektId: Value(wohnung)));
    final anderer = await repo.speichereZaehler(daten('Gas', objektId: Value(wohnung)));
    for (final (name, an) in [('Garten', haupt), ('Keller', anderer)]) {
      await repo.speichereZaehler(daten(name, objektId: Value(wohnung)).copyWith(
        hauptzaehlerId: Value(an),
        unterzaehlerArt: const Value('abzug'),
      ));
    }
    await repo.loescheZaehler(haupt);
    expect(
      [for (final z in await zaehler()) (z.name, z.hauptzaehlerId, z.unterzaehlerArt)],
      [('Gas', null, null), ('Garten', null, null), ('Keller', anderer, 'abzug')],
    );
  });

  test('eine Abrechnung hält den Anteil fest; ungenannt bleibt er', () async {
    final id = await repo.speichereZaehler(daten('Strom', objektId: Value(wohnung)));
    Future<void> speichere({Value<double?> quote = const Value.absent(), int? abrechnung}) =>
        repo.speichereAbrechnung(
          zaehlerId: id,
          von: DateTime.utc(2025, 1, 1),
          bis: DateTime.utc(2025, 12, 31),
          anfangsstand: 0,
          endstand: 1,
          kosten: 1000,
          quote: quote,
          id: abrechnung,
        );
    Future<ZaehlerabrechnungZeile> zeile() async =>
        (await repo.beobachteAbrechnungen().first).single;
    await speichere();
    expect((await zeile()).quote, null);
    final a = (await zeile()).id;
    await speichere(quote: const Value(0.5), abrechnung: a);
    expect(((await zeile()).quote, (await zeile()).kosten), (0.5, 1000.0));
    await speichere(abrechnung: a);
    expect((await zeile()).quote, 0.5);
    await speichere(quote: const Value(null), abrechnung: a);
    expect((await zeile()).quote, null);
  });
}
