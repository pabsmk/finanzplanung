import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/seed/stichworte.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late KontoimportRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = KontoimportRepository(db);
  });
  tearDown(() => db.close());

  Future<List<String>> stichworte() async =>
      [for (final s in await repo.beobachteStichworte().first) s.stichwort];

  Future<List<int>> positionen() async =>
      [for (final s in await repo.beobachteStichworte().first) s.position];

  ImportzeilenCompanion zeile(int tag, String text, double betrag) =>
      ImportzeilenCompanion.insert(
        buchungstag: DateTime.utc(2026, 12, tag),
        verwendungszweck: text,
        betrag: betrag,
      );

  Future<void> kreditAnlegen(String name) => db.into(db.kredite).insert(KrediteCompanion.insert(
        name: name,
        kreditsumme: 18000,
        zinssatz: 0.049,
        laufzeitMonate: 60,
        ersteRate: DateTime.utc(2024, 4, 15),
      ));

  test('eine neue Datenbank startet mit den Stichwörtern der Finanzmappe', () async {
    final liste = await repo.beobachteStichworte().first;

    expect(liste, hasLength(20));
    expect(
      [for (final s in liste) (s.stichwort, s.kategorie, s.ziel)],
      [for (final s in stichwortliste) (s.stichwort, s.kategorie, s.ziel)],
    );
    expect([for (final s in liste) s.position], [for (var i = 1; i <= 20; i++) i]);
    // Das Leerzeichen am Ende gehört zum Stichwort: „Rate “ trifft „Ratenkauf“ nicht.
    expect(liste.map((s) => s.stichwort), contains('Rate '));
    // Die Beispiel-Anbieter der Mappe gehören nicht zur Startliste.
    expect(liste.map((s) => s.stichwort), isNot(contains('StreamFlix')));
    expect(await repo.beobachteImport().first, isEmpty);
  });

  test('ein neues Stichwort kommt ans Ende oder an die gewünschte Position', () async {
    await repo.stichwortSpeichern(
      stichwort: 'Bäcker',
      kategorie: 'Lebensmittel',
      ziel: 'Haushaltsbuch',
    );
    expect((await stichworte()).last, 'Bäcker');

    await repo.stichwortSpeichern(
      stichwort: 'PayPal',
      kategorie: 'Freizeit & Urlaub',
      ziel: 'Haushaltsbuch',
      position: 1,
    );
    final liste = await stichworte();
    expect(liste.take(2), ['PayPal', 'Gehalt']);
    expect(liste, hasLength(22));
    // Die Positionen bleiben lückenlos.
    expect(await positionen(), [for (var i = 1; i <= 22; i++) i]);
  });

  test('ändern behält die Position, verschieben und löschen nummerieren neu', () async {
    var liste = await repo.beobachteStichworte().first;
    final rewe = liste.firstWhere((s) => s.stichwort == 'REWE');
    final stelle = rewe.position;

    await repo.stichwortSpeichern(
      id: rewe.id,
      stichwort: 'REWE Markt',
      kategorie: 'Lebensmittel',
      ziel: 'Haushaltsbuch',
    );
    liste = await repo.beobachteStichworte().first;
    expect(liste.firstWhere((s) => s.id == rewe.id).position, stelle);
    expect(liste.firstWhere((s) => s.id == rewe.id).stichwort, 'REWE Markt');

    // Ganz nach vorn; eine zu große Position landet am Ende.
    await repo.stichwortSpeichern(
      id: rewe.id,
      stichwort: 'REWE Markt',
      kategorie: 'Lebensmittel',
      ziel: 'Haushaltsbuch',
      position: 1,
    );
    expect((await stichworte()).first, 'REWE Markt');
    await repo.stichwortSpeichern(
      id: rewe.id,
      stichwort: 'REWE Markt',
      kategorie: 'Lebensmittel',
      ziel: 'Haushaltsbuch',
      position: 99,
    );
    expect((await stichworte()).last, 'REWE Markt');
    expect(await positionen(), [for (var i = 1; i <= 20; i++) i]);

    await repo.stichwortLoeschen(liste.first.id);
    expect(await stichworte(), hasLength(19));
    expect(await positionen(), [for (var i = 1; i <= 19; i++) i]);
  });

  test('die Startliste hat keinen Vertrag und keinen Kredit gemerkt', () async {
    final liste = await repo.beobachteStichworte().first;
    expect(liste, isNotEmpty);
    expect([for (final s in liste) (s.zahlungsart, s.zuordnung)], everyElement((null, null)));

    await db.delete(db.stichworte).go();
    await repo.standardlisteAnlegen();
    final neu = await repo.beobachteStichworte().first;
    expect([for (final s in neu) (s.zahlungsart, s.zuordnung)], everyElement((null, null)));
  });

  test('ein Stichwort merkt sich einen Vertrag; eine Änderung ohne ihn leert beide Spalten',
      () async {
    await repo.stichwortSpeichern(
      stichwort: 'Stadtwerke Muster',
      kategorie: 'Energie',
      ziel: 'Zahlungen',
      zahlungsart: zahlungsartVertrag,
      zuordnung: 'Strom',
    );
    var s = (await repo.beobachteStichworte().first).last;
    expect((s.stichwort, s.zahlungsart, s.zuordnung),
        ('Stadtwerke Muster', zahlungsartVertrag, 'Strom'));

    await repo.stichwortSpeichern(
      id: s.id,
      stichwort: 'Stadtwerke Muster',
      kategorie: 'Energie',
      ziel: 'Zahlungen',
      zahlungsart: zahlungsartKreditrate,
      zuordnung: 'Autokredit',
    );
    s = (await repo.beobachteStichworte().first).last;
    expect((s.zahlungsart, s.zuordnung), (zahlungsartKreditrate, 'Autokredit'));

    await repo.stichwortSpeichern(
      id: s.id,
      stichwort: 'Stadtwerke Muster',
      kategorie: 'Energie',
      ziel: 'Haushaltsbuch',
    );
    s = (await repo.beobachteStichworte().first).last;
    expect((s.ziel, s.zahlungsart, s.zuordnung), ('Haushaltsbuch', null, null));
  });

  test('stichwoerterAuf zählt nach Art: Vertrag „X“ und Kredit „X“ getrennt', () async {
    Future<void> anlegen(String text, String? zahlungsart, String? zuordnung) =>
        db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: 99,
              stichwort: text,
              kategorie: 'Energie',
              ziel: const Value('Zahlungen'),
              zahlungsart: Value(zahlungsart),
              zuordnung: Value(zuordnung),
            ));
    await anlegen('Eins', zahlungsartVertrag, 'X');
    await anlegen('Zwei', zahlungsartVertrag, 'X');
    await anlegen('Drei', zahlungsartKreditrate, 'X');
    await anlegen('Vier', null, 'X');
    await anlegen('Fünf', zahlungsartSondertilgung, 'X');
    await anlegen('Sechs', zahlungsartVertrag, 'Y');

    expect(await repo.stichwoerterAuf(kredit: false, name: 'X'), 2);
    expect(await repo.stichwoerterAuf(kredit: true, name: 'X'), 1);
    expect(await repo.stichwoerterAuf(kredit: false, name: 'Y'), 1);
    expect(await repo.stichwoerterAuf(kredit: true, name: 'Y'), 0);
    expect(await repo.stichwoerterAuf(kredit: false, name: 'Z'), 0);
  });

  test('die Standardliste lässt sich in eine leere Liste laden', () async {
    await db.delete(db.stichworte).go();
    expect(await stichworte(), isEmpty);

    await repo.standardlisteAnlegen();

    expect(await stichworte(), [for (final s in stichwortliste) s.stichwort]);
    expect(await positionen(), [for (var i = 1; i <= 20; i++) i]);
  });

  test('einlesen, Zeile ändern, Zeile löschen und Liste leeren', () async {
    await repo.einlesen([
      zeile(8, 'Musterbank Rate Autokredit', -338.86),
      zeile(1, 'Miete Dezember', -1150),
      zeile(1, 'LOHN/GEHALT Muster GmbH', 3250),
    ]);
    var liste = await repo.beobachteImport().first;
    // Die älteste Buchung zuerst, am selben Tag in der Reihenfolge der Datei.
    expect(
      [for (final z in liste) z.verwendungszweck],
      ['Miete Dezember', 'LOHN/GEHALT Muster GmbH', 'Musterbank Rate Autokredit'],
    );
    expect(liste.first.betrag, -1150);
    expect(
      (liste.first.kategorieManuell, liste.first.zielManuell, liste.first.zuordnung),
      ('', '', ''),
    );

    await repo.zeileAendern(
      liste.last.id,
      const ImportzeilenCompanion(
        kategorieManuell: Value('Kreditraten'),
        zielManuell: Value('Zahlungen'),
        zahlungsart: Value(zahlungsartSondertilgung),
        zuordnung: Value('Autokredit'),
      ),
    );
    liste = await repo.beobachteImport().first;
    expect(
      (liste.last.kategorieManuell, liste.last.zielManuell, liste.last.zahlungsart),
      ('Kreditraten', 'Zahlungen', zahlungsartSondertilgung),
    );
    // Datum, Text und Betrag der Bank bleiben, wie sie waren.
    expect(
      (liste.last.verwendungszweck, liste.last.betrag),
      ('Musterbank Rate Autokredit', -338.86),
    );

    await repo.zeileLoeschen(liste.first.id);
    expect(await repo.beobachteImport().first, hasLength(2));

    await repo.listeLeeren();
    expect(await repo.beobachteImport().first, isEmpty);
  });

  test('übernehmen schreibt Buchungen und Zahlungen und nimmt die Zeilen aus der Liste',
      () async {
    await kreditAnlegen('Autokredit');
    await repo.einlesen([
      zeile(2, 'REWE SAGT DANKE 4711', -84.37),
      zeile(8, 'Musterbank Rate Autokredit', -338.86),
      zeile(7, 'PayPal *Spielwaren Online', -49.99),
    ]);
    final liste = await repo.beobachteImport().first;
    final rewe = liste.firstWhere((z) => z.verwendungszweck.startsWith('REWE'));
    final rate = liste.firstWhere((z) => z.verwendungszweck.contains('Rate'));

    await repo.uebernehmen([
      (
        importId: rewe.id,
        zahlung: null,
        buchung: BuchungenCompanion.insert(
          datum: rewe.buchungstag,
          beschreibung: rewe.verwendungszweck,
          kategorie: 'Lebensmittel',
          typ: buchungstypAusgabe,
          betrag: 84.37,
        ),
      ),
      (
        importId: rate.id,
        buchung: null,
        zahlung: ZahlungenCompanion.insert(
          datum: rate.buchungstag,
          zahlungsart: zahlungsartKreditrate,
          zuordnung: 'Autokredit',
          betrag: 338.86,
          notiz: Value(rate.verwendungszweck),
        ),
      ),
    ]);

    final buchung = await db.select(db.buchungen).getSingle();
    expect(
      (buchung.datum, buchung.beschreibung, buchung.kategorie, buchung.typ, buchung.betrag),
      (
        DateTime.utc(2026, 12, 2),
        'REWE SAGT DANKE 4711',
        'Lebensmittel',
        buchungstypAusgabe,
        84.37,
      ),
    );
    final zahlung = await db.select(db.zahlungen).getSingle();
    expect(
      (zahlung.datum, zahlung.zahlungsart, zahlung.zuordnung, zahlung.betrag, zahlung.notiz),
      (
        DateTime.utc(2026, 12, 8),
        zahlungsartKreditrate,
        'Autokredit',
        338.86,
        'Musterbank Rate Autokredit',
      ),
    );
    // Was nicht übernommen wurde, bleibt in der Importliste.
    expect(
      [for (final z in await repo.beobachteImport().first) z.verwendungszweck],
      ['PayPal *Spielwaren Online'],
    );
  });

  test('schlägt eine Übernahme fehl, bleibt alles, wie es war', () async {
    await repo.einlesen([zeile(2, 'REWE', -84.37), zeile(3, 'ARAL', -61.2)]);
    final liste = await repo.beobachteImport().first;
    BuchungenCompanion buchung(ImportZeile z) => BuchungenCompanion.insert(
          datum: z.buchungstag,
          beschreibung: z.verwendungszweck,
          kategorie: 'Lebensmittel',
          typ: buchungstypAusgabe,
          betrag: z.betrag.abs(),
        );

    await expectLater(
      repo.uebernehmen([
        (importId: liste[0].id, buchung: buchung(liste[0]), zahlung: null),
        // Eine Buchung mit vergebenem Schlüssel lässt sich nicht einfügen.
        (
          importId: liste[1].id,
          buchung: buchung(liste[1]).copyWith(id: const Value(1)),
          zahlung: null,
        ),
      ]),
      throwsA(anything),
    );

    expect(await db.select(db.buchungen).get(), isEmpty);
    expect(await repo.beobachteImport().first, hasLength(2));
  });

  test('übernehmen lehnt eine Zahlung ohne Vertrag oder Kredit ab und lässt alles, wie es war',
      () async {
    await kreditAnlegen('Autokredit');
    await db.into(db.vertraege).insert(VertraegeCompanion.insert(
          name: 'Strom',
          kategorie: 'Energie',
          betrag: 95,
          intervall: 'monatlich',
        ));
    await repo.einlesen([
      zeile(2, 'REWE', -84.37),
      zeile(8, 'Rate', -338.86),
      zeile(9, 'Abschlag', -95),
    ]);
    final liste = await repo.beobachteImport().first;
    Uebernahme zahlung(ImportZeile z, String zahlungsart, String zuordnung) => (
          importId: z.id,
          buchung: null,
          zahlung: ZahlungenCompanion.insert(
            datum: z.buchungstag,
            zahlungsart: zahlungsart,
            zuordnung: zuordnung,
            betrag: z.betrag.abs(),
          ),
        );
    final Uebernahme buchung = (
      importId: liste[0].id,
      zahlung: null,
      buchung: BuchungenCompanion.insert(
        datum: liste[0].buchungstag,
        beschreibung: liste[0].verwendungszweck,
        kategorie: 'Lebensmittel',
        typ: buchungstypAusgabe,
        betrag: 84.37,
      ),
    );

    // Den Namen trägt jeweils nur das andere: ein Kredit, kein Vertrag – und umgekehrt.
    final ohneZiel = {
      zahlung(liste[1], zahlungsartKreditrate, 'Küche'): 'Den Kredit „Küche“ gibt es nicht mehr.',
      zahlung(liste[1], zahlungsartSondertilgung, 'Strom'):
          'Den Kredit „Strom“ gibt es nicht mehr.',
      zahlung(liste[2], zahlungsartVertrag, 'Autokredit'):
          'Den Vertrag „Autokredit“ gibt es nicht mehr.',
    };
    for (final MapEntry(key: verwaist, value: meldung) in ohneZiel.entries) {
      await expectLater(
        repo.uebernehmen([
          buchung,
          zahlung(liste[2], zahlungsartVertrag, 'Strom'),
          verwaist,
        ]),
        throwsA(isA<ZahlungszielFehlt>().having((f) => '$f', 'Text', meldung)),
      );
      // Auch was davor stand und für sich in Ordnung war, ist nicht gebucht.
      expect(await db.select(db.buchungen).get(), isEmpty);
      expect(await db.select(db.zahlungen).get(), isEmpty);
      expect(await repo.beobachteImport().first, hasLength(3));
    }

    // Mit Zielen, die es gibt, geht dieselbe Übernahme durch.
    await repo.uebernehmen([
      buchung,
      zahlung(liste[1], zahlungsartSondertilgung, 'Autokredit'),
      zahlung(liste[2], zahlungsartVertrag, 'Strom'),
    ]);
    expect(
      {for (final z in await db.select(db.zahlungen).get()) z.zahlungsart: z.zuordnung},
      {zahlungsartSondertilgung: 'Autokredit', zahlungsartVertrag: 'Strom'},
    );
    expect(await repo.beobachteImport().first, isEmpty);
  });

  test('steht eine Zeile nicht mehr in der Importliste, wird nichts übernommen', () async {
    await repo.einlesen([zeile(2, 'REWE', -84.37), zeile(3, 'ARAL', -61.2)]);
    final liste = await repo.beobachteImport().first;
    Uebernahme uebernahme(ImportZeile z) => (
          importId: z.id,
          zahlung: null,
          buchung: BuchungenCompanion.insert(
            datum: z.buchungstag,
            beschreibung: z.verwendungszweck,
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: z.betrag.abs(),
          ),
        );
    await repo.uebernehmen([uebernahme(liste[0])]);
    expect(await db.select(db.buchungen).get(), hasLength(1));

    // Ein zweites Übernehmen derselben Zeile – etwa aus einem veralteten Dialog.
    await expectLater(
      repo.uebernehmen([uebernahme(liste[1]), uebernahme(liste[0])]),
      throwsA(isA<ImportzeileFehlt>()
          .having((f) => f.importId, 'importId', liste[0].id)
          .having((f) => '$f', 'Text', 'Die Buchung steht nicht mehr in der Importliste.')),
    );
    // Alles oder nichts: Auch die Zeile davor ist weder gebucht noch entfernt.
    expect(await db.select(db.buchungen).get(), hasLength(1));
    expect([for (final z in await repo.beobachteImport().first) z.id], [liste[1].id]);

    // Eine Zahlung auf eine verschwundene Zeile wird ebenso wenig gebucht.
    await kreditAnlegen('Autokredit');
    await expectLater(
      repo.uebernehmen([
        (
          importId: liste[0].id,
          buchung: null,
          zahlung: ZahlungenCompanion.insert(
            datum: liste[0].buchungstag,
            zahlungsart: zahlungsartKreditrate,
            zuordnung: 'Autokredit',
            betrag: 84.37,
          ),
        ),
      ]),
      throwsA(isA<ImportzeileFehlt>()),
    );
    expect(await db.select(db.zahlungen).get(), isEmpty);
  });

  test('eine Datenbank der Version 12 bekommt Tabellen und Stichwörter und behält ihre Daten',
      () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v12.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 3),
          beschreibung: 'Miete November',
          kategorie: 'Wohnen',
          typ: buchungstypAusgabe,
          betrag: 1150,
        ));
    await alt.customStatement('DROP TABLE stichworte');
    await alt.customStatement('DROP TABLE importzeilen');
    await alt.customStatement('PRAGMA user_version = 12');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = KontoimportRepository(neu);
    final liste = await neuesRepo.beobachteStichworte().first;
    expect(liste, hasLength(20));
    expect((liste.first.stichwort, liste.first.position), ('Gehalt', 1));
    expect(await neuesRepo.beobachteImport().first, isEmpty);
    // Die vorhandenen Daten bleiben, die Versicherungen der Version 12 auch.
    expect((await neu.select(neu.buchungen).getSingle()).beschreibung, 'Miete November');
    expect(await neu.select(neu.versicherungen).get(), hasLength(14));
  });
}
