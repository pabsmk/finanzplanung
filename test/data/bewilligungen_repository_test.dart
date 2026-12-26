import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/bewilligungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late BewilligungenRepository repo;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);
  final stichtag = tag(2027, 3, 15);
  const wohngeld = Bewilligungsart.wohngeld;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 3, 15, 8));
    repo = BewilligungenRepository(db);
  });
  tearDown(() => db.close());

  Future<List<BewilligungZeile>> zeilen() => db.select(db.bewilligungen).get();
  Future<int> einnahme([String name = 'Wohngeld']) =>
      db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
            bezeichnung: name,
            kategorie: 'Kindergeld & Zuschüsse',
            betrag: 180,
            intervall: 'monatlich',
          ));
  Future<int> roh(BewilligungenCompanion daten) => db.into(db.bewilligungen).insert(daten);

  test('anlegen und ändern: die Nummer bleibt, geleerte Felder sind NULL', () async {
    final e = await einnahme();
    final id = await repo.speichern(
      art: wohngeld,
      von: DateTime(2027, 1, 1, 14, 30),
      bis: tag(2027, 12, 31),
      betragMonat: 180.005,
      beantragtAm: tag(2026, 11, 5),
      bescheidVom: tag(2026, 12, 1),
      einnahmeId: e,
      notiz: '  Wohngeldstelle, Zimmer 12 ',
      stichtag: stichtag,
    );
    expect((await zeilen()).single, BewilligungZeile(
      id: id,
      art: 'wohngeld',
      von: tag(2027, 1, 1),
      bis: tag(2027, 12, 31),
      betragMonat: 180.01,
      beantragtAm: tag(2026, 11, 5),
      bescheidVom: tag(2026, 12, 1),
      einnahmeId: e,
      notiz: 'Wohngeldstelle, Zimmer 12',
    ));

    expect(
      await repo.speichern(
        id: id,
        art: Bewilligungsart.grundsicherungAlter,
        beantragtAm: tag(2027, 1, 5),
        stichtag: stichtag,
      ),
      id,
    );
    expect((await zeilen()).single, BewilligungZeile(
      id: id,
      art: 'grundsicherung_alter',
      beantragtAm: tag(2027, 1, 5),
      notiz: '',
    ));
  });

  group('jede Prüfung wirft und schreibt nichts', () {
    Future<void> scheitert(Future<int> Function({int? id}) speichern, String text) async {
      final id = await repo.speichern(
          art: wohngeld, beantragtAm: tag(2027, 1, 5), notiz: 'alt', stichtag: stichtag);
      final vorher = await zeilen();
      for (final nummer in [null, id]) {
        await expectLater(
          speichern(id: nummer),
          throwsA(isA<BewilligungUngueltig>()
              .having((f) => f.grund, 'grund', text)
              .having((f) => '$f', 'Text', text)),
        );
      }
      expect(await zeilen(), vorher);
    }

    test('nichts eingetragen', () => scheitert(
          ({id}) => repo.speichern(
              id: id, art: wohngeld, betragMonat: 100, notiz: 'neu', stichtag: stichtag),
          'Trag Antrag, Bescheid oder Zeitraum ein',
        ));
    test('nur der Beginn', () => scheitert(
          ({id}) => repo.speichern(
              id: id, art: wohngeld, von: tag(2027, 1, 1), stichtag: stichtag),
          'Trag beide Tage ein oder lass beide leer',
        ));
    test('nur das Ende, trotz Bescheid', () => scheitert(
          ({id}) => repo.speichern(
              id: id,
              art: wohngeld,
              bis: tag(2027, 1, 1),
              bescheidVom: tag(2027, 1, 1),
              stichtag: stichtag),
          'Trag beide Tage ein oder lass beide leer',
        ));
    test('Ende vor Beginn', () => scheitert(
          ({id}) => repo.speichern(
              id: id,
              art: wohngeld,
              von: tag(2027, 1, 2),
              bis: tag(2027, 1, 1),
              stichtag: stichtag),
          'Das Ende liegt vor dem Beginn',
        ));
    test('Antrag in der Zukunft', () => scheitert(
          ({id}) => repo.speichern(
              id: id, art: wohngeld, beantragtAm: tag(2027, 3, 16), stichtag: stichtag),
          'Das Datum liegt in der Zukunft',
        ));
    test('Bescheid in der Zukunft', () => scheitert(
          ({id}) => repo.speichern(
              id: id, art: wohngeld, bescheidVom: tag(2027, 3, 16), stichtag: stichtag),
          'Das Datum liegt in der Zukunft',
        ));
    test('negativer Betrag', () => scheitert(
          ({id}) => repo.speichern(
              id: id,
              art: wohngeld,
              beantragtAm: stichtag,
              betragMonat: -0.01,
              stichtag: stichtag),
          'Der Betrag darf nicht negativ sein',
        ));
    for (final betrag in [1e15, double.infinity, double.nan]) {
      test('zu großer Betrag: $betrag', () => scheitert(
            ({id}) => repo.speichern(
                id: id,
                art: wohngeld,
                beantragtAm: stichtag,
                betragMonat: betrag,
                stichtag: stichtag),
            'Die Zahl ist zu groß',
          ));
    }
  });

  test('erlaubt: heute, ein einziger Tag, 0 €, ein Betrag ohne Zeitraum', () async {
    await repo.speichern(
        art: wohngeld, beantragtAm: stichtag, bescheidVom: stichtag, stichtag: stichtag);
    await repo.speichern(
        art: wohngeld,
        von: tag(2027, 7, 1),
        bis: tag(2027, 7, 1),
        betragMonat: 0,
        stichtag: stichtag);
    await repo.speichern(
        art: wohngeld, bescheidVom: stichtag, betragMonat: 90, stichtag: stichtag);
    expect([for (final z in await zeilen()) z.betragMonat], [null, 0, 90]);
  });

  test('eine Bewilligung, die es nicht mehr gibt', () async {
    await expectLater(
      repo.speichern(id: 7, art: wohngeld, beantragtAm: stichtag, stichtag: stichtag),
      throwsA(isA<BewilligungFehlt>()
          .having((f) => '$f', 'Text', 'Die Bewilligung gibt es nicht mehr.')),
    );
    expect(await zeilen(), isEmpty);
    await repo.loeschen(7);
  });

  group('Prüfen und Schreiben sind ein Vorgang', () {
    Future<int> speichern({int? id, required String notiz}) => repo.speichern(
        id: id, art: wohngeld, beantragtAm: stichtag, notiz: notiz, stichtag: stichtag);

    test('gleichzeitig ändern, löschen und ändern: das Letzte findet nichts mehr', () async {
      final id = await speichern(notiz: 'alt');
      await expectLater(
        Future.wait([
          speichern(id: id, notiz: 'eins'),
          repo.loeschen(id),
          speichern(id: id, notiz: 'zwei'),
        ]),
        throwsA(isA<BewilligungFehlt>()),
      );
      expect(await zeilen(), isEmpty);
    });

    test('gelöscht während der Prüfung: das Löschen wartet das Schreiben ab', () async {
      final id = await speichern(notiz: 'alt');
      final fertig = speichern(id: id, notiz: 'neu');
      final geloescht = repo.loeschen(id);
      expect(await fertig, id);
      await geloescht;
      expect(await zeilen(), isEmpty);
    });

    for (final vorgang in ['INSERT', 'UPDATE']) {
      test('scheitert $vorgang, bleibt der Bestand, und danach geht es wieder', () async {
        final id = await speichern(notiz: 'alt');
        final vorher = await zeilen();
        final nummer = vorgang == 'UPDATE' ? id : null;
        await db.customStatement('CREATE TRIGGER sperre BEFORE $vorgang ON bewilligungen '
            "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
        await expectLater(speichern(id: nummer, notiz: 'neu'),
            throwsA(predicate((f) => '$f'.contains('gesperrt'))));
        expect(await zeilen(), vorher);
        await db.customStatement('DROP TRIGGER sperre');
        await speichern(id: nummer, notiz: 'neu');
        expect([for (final z in await zeilen()) z.notiz], contains('neu'));
      });
    }
  });

  test('eine unbekannte Leistung lässt sich nur löschen', () async {
    final id = await roh(BewilligungenCompanion.insert(art: 'bafoeg', notiz: const Value('alt')));
    await expectLater(
      repo.speichern(id: id, art: wohngeld, beantragtAm: stichtag, stichtag: stichtag),
      throwsA(isA<UnbekannteLeistung>().having((f) => '$f', 'Text',
          'Diese Leistung kennt die App nicht. Die Bewilligung lässt sich nur löschen.')),
    );
    final z = (await zeilen()).single;
    expect((z.art, z.notiz), ('bafoeg', 'alt'));
    await repo.loeschen(id);
    expect(await zeilen(), isEmpty);
  });

  test('Löschen lässt Einnahme, Haken und andere Bewilligungen stehen', () async {
    final e = await einnahme();
    Future<int> lege() => repo.speichern(
        art: wohngeld,
        von: tag(2027, 1, 1),
        bis: tag(2027, 6, 30),
        einnahmeId: e,
        stichtag: stichtag);
    final id = await lege();
    final andere = await lege();
    await ErledigteTermineRepository(db).abhaken(
      schluessel: (art: Terminart.weiterantrag, kennung: '$id', anlass: '2027-06-30'),
      erledigtAm: stichtag,
      bezeichnung: 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027',
      bereich: 'Zuschüsse',
    );
    await repo.loeschen(id);
    expect([for (final z in await zeilen()) z.id], [andere]);
    expect(await db.select(db.einnahmen).get(), hasLength(1));
    expect(await db.select(db.erledigteTermine).get(), hasLength(1));
  });

  group('Einnahme', () {
    const text = 'Die gewählte Einnahme gibt es nicht mehr. '
        'Wähle eine andere oder „Keine Einnahme“.';
    final fehlt = throwsA(isA<EinnahmeFehlt>().having((f) => '$f', 'Text', text));

    Future<int> speichern({int? id, int? einnahmeId, DateTime? bis}) => repo.speichern(
          id: id,
          art: wohngeld,
          von: tag(2027, 1, 1),
          bis: bis ?? tag(2027, 6, 30),
          einnahmeId: einnahmeId,
          stichtag: stichtag,
        );

    test('neu gewählt muss es sie geben', () async {
      await expectLater(speichern(einnahmeId: 9), fehlt);
      expect(await zeilen(), isEmpty);

      final e = await einnahme();
      final id = await speichern(einnahmeId: e);
      await expectLater(
          speichern(id: id, einnahmeId: e + 1, bis: tag(2027, 12, 31)), fehlt);
      final z = (await zeilen()).single;
      expect((z.einnahmeId, z.bis), (e, tag(2027, 6, 30)));
    });

    test('ein unveränderter Verweis ins Leere bleibt, bis er gelöst wird', () async {
      final id = await roh(BewilligungenCompanion.insert(
        art: 'wohngeld',
        von: Value(tag(2027, 1, 1)),
        bis: Value(tag(2027, 6, 30)),
        einnahmeId: const Value(9),
      ));
      await speichern(id: id, einnahmeId: 9, bis: tag(2027, 12, 31));
      var z = (await zeilen()).single;
      expect((z.einnahmeId, z.bis), (9, tag(2027, 12, 31)));

      await speichern(id: id);
      z = (await zeilen()).single;
      expect(z.einnahmeId, isNull);
      // Einmal gelöst, ist er wieder eine neue Wahl.
      await expectLater(speichern(id: id, einnahmeId: 9), fehlt);
    });
  });

  test('der Strom meldet Änderungen, nach Nummer', () async {
    final staende = <List<(int, String)>>[];
    final abo = repo.beobachte().listen(
          (alle) => staende.add([for (final x in alle) (x.id, x.artText)]),
        );
    addTearDown(abo.cancel);
    Future<void> bis(int anzahl) async {
      for (var i = 0; i < 200 && (staende.isEmpty || staende.last.length != anzahl); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(staende.last, hasLength(anzahl));
    }

    await bis(0);
    await roh(BewilligungenCompanion.insert(id: const Value(5), art: 'bafoeg'));
    await repo.speichern(art: wohngeld, beantragtAm: stichtag, stichtag: stichtag);
    await bis(2);
    expect(staende.last, [(5, 'bafoeg'), (6, 'wohngeld')]);
    await repo.loeschen(5);
    await bis(1);
  });

  test('auch halbe Zeiträume und beschädigte Beträge lassen sich lesen', () async {
    await roh(BewilligungenCompanion.insert(
      art: 'kinderzuschlag',
      von: Value(tag(2027, 1, 1)),
      betragMonat: const Value(-5),
      notiz: const Value('Notiz'),
    ));
    final x = (await repo.beobachte().first).single;
    expect((x.art, x.von, x.bis), (Bewilligungsart.kinderzuschlag, tag(2027, 1, 1), null));
    expect((x.unvollstaendig, x.betragMonat, x.gueltigerBetrag), (true, -5, null));
    expect(x.notiz, 'Notiz');
  });
}
