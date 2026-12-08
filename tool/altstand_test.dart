// Schreibt eine Datenbank mit Beispieldaten in eine Datei – im Schema der
// Version, aus deren Quelltext der Aufruf läuft. So entstehen die Altstände
// unter test/fixtures/schema (siehe README, „Umstellung der Datenbank“).
// Aufruf aus dem Projektordner:
//
//   $env:ALTSTAND_ZIEL = "test\fixtures\schema\finanzplanung-v20.sqlite"
//   flutter test tool\altstand_test.dart
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/ui/mappe_daten.dart';

void main() {
  final ziel = Platform.environment['ALTSTAND_ZIEL'];

  test('Altstand schreiben', skip: ziel == null ? 'ALTSTAND_ZIEL ist nicht gesetzt' : null,
      () async {
    final datei = File(ziel!);
    // Ein vorhandener Altstand bleibt, wie er ist.
    expect(datei.existsSync(), isFalse, reason: '${datei.path} gibt es schon');
    final db = AppDatenbank(NativeDatabase(datei));
    await ladeMappe(db);
    await _ergaenze(db);
    final leer = [
      for (final tabelle in db.allTables)
        if (await db.select(tabelle).get().then((zeilen) => zeilen.isEmpty))
          tabelle.actualTableName,
    ];
    expect(leer, isEmpty, reason: 'Jede Tabelle braucht Zeilen – in _ergaenze nachtragen');
    await db.customStatement('VACUUM');
    await db.close();
    // ignore: avoid_print
    print('geschrieben: ${datei.path}, ${datei.lengthSync()} Bytes');
  });
}

