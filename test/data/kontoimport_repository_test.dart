import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/konten_repository.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/seed/stichworte.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/domain/kontoimport/wiedererkennung.dart';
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
    ], verarbeitetAm: DateTime.utc(2026, 12, 13));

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
      ], verarbeitetAm: DateTime.utc(2026, 12, 13)),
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
        ], verarbeitetAm: DateTime.utc(2026, 12, 13)),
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
    ], verarbeitetAm: DateTime.utc(2026, 12, 13));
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
    await repo.uebernehmen([uebernahme(liste[0])], verarbeitetAm: DateTime.utc(2026, 12, 13));
    expect(await db.select(db.buchungen).get(), hasLength(1));

    // Ein zweites Übernehmen derselben Zeile – etwa aus einem veralteten Dialog.
    await expectLater(
      repo.uebernehmen(
        [uebernahme(liste[1]), uebernahme(liste[0])],
        verarbeitetAm: DateTime.utc(2026, 12, 13),
      ),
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
      ], verarbeitetAm: DateTime.utc(2026, 12, 13)),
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

  group('Einlesevorgänge und Gedächtnis des Imports', () {
    final heute = DateTime.utc(2026, 12, 13);
    late int bestand;
    late int karte;

    setUp(() async {
      bestand = (await bestandskontoIdLesen(db))!;
      karte = await db.into(db.konten).insert(
            KontenCompanion.insert(name: 'Kreditkarte Muster', art: kontoartKreditkarte),
          );
    });

    ImportlaeufeCompanion lauf({String dateiname = 'auszug.csv', int kontoId = 0}) =>
        ImportlaeufeCompanion.insert(
          kontoId: kontoId,
          dateiname: Value(dateiname),
          eingelesenAm: DateTime.utc(2026, 12, 10),
          von: DateTime.utc(2026, 12, 1),
          bis: DateTime.utc(2026, 12, 9),
          gelesen: const Value(7),
          neu: const Value(2),
          uebersprungen: const Value(1),
          vorgemerkt: const Value(1),
          vorAnfang: const Value(2),
          nachSchluss: const Value(1),
          bekannt: const Value(2),
          bankstand: const Value(-412.5),
          bankstandAm: Value(DateTime.utc(2026, 12, 9)),
          importformat: const Value('{"v":1}'),
        );

    Umsatz umsatz(int tag, String text, double betrag) =>
        Umsatz(buchungstag: DateTime.utc(2026, 12, tag), text: text, betrag: betrag);

    Future<int> merke({
      required int kontoId,
      required String status,
      int? importlaufId,
      int? buchungId,
      int? zahlungId,
      String text = 'TANKSTELLE 0815',
    }) =>
        db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
              kontoId: kontoId,
              importlaufId: Value(importlaufId),
              buchungstag: DateTime.utc(2026, 12, 3),
              verwendungszweck: text,
              betrag: -58.2,
              status: status,
              buchungId: Value(buchungId),
              zahlungId: Value(zahlungId),
              verarbeitetAm: DateTime.utc(2026, 12, 4),
            ));

    Future<List<int>> verlaufIds() async =>
        [for (final v in await repo.beobachteVerlauf().first) v.id];

    Future<int> zeileMit(int tag, String text, double betrag, {int? kontoId, int? laufId}) =>
        db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: DateTime.utc(2026, 12, tag),
              verwendungszweck: text,
              betrag: betrag,
              kontoId: Value(kontoId),
              importlaufId: Value(laufId),
            ));

    test('dateiEinlesen speichert den Einlesevorgang und die Zeilen in Dateireihenfolge',
        () async {
      final id = await repo.dateiEinlesen(
        kontoId: karte,
        lauf: lauf(dateiname: 'karte_2026-12.csv', kontoId: bestand),
        zeilen: [
          umsatz(8, 'TANKSTELLE 0815', -58.2),
          umsatz(2, 'BAECKEREI KORN', -6.8),
          umsatz(5, 'GUTSCHRIFT', 12.5),
        ],
        wiederAufgenommen: const [],
      );

      final gespeichert = await db.select(db.importlaeufe).getSingle();
      expect(gespeichert.id, id);
      // Das Konto kommt aus dem Aufruf, alles andere unverändert aus dem Lauf.
      expect(gespeichert.kontoId, karte);
      expect(
        (
          gespeichert.dateiname,
          gespeichert.eingelesenAm,
          gespeichert.von,
          gespeichert.bis,
          gespeichert.gelesen,
          gespeichert.neu,
          gespeichert.uebersprungen,
          gespeichert.vorgemerkt,
          gespeichert.vorAnfang,
          gespeichert.nachSchluss,
          gespeichert.bekannt,
          gespeichert.bankstand,
          gespeichert.bankstandAm,
          gespeichert.importformat,
        ),
        (
          'karte_2026-12.csv',
          DateTime.utc(2026, 12, 10),
          DateTime.utc(2026, 12, 1),
          DateTime.utc(2026, 12, 9),
          7,
          2,
          1,
          1,
          2,
          1,
          2,
          -412.5,
          DateTime.utc(2026, 12, 9),
          '{"v":1}',
        ),
      );
      final zeilen = await (db.select(db.importzeilen)
            ..orderBy([(z) => OrderingTerm(expression: z.id)]))
          .get();
      expect(
        [for (final z in zeilen) (z.verwendungszweck, z.betrag, z.kontoId, z.importlaufId)],
        [
          ('TANKSTELLE 0815', -58.2, karte, id),
          ('BAECKEREI KORN', -6.8, karte, id),
          ('GUTSCHRIFT', 12.5, karte, id),
        ],
      );
      expect(zeilen.first.buchungstag, DateTime.utc(2026, 12, 8));
    });

    test('wieder aufgenommen vergisst nur entfernte Umsätze desselben Kontos', () async {
      final entfernt = await merke(kontoId: karte, status: verlaufEntfernt);
      final uebernommen = await merke(kontoId: karte, status: verlaufUebernommen, buchungId: 1);
      final fremd = await merke(kontoId: bestand, status: verlaufEntfernt);

      await repo.dateiEinlesen(
        kontoId: karte,
        lauf: lauf(),
        zeilen: [umsatz(3, 'TANKSTELLE 0815', -58.2)],
        wiederAufgenommen: [entfernt, uebernommen, fremd],
      );

      expect(await verlaufIds(), [uebernommen, fremd]);
    });

    test('dateiEinlesen ohne Zeilen wirft und schreibt nichts', () async {
      await expectLater(
        repo.dateiEinlesen(
          kontoId: karte,
          lauf: lauf(),
          zeilen: const [],
          wiederAufgenommen: const [],
        ),
        throwsArgumentError,
      );
      expect(await db.select(db.importlaeufe).get(), isEmpty);
      expect(await db.select(db.importzeilen).get(), isEmpty);
    });

    test('scheitert eine Zeile, bleibt vom Einlesen nichts stehen', () async {
      final entfernt = await merke(kontoId: karte, status: verlaufEntfernt);
      await db.customStatement('CREATE TRIGGER sperre BEFORE INSERT ON importzeilen '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");

      await expectLater(
        repo.dateiEinlesen(
          kontoId: karte,
          lauf: lauf(),
          zeilen: [umsatz(3, 'TANKSTELLE 0815', -58.2)],
          wiederAufgenommen: [entfernt],
        ),
        throwsA(anything),
      );

      expect(await db.select(db.importlaeufe).get(), isEmpty);
      expect(await db.select(db.importzeilen).get(), isEmpty);
      expect(await verlaufIds(), [entfernt]);
    });

    test('übernehmen merkt sich jede Zeile als übernommen', () async {
      await kreditAnlegen('Autokredit');
      final laufId = await repo.dateiEinlesen(
        kontoId: karte,
        lauf: lauf(),
        zeilen: [umsatz(2, 'REWE SAGT DANKE 4711', -84.37)],
        wiederAufgenommen: const [],
      );
      final rewe = (await repo.beobachteImport().first).single;
      final gutschrift = await zeileMit(5, 'Musterbank Rate Autokredit', 338.86);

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
          importId: gutschrift,
          buchung: null,
          zahlung: ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 5),
            zahlungsart: zahlungsartKreditrate,
            zuordnung: 'Autokredit',
            betrag: 338.86,
          ),
        ),
      ], verarbeitetAm: heute);

      final buchung = await db.select(db.buchungen).getSingle();
      final zahlung = await db.select(db.zahlungen).getSingle();
      final verlauf = await repo.beobachteVerlauf().first;
      expect(
        [
          for (final v in verlauf)
            (
              v.kontoId,
              v.importlaufId,
              v.buchungstag,
              v.verwendungszweck,
              v.betrag,
              v.status,
              v.buchungId,
              v.zahlungId,
              v.verarbeitetAm,
            ),
        ],
        [
          (
            karte,
            laufId,
            DateTime.utc(2026, 12, 2),
            'REWE SAGT DANKE 4711',
            -84.37,
            verlaufUebernommen,
            buchung.id,
            null,
            heute,
          ),
          // Eine Zeile ohne Konto gehört zum Konto aus der Umstellung.
          (
            bestand,
            null,
            DateTime.utc(2026, 12, 5),
            'Musterbank Rate Autokredit',
            338.86,
            verlaufUebernommen,
            null,
            zahlung.id,
            heute,
          ),
        ],
      );

      // Scheitert die Übernahme, ist auch nichts gemerkt.
      final offen = await zeileMit(6, 'ARAL', -61.2, kontoId: karte);
      await expectLater(
        repo.uebernehmen([
          (
            importId: offen,
            zahlung: null,
            buchung: BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 12, 6),
              beschreibung: 'ARAL',
              kategorie: 'Mobilität',
              typ: buchungstypAusgabe,
              betrag: 61.2,
            ),
          ),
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
        ], verarbeitetAm: heute),
        throwsA(isA<ImportzeileFehlt>()),
      );
      expect(await repo.beobachteVerlauf().first, hasLength(2));
      expect(await db.select(db.buchungen).get(), hasLength(1));
      expect([for (final z in await repo.beobachteImport().first) z.id], [offen]);
    });

    test('entfernen merkt sich die Zeile, löschen nicht', () async {
      final laufId = await repo.dateiEinlesen(
        kontoId: karte,
        lauf: lauf(),
        zeilen: [umsatz(3, 'TANKSTELLE 0815', -58.2), umsatz(4, 'KIOSK AM ECK', -3.5)],
        wiederAufgenommen: const [],
      );
      final liste = await repo.beobachteImport().first;

      await repo.zeileEntfernen(liste[0].id, verarbeitetAm: heute);
      final eintrag = (await repo.beobachteVerlauf().first).single;
      expect(
        (
          eintrag.kontoId,
          eintrag.importlaufId,
          eintrag.buchungstag,
          eintrag.verwendungszweck,
          eintrag.betrag,
          eintrag.status,
          eintrag.buchungId,
          eintrag.zahlungId,
          eintrag.verarbeitetAm,
        ),
        (
          karte,
          laufId,
          DateTime.utc(2026, 12, 3),
          'TANKSTELLE 0815',
          -58.2,
          verlaufEntfernt,
          null,
          null,
          heute,
        ),
      );
      expect([for (final z in await repo.beobachteImport().first) z.id], [liste[1].id]);

      await repo.zeileLoeschen(liste[1].id);
      expect(await repo.beobachteImport().first, isEmpty);
      expect(await repo.beobachteVerlauf().first, hasLength(1));

      await expectLater(
        repo.zeileEntfernen(liste[0].id, verarbeitetAm: heute),
        throwsA(isA<ImportzeileFehlt>().having((f) => f.importId, 'importId', liste[0].id)),
      );
      expect(await repo.beobachteVerlauf().first, hasLength(1));
    });

    test('Liste leeren je Konto: beim Konto aus der Umstellung auch Zeilen ohne Konto',
        () async {
      await zeileMit(1, 'Miete Dezember', -1150);
      await zeileMit(2, 'LOHN/GEHALT Muster GmbH', 3250, kontoId: bestand);
      await zeileMit(3, 'TANKSTELLE 0815', -58.2, kontoId: karte);
      await zeileMit(4, 'KIOSK AM ECK', -3.5, kontoId: karte);

      expect(await repo.listeLeeren(kontoId: bestand), 2);
      expect([for (final z in await repo.beobachteImport().first) z.kontoId], [karte, karte]);

      // Beim anderen Konto bleiben die Zeilen ohne Konto stehen.
      await zeileMit(1, 'Miete Dezember', -1150);
      expect(await repo.listeLeeren(kontoId: karte), 2);
      expect((await repo.beobachteImport().first).single.kontoId, isNull);

      await zeileMit(3, 'TANKSTELLE 0815', -58.2, kontoId: karte);
      expect(await repo.listeLeeren(), 2);
      expect(await repo.beobachteImport().first, isEmpty);
      expect(await repo.beobachteVerlauf().first, isEmpty);
    });

    test('als erledigt merken: alles oder nichts', () async {
      final eins = await zeileMit(3, 'TANKSTELLE 0815', -58.2, kontoId: karte);
      final zwei = await zeileMit(4, 'BAECKEREI KORN', -6.8);

      await expectLater(
        repo.alsErledigtMerken([
          (importId: eins, buchungId: 41, zahlungId: null),
          (importId: eins + zwei + 100, buchungId: 42, zahlungId: null),
        ], verarbeitetAm: heute),
        throwsA(isA<ImportzeileFehlt>()),
      );
      expect(await repo.beobachteVerlauf().first, isEmpty);
      expect(await repo.beobachteImport().first, hasLength(2));

      final anzahl = await repo.alsErledigtMerken([
        (importId: eins, buchungId: 41, zahlungId: null),
        (importId: zwei, buchungId: null, zahlungId: 7),
      ], verarbeitetAm: heute);

      expect(anzahl, 2);
      expect(await repo.beobachteImport().first, isEmpty);
      expect(
        [
          for (final v in await repo.beobachteVerlauf().first)
            (v.kontoId, v.verwendungszweck, v.status, v.buchungId, v.zahlungId, v.verarbeitetAm),
        ],
        [
          (karte, 'TANKSTELLE 0815', verlaufErledigt, 41, null, heute),
          (bestand, 'BAECKEREI KORN', verlaufErledigt, null, 7, heute),
        ],
      );
    });

    test('einen Einlesevorgang zurücknehmen', () async {
      final laufId = await repo.dateiEinlesen(
        kontoId: karte,
        lauf: lauf(dateiname: 'alt.csv'),
        zeilen: [umsatz(3, 'TANKSTELLE 0815', -58.2), umsatz(4, 'KIOSK AM ECK', -3.5)],
        wiederAufgenommen: const [],
      );
      final spaeter = await repo.dateiEinlesen(
        kontoId: karte,
        lauf: lauf(dateiname: 'neu.csv'),
        zeilen: [umsatz(8, 'BAECKEREI KORN', -6.8)],
        wiederAufgenommen: const [],
      );
      final ohneLauf = await zeileMit(5, 'Miete Dezember', -1150, kontoId: karte);
      final buchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 2),
            beschreibung: 'REWE',
            kategorie: 'Lebensmittel',
            typ: buchungstypAusgabe,
            betrag: 84.37,
            kontoId: Value(karte),
          ));
      final uebernommen = await merke(
          kontoId: karte, status: verlaufUebernommen, importlaufId: laufId, buchungId: buchung);
      final erledigt =
          await merke(kontoId: karte, status: verlaufErledigt, importlaufId: laufId, zahlungId: 3);
      await merke(kontoId: karte, status: verlaufEntfernt, importlaufId: laufId);
      final entferntSpaeter =
          await merke(kontoId: karte, status: verlaufEntfernt, importlaufId: spaeter);
      final entferntOhneLauf = await merke(kontoId: karte, status: verlaufEntfernt);

      expect(await repo.laufZuruecknehmen(laufId), 2);

      expect([for (final l in await db.select(db.importlaeufe).get()) l.id], [spaeter]);
      expect(
        {for (final z in await repo.beobachteImport().first) z.verwendungszweck},
        {'BAECKEREI KORN', 'Miete Dezember'},
      );
      expect(
        (await repo.beobachteImport().first).map((z) => z.id),
        contains(ohneLauf),
      );
      expect(await verlaufIds(), [uebernommen, erledigt, entferntSpaeter, entferntOhneLauf]);
      expect((await db.select(db.buchungen).getSingle()).id, buchung);
    });

    test('ein unbekannter Einlesevorgang lässt alles, wie es war', () async {
      final laufId = await repo.dateiEinlesen(
        kontoId: karte,
        lauf: lauf(),
        zeilen: [umsatz(3, 'TANKSTELLE 0815', -58.2)],
        wiederAufgenommen: const [],
      );
      final entfernt = await merke(kontoId: karte, status: verlaufEntfernt);

      expect(await repo.laufZuruecknehmen(laufId + 1), 0);

      expect(await db.select(db.importlaeufe).get(), hasLength(1));
      expect(await repo.beobachteImport().first, hasLength(1));
      expect(await verlaufIds(), [entfernt]);
    });
  });
}
