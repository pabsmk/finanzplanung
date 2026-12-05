import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late ZaehlerRepository repo;

  Future<int> zaehler(String name) async {
    await repo.speichereZaehler(ZaehlerCompanion.insert(name: name, medium: 'Strom'));
    return (await repo.beobachteZaehler().first).firstWhere((z) => z.name == name).id;
  }

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZaehlerRepository(db);
  });
  tearDown(() => db.close());

  test('Zähler: anlegen mit Vorgaben, ändern, Namen sind eindeutig', () async {
    final strom = await zaehler('Strom Haushalt');
    final wasser = await zaehler('Kaltwasser');
    final neu = (await repo.beobachteZaehler().first).first;
    expect(
      (neu.istVorrat, neu.preisInCent, neu.abrechnungseinheit, neu.abrechnungsbeginn,
          neu.standBeiBeginn, neu.meldebestand),
      (false, false, '', null, null, null),
    );

    expect(
      () => repo.speichereZaehler(ZaehlerCompanion.insert(name: 'Kaltwasser', medium: 'Wasser')),
      throwsA(isA<ZaehlernameVergeben>()),
    );
    expect(
      () => repo.speichereZaehler(const ZaehlerCompanion(name: Value('Kaltwasser')), id: strom),
      throwsA(isA<ZaehlernameVergeben>()),
    );
    // Den eigenen Namen zu behalten ist kein Konflikt.
    final id = await repo.speichereZaehler(
      const ZaehlerCompanion(name: Value('Kaltwasser'), einheit: Value('m³')),
      id: wasser,
    );
    expect(id, wasser);
    final liste = await repo.beobachteZaehler().first;
    expect(liste.map((z) => (z.name, z.einheit)), [('Strom Haushalt', ''), ('Kaltwasser', 'm³')]);
  });

  test('Ablesungen: neueste zuerst, je Zähler und Tag nur eine', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    final erster = DateTime.utc(2026, 11, 1);
    await repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46312);
    await repo.speichereStand(zaehlerId: strom, datum: DateTime.utc(2026, 12, 1), stand: 46585);
    // Derselbe Tag bei einem anderen Zähler ist erlaubt.
    await repo.speichereStand(zaehlerId: gas, datum: erster, stand: 16210, notiz: 'geschätzt');

    expect(
      () => repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46400),
      throwsA(isA<AblesungVorhanden>()),
    );
    var staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.zaehlerId, s.stand)),
        [(strom, 46585.0), (strom, 46312.0), (gas, 16210.0)]);

    // Ändern: Stand korrigieren, Datum bleibt.
    final alt = staende.firstWhere((s) => s.zaehlerId == strom && s.datum == erster);
    await repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46320, id: alt.id);
    await repo.loescheStand(staende.first.id);
    staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.stand, s.notiz)), [(46320.0, ''), (16210.0, 'geschätzt')]);
  });

  test('ein Zählerwechsel hält den Anfangsstand des neuen Zählers fest', () async {
    final strom = await zaehler('Strom');
    final tag = DateTime.utc(2026, 12, 1);
    await repo.speichereStand(zaehlerId: strom, datum: tag, stand: 46585, neuerStand: 12);
    var stand = (await repo.beobachteStaende().first).single;
    expect((stand.stand, stand.neuerStand), (46585.0, 12.0));

    // Ohne die Angabe ist es wieder eine gewöhnliche Ablesung.
    await repo.speichereStand(zaehlerId: strom, datum: tag, stand: 46585, id: stand.id);
    stand = (await repo.beobachteStaende().first).single;
    expect(stand.neuerStand, null);
  });

  Preisstand preisstand(DateTime ab, double arbeitspreis, {double abschlag = 95}) => Preisstand(
        gueltigAb: ab,
        anbieter: 'Stadtwerke',
        tarif: 'Basis',
        abschlagMonat: abschlag,
        preisgarantieBis: DateTime.utc(2027, 12, 31),
        bestandteile: [
          Preisbestandteil(
            bezeichnung: 'Arbeitspreis',
            art: Preisart.jeEinheit,
            betrag: arbeitspreis,
          ),
          const Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeJahr, betrag: 150),
        ],
      );

  test('Preisstände: mit Bestandteilen, je Zähler und Tag nur einer, frühere bleiben', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    final januar = DateTime.utc(2026, 1, 1);
    final juli = DateTime.utc(2026, 7, 1);
    await repo.speicherePreisstand(zaehlerId: strom, stand: preisstand(januar, 0.32));
    await repo.speicherePreisstand(zaehlerId: strom, stand: preisstand(juli, 0.36, abschlag: 105));
    // Derselbe Tag bei einem anderen Zähler ist erlaubt.
    await repo.speicherePreisstand(zaehlerId: gas, stand: preisstand(januar, 0.12));
    expect(
      () => repo.speicherePreisstand(zaehlerId: strom, stand: preisstand(juli, 0.4)),
      throwsA(isA<PreisstandVorhanden>()),
    );

    var staende = await repo.beobachtePreisstaende().first;
    expect(staende.map((p) => (p.zaehlerId, p.gueltigAb, p.abschlagMonat)), [
      (strom, juli, 105.0),
      (strom, januar, 95.0),
      (gas, januar, 95.0),
    ]);
    expect((staende.first.anbieter, staende.first.tarif, staende.first.preisgarantieBis),
        ('Stadtwerke', 'Basis', DateTime.utc(2027, 12, 31)));
    var teile = await repo.beobachtePreisbestandteile().first;
    expect(
      teile
          .where((t) => t.preisstandId == staende.first.id)
          .map((t) => (t.bezeichnung, t.art, t.betrag)),
      [('Arbeitspreis', 'einheit', 0.36), ('Grundpreis', 'jahr', 150.0)],
    );

    // Ändern ersetzt die Bestandteile; der eigene Tag ist kein Konflikt.
    await repo.speicherePreisstand(
      zaehlerId: strom,
      stand: Preisstand(
        gueltigAb: juli,
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.38),
        ],
      ),
      id: staende.first.id,
    );
    teile = await repo.beobachtePreisbestandteile().first;
    expect(teile.where((t) => t.preisstandId == staende.first.id).map((t) => t.betrag), [0.38]);
    expect(teile, hasLength(5));

    await repo.loeschePreisstand(staende.first.id);
    staende = await repo.beobachtePreisstaende().first;
    expect(staende.map((p) => p.gueltigAb), [januar, januar]);
    expect(await repo.beobachtePreisbestandteile().first, hasLength(4));
  });

  test('Gutschriften: neueste zuerst, ändern und löschen', () async {
    final strom = await zaehler('Strom');
    await repo.speichereGutschrift(
      zaehlerId: strom,
      datum: DateTime.utc(2026, 2, 1),
      bezeichnung: 'Neukundenbonus',
      betrag: 100,
    );
    await repo.speichereGutschrift(
      zaehlerId: strom,
      datum: DateTime.utc(2026, 9, 1),
      bezeichnung: 'Treuebonus',
      betrag: 25,
    );
    var liste = await repo.beobachteGutschriften().first;
    expect(liste.map((g) => g.bezeichnung), ['Treuebonus', 'Neukundenbonus']);

    await repo.speichereGutschrift(
      zaehlerId: strom,
      datum: DateTime.utc(2026, 9, 1),
      bezeichnung: 'Treuebonus',
      betrag: 30,
      id: liste.first.id,
    );
    await repo.loescheGutschrift(liste.last.id);
    liste = await repo.beobachteGutschriften().first;
    expect(liste.map((g) => (g.bezeichnung, g.betrag)), [('Treuebonus', 30.0)]);
  });

  test('Lieferungen: der Bestand danach wird zur Ablesung des Tages', () async {
    final oel = await repo.speichereZaehler(
      ZaehlerCompanion.insert(name: 'Heizöl', medium: 'Heizöl', istVorrat: const Value(true)),
    );
    final maerz = DateTime.utc(2026, 3, 1);
    await repo.speichereLieferung(
      zaehlerId: oel,
      datum: maerz,
      menge: 2000,
      betrag: 1800,
      notiz: 'Sammelbestellung',
      bestandDanach: 2800,
    );
    await repo.speichereLieferung(
      zaehlerId: oel,
      datum: DateTime.utc(2026, 9, 1),
      menge: 1000,
      betrag: 1200,
    );
    var lieferungen = await repo.beobachteLieferungen().first;
    expect(lieferungen.map((l) => (l.menge, l.betrag, l.notiz)),
        [(1000.0, 1200.0, ''), (2000.0, 1800.0, 'Sammelbestellung')]);
    var staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.datum, s.stand, s.notiz)),
        [(maerz, 2800.0, ZaehlerRepository.notizLieferung)]);

    // Korrigiert: Die Ablesung des Tages folgt, es entsteht keine zweite.
    await repo.speichereLieferung(
      zaehlerId: oel,
      datum: maerz,
      menge: 2100,
      betrag: 1890,
      bestandDanach: 2900,
      id: lieferungen.last.id,
    );
    staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => s.stand), [2900.0]);

    await repo.loescheLieferung(lieferungen.first.id);
    lieferungen = await repo.beobachteLieferungen().first;
    expect(lieferungen.map((l) => l.menge), [2100.0]);
  });

  test('eine Abrechnung stellt den Zähler auf das nächste Abrechnungsjahr um', () async {
    final strom = await repo.speichereZaehler(ZaehlerCompanion.insert(
      name: 'Strom',
      medium: 'Strom',
      abrechnungsbeginn: Value(DateTime.utc(2025, 1, 1)),
      standBeiBeginn: const Value(1000),
    ));
    Future<ZaehlerZeile> zeile() async => (await repo.beobachteZaehler().first).single;

    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: DateTime.utc(2025, 1, 1),
      bis: DateTime.utc(2025, 12, 31),
      anfangsstand: 1000,
      endstand: 4650,
      kosten: 1410,
      abschlaege: 1320,
    );
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2026, 1, 1));
    expect((await zeile()).standBeiBeginn, 4650);
    // Der Endstand ist zugleich eine Ablesung.
    var staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.datum, s.stand, s.notiz)),
        [(DateTime.utc(2025, 12, 31), 4650.0, ZaehlerRepository.notizAbrechnung)]);

    // Eine ältere Abrechnung nachzutragen lässt das laufende Jahr in Ruhe.
    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: DateTime.utc(2024, 1, 1),
      bis: DateTime.utc(2024, 12, 31),
      anfangsstand: 0,
      endstand: 1000,
    );
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2026, 1, 1));
    var abrechnungen = await repo.beobachteAbrechnungen().first;
    expect(abrechnungen.map((a) => (a.bis.year, a.kosten, a.abschlaege)),
        [(2025, 1410.0, 1320.0), (2024, null, null)]);

    // Den Endstand zu korrigieren zieht Beginn und Ablesung nach.
    await repo.speichereAbrechnung(
      zaehlerId: strom,
      von: DateTime.utc(2025, 1, 1),
      bis: DateTime.utc(2025, 12, 31),
      anfangsstand: 1000,
      endstand: 4700,
      id: abrechnungen.first.id,
    );
    expect((await zeile()).standBeiBeginn, 4700);
    staende = await repo.beobachteStaende().first;
    expect(staende.firstWhere((s) => s.datum.year == 2025).stand, 4700);

    // Die ältere zu löschen ändert am laufenden Jahr nichts.
    await repo.loescheAbrechnung(abrechnungen.last.id);
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2026, 1, 1));
    // Die jüngste zu löschen: Das Abrechnungsjahr beginnt wieder mit ihrem Zeitraum.
    await repo.loescheAbrechnung(abrechnungen.first.id);
    expect((await zeile()).abrechnungsbeginn, DateTime.utc(2025, 1, 1));
    expect((await zeile()).standBeiBeginn, 1000);
    expect(await repo.beobachteAbrechnungen().first, isEmpty);
  });

  test('mit dem Zähler geht alles, was zu ihm gehört', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    final tag = DateTime.utc(2026, 12, 1);
    for (final id in [strom, gas]) {
      await repo.speichereStand(zaehlerId: id, datum: tag, stand: 1);
      await repo.speicherePreisstand(zaehlerId: id, stand: preisstand(tag, 0.3));
      await repo.speichereGutschrift(zaehlerId: id, datum: tag, bezeichnung: 'Bonus', betrag: 1);
      await repo.speichereLieferung(zaehlerId: id, datum: tag, menge: 1, betrag: 1);
      await repo.speichereAbrechnung(
        zaehlerId: id,
        von: DateTime.utc(2026, 1, 1),
        bis: DateTime.utc(2026, 11, 30),
        anfangsstand: 0,
        endstand: 1,
      );
    }

    await repo.loescheZaehler(strom);

    expect((await repo.beobachteZaehler().first).single.name, 'Gas');
    expect((await repo.beobachteStaende().first).map((s) => s.zaehlerId).toSet(), {gas});
    expect((await repo.beobachtePreisstaende().first).single.zaehlerId, gas);
    expect(await repo.beobachtePreisbestandteile().first, hasLength(2));
    expect((await repo.beobachteGutschriften().first).single.zaehlerId, gas);
    expect((await repo.beobachteLieferungen().first).single.zaehlerId, gas);
    expect((await repo.beobachteAbrechnungen().first).single.zaehlerId, gas);
  });

  test('eine Datenbank der Version 3 bekommt die Zählertabellen nachgerüstet', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v3.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.sparziele).insert(SparzieleCompanion.insert(name: 'Urlaub', zielbetrag: 3000));
    await alt.customStatement('DROP TABLE zaehlerstaende');
    await alt.customStatement('DROP TABLE zaehler');
    await alt.customStatement('PRAGMA user_version = 3');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = ZaehlerRepository(neu);
    await neuesRepo.speichereZaehler(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    final id = (await neuesRepo.beobachteZaehler().first).single.id;
    await neuesRepo.speichereStand(zaehlerId: id, datum: DateTime.utc(2026, 12, 1), stand: 1);
    expect(await neuesRepo.beobachteStaende().first, hasLength(1));
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.sparziele).getSingle()).name, 'Urlaub');
  });

  test('Version 14: Preise, Abschlag und Anbieter ziehen in den ersten Preisstand um', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v14.sqlite');

    // Die Zählertabellen, wie sie bis Version 14 aussahen.
    final alt = AppDatenbank(NativeDatabase(datei));
    for (final tabelle in [
      'preisbestandteile', 'preisstaende', 'zaehlergutschriften', 'lieferungen',
      'zaehlerabrechnungen', 'zaehlerstaende', 'zaehler',
    ]) {
      await alt.customStatement('DROP TABLE $tabelle');
    }
    await alt.customStatement(
      'CREATE TABLE zaehler (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL UNIQUE, medium TEXT NOT NULL, '
      "zaehlernummer TEXT NOT NULL DEFAULT '', anbieter TEXT NOT NULL DEFAULT '', "
      "einheit TEXT NOT NULL DEFAULT '', arbeitspreis REAL NOT NULL DEFAULT 0, "
      'grundpreis_monat REAL NOT NULL DEFAULT 0, abschlag_monat REAL NOT NULL DEFAULT 0, '
      'abrechnungsbeginn TEXT NULL, stand_bei_beginn REAL NULL)',
    );
    await alt.customStatement(
      'CREATE TABLE zaehlerstaende (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      'zaehler_id INTEGER NOT NULL REFERENCES zaehler (id), datum TEXT NOT NULL, '
      "stand REAL NOT NULL, notiz TEXT NOT NULL DEFAULT '', UNIQUE (zaehler_id, datum))",
    );
    await alt.customStatement(
      'INSERT INTO zaehler (id, name, medium, zaehlernummer, anbieter, einheit, arbeitspreis, '
      'grundpreis_monat, abschlag_monat, abrechnungsbeginn, stand_bei_beginn) VALUES '
      "(1, 'Strom Haushalt', 'Strom', '1EBZ01', 'Stadtwerke', 'kWh', 0.32, 12.5, 95, "
      "'2026-06-01', 45210), "
      "(2, 'Kaltwasser', 'Wasser', '', '', 'm³', 4.2, 8, 35, NULL, NULL), "
      "(3, 'Gartenwasser', 'Wasser', '', '', 'm³', 0, 0, 0, NULL, NULL)",
    );
    await alt.customStatement(
      'INSERT INTO zaehlerstaende (zaehler_id, datum, stand, notiz) VALUES '
      "(1, '2026-07-01', 45418, ''), (2, '2026-05-15', 820, 'geschätzt'), "
      "(2, '2026-03-15', 815, '')",
    );
    await alt.customStatement('PRAGMA user_version = 14');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = ZaehlerRepository(neu);

    // Die Zähler bleiben; Strompreise werden künftig in Cent gezeigt.
    final zaehler = await neuesRepo.beobachteZaehler().first;
    expect(
      zaehler.map((z) => (z.name, z.zaehlernummer, z.einheit, z.preisInCent, z.istVorrat)),
      [
        ('Strom Haushalt', '1EBZ01', 'kWh', true, false),
        ('Kaltwasser', '', 'm³', false, false),
        ('Gartenwasser', '', 'm³', false, false),
      ],
    );
    expect((zaehler.first.abrechnungsbeginn, zaehler.first.standBeiBeginn),
        (DateTime.utc(2026, 6, 1), 45210.0));

    // Je Zähler mit Tarif ein Preisstand: ab dem Abrechnungsbeginn, ersatzweise
    // ab der ersten Ablesung. Ein Zähler ohne Tarif bekommt keinen.
    final staende = await neuesRepo.beobachtePreisstaende().first;
    expect(staende.map((p) => (p.zaehlerId, p.gueltigAb, p.anbieter, p.abschlagMonat, p.faktor)), [
      (1, DateTime.utc(2026, 6, 1), 'Stadtwerke', 95.0, 1.0),
      (2, DateTime.utc(2026, 3, 15), '', 35.0, 1.0),
    ]);
    final teile = await neuesRepo.beobachtePreisbestandteile().first;
    expect(teile.map((t) => (t.preisstandId, t.bezeichnung, t.art, t.betrag)), [
      (staende.first.id, 'Arbeitspreis', 'einheit', 0.32),
      (staende.first.id, 'Grundpreis', 'monat', 12.5),
      (staende.last.id, 'Arbeitspreis', 'einheit', 4.2),
      (staende.last.id, 'Grundpreis', 'monat', 8.0),
    ]);

    // Die Ablesungen bleiben und können jetzt einen Zählerwechsel tragen.
    final ablesungen = await neuesRepo.beobachteStaende().first;
    expect(ablesungen.map((s) => (s.zaehlerId, s.stand, s.notiz, s.neuerStand)), [
      (1, 45418.0, '', null),
      (2, 820.0, 'geschätzt', null),
      (2, 815.0, '', null),
    ]);
    await neuesRepo.speichereStand(
      zaehlerId: 1,
      datum: DateTime.utc(2026, 8, 1),
      stand: 45622,
      neuerStand: 0,
    );
    await neuesRepo.speichereLieferung(
      zaehlerId: 3,
      datum: DateTime.utc(2026, 8, 1),
      menge: 1,
      betrag: 1,
    );
    expect(await neuesRepo.beobachteLieferungen().first, hasLength(1));
  });
}