/// Zeilen für alles, was die Beispieldaten der Finanzmappe leer lassen – eine
/// Umstellung lässt sich nur an Tabellen und Spalten prüfen, in denen etwas
/// steht. Kommt eine Tabelle dazu, gehört hier eine Zeile für sie her.
Future<void> _ergaenze(AppDatenbank db) async {
  DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

  // Strom: Preise in Cent, dazu ein Bonus.
  final strom = await (db.select(db.zaehler)..where((z) => z.name.equals('Strom Haushalt')))
      .getSingle();
  await (db.update(db.zaehler)..where((z) => z.id.equals(strom.id)))
      .write(const ZaehlerCompanion(preisInCent: Value(true)));
  await db.into(db.zaehlergutschriften).insert(ZaehlergutschriftenCompanion.insert(
        zaehlerId: strom.id,
        datum: tag(2026, 7, 15),
        bezeichnung: 'Neukundenbonus',
        betrag: 75,
      ));

  // Wasser: festgehaltene Abrechnungen – eine mit, eine ohne Beträge.
  final wasser = await (db.select(db.zaehler)..where((z) => z.name.equals('Kaltwasser')))
      .getSingle();
  await db.into(db.zaehlerabrechnungen).insert(ZaehlerabrechnungenCompanion.insert(
        zaehlerId: wasser.id,
        von: tag(2025, 1, 1),
        bis: tag(2025, 12, 31),
        anfangsstand: 768.9,
        endstand: 812.4,
        kosten: const Value(310.52),
        abschlaege: const Value(300),
        notiz: const Value('Abrechnung vom 14.02.2026'),
      ));
  await db.into(db.zaehlerabrechnungen).insert(ZaehlerabrechnungenCompanion.insert(
        zaehlerId: wasser.id,
        von: tag(2024, 1, 1),
        bis: tag(2024, 12, 31),
        anfangsstand: 724.1,
        endstand: 768.9,
      ));

  // Gas mit Umrechnung in kWh, Tarif, Preisgarantie und drei Preisbestandteilen.
  final gas = await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: 'Gas Einliegerwohnung',
        medium: 'Gas',
        zaehlernummer: const Value('G4-7730987'),
        einheit: const Value('m³'),
        abrechnungseinheit: const Value('kWh'),
        abrechnungsbeginn: Value(tag(2026, 1, 1)),
        standBeiBeginn: const Value(2210),
      ));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: gas,
        datum: tag(2026, 12, 1),
        stand: 2698.5,
        notiz: const Value('abgelesen vom Mieter'),
      ));
  final gaspreis = await db.into(db.preisstaende).insert(PreisstaendeCompanion.insert(
        zaehlerId: gas,
        gueltigAb: tag(2026, 10, 1),
        anbieter: const Value('Stadtwerke Musterstadt'),
        tarif: const Value('Erdgas Fix 12'),
        preisgarantieBis: Value(tag(2027, 9, 30)),
        abschlagMonat: const Value(48),
        faktor: const Value(10.55),
        notiz: const Value('Brennwert 11,2 · Zustandszahl 0,942'),
      ));
  const gasteile = [
    ('Arbeitspreis', 'einheit', 0.1189),
    ('Grundpreis', 'jahr', 168.0),
    ('Messstellenbetrieb', 'jahr', 21.5),
  ];
  for (final (position, (bezeichnung, art, betrag)) in gasteile.indexed) {
    await db.into(db.preisbestandteile).insert(PreisbestandteileCompanion.insert(
          preisstandId: gaspreis,
          position: position,
          bezeichnung: bezeichnung,
          art: art,
          betrag: betrag,
        ));
  }

  // Warmwasser mit Zählerwechsel im Juli.
  final warm = await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: 'Warmwasser',
        medium: 'Wasser',
        einheit: const Value('m³'),
        abrechnungsbeginn: Value(tag(2026, 1, 1)),
        standBeiBeginn: const Value(310.2),
      ));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: warm,
        datum: tag(2026, 7, 1),
        stand: 330.9,
        notiz: const Value('Zählerwechsel'),
        neuerStand: const Value(0.4),
      ));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: warm,
        datum: tag(2026, 12, 1),
        stand: 17.8,
      ));

  // Heizöl als Vorrat mit Meldebestand und einer Lieferung.
  final oel = await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: 'Heizöl Tank',
        medium: 'Heizöl',
        istVorrat: const Value(true),
        einheit: const Value('l'),
        abrechnungsbeginn: Value(tag(2026, 1, 1)),
        standBeiBeginn: const Value(2400),
        meldebestand: const Value(800),
      ));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: oel,
        datum: tag(2026, 10, 1),
        stand: 650,
      ));
  await db.into(db.lieferungen).insert(LieferungenCompanion.insert(
        zaehlerId: oel,
        datum: tag(2026, 10, 12),
        menge: 2000,
        betrag: 1890,
        notiz: const Value('Sammelbestellung'),
      ));

  // Steuerjahre – eines mit, eines ohne Kapitalerträge laut Bescheinigung.
  await db.into(db.steuerjahre).insert(SteuerjahreCompanion.insert(
        steuerjahr: const Value(2026),
        kapitalertraege: const Value(1250.4),
        kapitalertragsteuer: const Value(62.51),
      ));
  await db.into(db.steuerjahre).insert(SteuerjahreCompanion.insert(steuerjahr: const Value(2025)));

  // Vermögensverlauf: der jüngste Stand von der App selbst festgehalten (ohne
  // Girokonto), der davor von Hand mit allen drei Beträgen, die älteren ohne.
  final staende = await (db.select(db.vermoegensstaende)
        ..orderBy([(s) => OrderingTerm(expression: s.monat, mode: OrderingMode.desc)]))
      .get();
  await (db.update(db.vermoegensstaende)..where((s) => s.monat.equalsValue(staende[0].monat)))
      .write(VermoegensstaendeCompanion(
    liquide: const Value(18450.25),
    sparziele: const Value(6300),
    automatischAm: Value(tag(2026, 12, 1)),
  ));
  await (db.update(db.vermoegensstaende)..where((s) => s.monat.equalsValue(staende[1].monat)))
      .write(const VermoegensstaendeCompanion(
    liquide: Value(17980.4),
    kontostand: Value(2315.87),
    sparziele: Value(6050),
  ));

  // Rentenanpassung zum 1. Juli – Person 2 bezieht in den Beispieldaten Rente.
  await db.into(db.rentenanpassungen).insert(RentenanpassungenCompanion.insert(
        person: 'Person 2',
        gueltigAb: tag(2026, 7, 1),
        gesetzlicheRente: const Value(1286.38),
        betriebsrente: const Value(85.5),
        privateRente: const Value(40),
      ));

  // 2025 wie von „Jahr abschließen“ archiviert – mit Plan, Ist, Kontostand,
  // Werten zum Jahresende und vorläufiger Steuer; die Summen der Zeile
  // bleiben. Die älteren Jahre sind nachgetragen und haben nichts davon.
  await (db.update(db.jahre)..where((j) => j.jahr.equals(2025))).write(JahreCompanion(
    planEinnahmen: const Value(81200),
    planAusgaben: const Value(66900),
    planAbrechnungen: const Value(-180),
    istEinnahmen: const Value(81655.4),
    istAusgaben: const Value(67012.85),
    istMonate: const Value(12),
    quelle: Value(Archivquelle.istPlusPlan.schluessel),
    istMaske: const Value(511),
    werteVonHand: const Value(true),
    tilgung: const Value(4820.5),
    versicherungsbeitraege: const Value(2140),
    liquide: const Value(17250),
    sparzieleAngespart: const Value(5800),
    anfangssaldo: const Value(2100),
    kontostandPlan: const Value(2350),
    kontostandIst: const Value(2315.87),
    standZum: Value(tag(2025, 12, 31)),
    abgeschlossenAm: Value(tag(2026, 2, 14)),
    steuerSchaetzung: const Value(820),
    steuerVorlaeufig: const Value(true),
    nebenkostenSchaetzung: const Value(-150),
    nebenkostenVorlaeufig: const Value(false),
  ));
  // Der Merkwert dieses Abschlusses, so wie die App ihn schreibt.
  await db.setzeEinstellung(
    Einstellung.abschlussVorher,
    Abschlussvorher(
      jahr: 2025,
      planjahr: '2025',
      anfangssaldo: '2100.0',
      steuerjahr: '',
      checklisteJahr: '',
      abgeschlossenAm: tag(2026, 2, 14),
    ).alsJson(),
  );

  // Betrags- und Beitragsverlauf (Stand 18) und die neuen Angaben am Vertrag – je Spalte ein Wert.
  final gehalt = await (db.select(db.einnahmen)
        ..where((e) => e.bezeichnung.equals('Nettogehalt Person 1')))
      .getSingle();
  await db.into(db.einnahmenstaende).insert(EinnahmenstaendeCompanion.insert(
        einnahmeId: gehalt.id,
        gueltigAb: tag(2026, 7, 1),
        betrag: 3320,
      ));
  final miete = await (db.select(db.ausgaben)..where((a) => a.bezeichnung.equals('Warmmiete')))
      .getSingle();
  await db.into(db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
        ausgabeId: miete.id,
        gueltigAb: tag(2027, 1, 1),
        betrag: 1190,
      ));
  final stromvertrag =
      await (db.select(db.vertraege)..where((v) => v.name.equals('Strom'))).getSingle();
  await db.into(db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
        vertragId: stromvertrag.id,
        gueltigAb: tag(2027, 1, 1),
        betrag: 105,
        erhoehungDurchAnbieter: const Value(true),
      ));
  Future<void> vertrag(String name, VertraegeCompanion werte) async {
    final geschrieben =
        await (db.update(db.vertraege)..where((v) => v.name.equals(name))).write(werte);
    expect(geschrieben, 1, reason: name);
  }

  await vertrag(
    'Zeitschriften-Abo',
    VertraegeCompanion(
      endetAm: Value(tag(2026, 12, 31)),
      notiz: const Value('Kündigung bestätigt am 28.11.2026'),
    ),
  );
  await vertrag('Streaming-Abo', const VertraegeCompanion(jederzeitKuendbar: Value(true)));
  await vertrag(
    'Internet & Festnetz',
    VertraegeCompanion(fristGeprueftBis: Value(tag(2027, 1, 31))),
  );
  await vertrag('Strom', const VertraegeCompanion(kuendigungsfristTage: Value(14)));
  await vertrag('Privathaftpflicht', VertraegeCompanion(laufzeitAb: Value(tag(2024, 1, 1))));
  await vertrag('Mobilfunk Person 1', const VertraegeCompanion(betragstoleranz: Value(5)));

  // Budgetverlauf und am Stichwort gemerkter Vertrag (Stand 19) – je Spalte ein Wert.
  await db.into(db.budgetstaende).insert(BudgetstaendeCompanion.insert(
        kategorie: 'Lebensmittel',
        gueltigAb: tag(2027, 1, 1),
        betrag: 750,
      ));
  final gemerkt = await (db.update(db.stichworte)..where((s) => s.stichwort.equals('Stadtwerke')))
      .write(const StichworteCompanion(
        zahlungsart: Value(zahlungsartVertrag),
        zuordnung: Value('Strom'),
      ));
  expect(gemerkt, 1, reason: 'Stadtwerke');
}
