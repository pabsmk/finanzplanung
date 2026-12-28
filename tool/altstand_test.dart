// Schreibt eine Datenbank mit Beispieldaten in eine Datei – im Schema der
// Version, aus deren Quelltext der Aufruf läuft. So entstehen die Altstände
// unter test/fixtures/schema (siehe README, „Umstellung der Datenbank“).
// Aufruf aus dem Projektordner:
//
//   $env:ALTSTAND_ZIEL = "test\fixtures\schema\finanzplanung-v23.sqlite"
//   flutter test tool\altstand_test.dart
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart'
    show
        buchungskategorieUmbuchung,
        buchungstypEinnahme,
        buchungstypUmbuchungAbgang,
        buchungstypUmbuchungZugang,
        kontobewegungAusBuchung;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/konten_repository.dart' show bestandskontoIdLesen;
import 'package:finanzplanung/data/kredite_repository.dart'
    show gezahltVonGemeinsam, zahlungsartKreditrate;
import 'package:finanzplanung/data/vertraege_repository.dart' show zahlungsartVertrag;
import 'package:finanzplanung/data/zahlungen_repository.dart' show kontobewegungAusZahlung;
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/konten/konten.dart'
    show kontoVon, kontoartKreditkarte, kontoartTagesgeld;
import 'package:finanzplanung/domain/termine/termine.dart' show Terminart;
import 'package:flutter_test/flutter_test.dart';

import '../test/data/erste_wohnung.dart';
import '../test/ui/mappe_daten.dart';

/// Die Spalten, die mit diesem Stand an vorhandene Tabellen kamen – als feste
/// Liste, damit eine vergessene auffällt.
const _neueSpalten = <String, List<String>>{
  'nebenkosteneckdaten': [
    'objekt_id',
    'art',
    'berichtigt_id',
    'abrechnung_vom',
    'zahlungsziel',
    'beglichen_am',
    'beschluss_am',
    'faellig_laut_beschluss',
    'vorauszahlung_summe',
    'vorauszahlung_angerechnet',
    'vorauszahlung_ruecklage',
    'ergebnis_laut_abrechnung',
    'quote',
    'mit_quote',
    'mea_eigen',
    'mea_gesamt',
    'nutzung_von',
    'nutzung_bis',
    'zeitanteil_art',
    'paragraf35a_getragen_haushaltsnah',
    'paragraf35a_getragen_handwerker',
    'einwendung_am',
    'einwendung_notiz',
    'erledigt_am',
    'erledigt_notiz',
    'einsicht_verlangt_am',
    'einsicht_genommen_am',
    'verbrauchsanteil_heizung',
    'verbrauchsanteil_warmwasser',
    'verbrauch_geschaetzt',
    'kuerzung_nicht_nach_verbrauch',
    'kuerzung_nicht_fernablesbar',
    'kuerzung_ohne_information',
    'co2_menge_kg',
    'co2_kosten',
    'co2_anteil_genannt',
    'co2_stufe_genannt',
    'co2_grundlagen_genannt',
  ],
  'nebenkostenpositionen': [
    'eckdaten_id',
    'katalog',
    'eigener_wert',
    'gesamtwert',
    'mass_einheit',
    'anteil_laut_abrechnung',
    'teil',
    'zeitanteil',
    'heizkosten',
  ],
  'zaehler': [
    'objekt_id',
    'abgeschlossen_am',
    'ableseintervall_tage',
    'mit_quote',
    'verbrauchsprofil',
    'anteil_gleichmaessig',
    'vertrag_id',
    'ausgabe_id',
    'vertragsart',
    'co2_weitere_geraete',
    'co2_gewerblich',
    'einnahme_id',
    'richtung',
    'anzahl_zaehlwerke',
    'zaehlwerk_name',
    'zaehlwerk2_name',
    'zaehlwerk3_name',
    'stand_bei_beginn2',
    'stand_bei_beginn3',
    'hauptzaehler_id',
    'unterzaehler_art',
    'eichjahr',
    'eichung_bis',
  ],
  'zaehlerstaende': ['ablesart', 'stand2', 'neuer_stand2', 'stand3', 'neuer_stand3'],
  'preisstaende': ['abschlaege_jahr', 'mitgeteilt_am'],
  'preisbestandteile': ['zaehlwerk', 'ohne_abzugszaehler'],
  'lieferungen': ['rechnung_am', 'co2_menge_kg', 'co2_kosten'],
  'zaehlerabrechnungen': [
    'quote',
    'rechnung_am',
    'erhalten_am',
    'zahlungsziel',
    'guthaben_verwendung',
    'co2_menge_kg',
    'co2_kosten',
    'anfangsstand2',
    'endstand2',
    'anfangsstand3',
    'endstand3',
  ],
  'abrechnungen': ['herkunft', 'herkunft_kennung', 'herkunft_betrag', 'herkunft_faellig_am'],
  'rentenangaben': ['gesetzliche_einnahme_id', 'betriebs_einnahme_id', 'private_einnahme_id'],
  'ausgaben': ['objekt_id'],
  'vertraege': ['objekt_id'],
};

void main() {
  final ziel = Platform.environment['ALTSTAND_ZIEL'];

  test('Altstand schreiben', skip: ziel == null ? 'ALTSTAND_ZIEL ist nicht gesetzt' : null,
      () async {
    final datei = File(ziel!);
    // Ein vorhandener Altstand bleibt, wie er ist.
    expect(datei.existsSync(), isFalse, reason: '${datei.path} gibt es schon');
    // Mit fester Uhr: Der Altstand hängt nicht vom Tag ab, an dem er entsteht.
    final db = AppDatenbank(NativeDatabase(datei), uhr: () => DateTime(2026, 12, 3, 10));
    await ladeMappe(db);
    await _ergaenze(db);
    final leer = [
      for (final tabelle in db.allTables)
        if (await db.select(tabelle).get().then((zeilen) => zeilen.isEmpty))
          tabelle.actualTableName,
    ];
    expect(leer, isEmpty, reason: 'Jede Tabelle braucht Zeilen – in _ergaenze nachtragen');
    // Auch jede neue Spalte braucht einen Wert, ebenso jede der neuen Tabellen.
    final neueTabellen = <TableInfo>[db.objekte];
    final spalten = [
      for (final MapEntry(key: tabelle, value: namen) in _neueSpalten.entries)
        for (final spalte in namen) (tabelle, spalte),
      for (final tabelle in neueTabellen)
        for (final spalte in tabelle.$columns) (tabelle.actualTableName, spalte.name),
    ];
    final ungefuellt = <String>[];
    for (final (tabelle, spalte) in spalten) {
      final zeile = await db
          .customSelect('SELECT COUNT(*) AS n FROM "$tabelle" '
              'WHERE "$spalte" IS NOT NULL AND "$spalte" <> \'\'')
          .getSingle();
      if (zeile.read<int>('n') == 0) ungefuellt.add('$tabelle.$spalte');
    }
    expect(ungefuellt, isEmpty, reason: 'Jede neue Spalte braucht einen Wert');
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
  final wohnung = await ersteWohnung(db);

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
        objektId: Value(wohnung),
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
        objektId: Value(wohnung),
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
        objektId: Value(wohnung),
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

  // Konten (Stand 20): drei Konten mit Umbuchungen, Einlesevorgängen,
  // Importverlauf und Abgleichen – je neue Spalte und Tabelle ein Wert. Keine
  // Kennung ist fest angenommen; das Konto aus der Umstellung liest der Block
  // aus der Datei.
  final bestand = (await bestandskontoIdLesen(db))!;
  final giroGeschrieben = await (db.update(db.konten)..where((k) => k.id.equals(bestand)))
      .write(KontenCompanion(
    anfangsstand: const Value(1850.0),
    anfangsstandAm: Value(tag(2026, 1, 1)),
    kennung: const Value('DE00 0000 0000 0000 0047 11'),
    notiz: const Value('Hauptkonto bis Juli'),
    hauptkonto: const Value(false),
  ));
  expect(giroGeschrieben, 1, reason: 'Konto aus der Umstellung');
  final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Tagesgeld Beispielbank',
        art: kontoartTagesgeld,
        inhaber: const Value('Person 2'),
        anfangsstand: const Value(5000.0),
        anfangsstandAm: Value(tag(2026, 7, 1)),
        hauptkonto: const Value(true),
        bestand: const Value(false),
        position: const Value(2),
      ));
  final karte = await db.into(db.konten).insert(KontenCompanion.insert(
        name: 'Karte alt',
        art: kontoartKreditkarte,
        inhaber: const Value('Person 1'),
        anfangsstand: const Value(-312.4),
        anfangsstandAm: Value(tag(2026, 1, 1)),
        geschlossenAm: Value(tag(2026, 6, 30)),
        hauptkonto: const Value(false),
        position: const Value(3),
      ));

  // Umbuchungen tragen die feste Kategorie; das Gegenkonto steht an beiden
  // Hälften eines Paars, die Abgänge vom Girokonto einmal mit, einmal ohne
  // Konto (leer heißt: Konto aus der Umstellung).
  Future<int> buchung(
    DateTime datum,
    String beschreibung,
    String typ,
    double betrag, {
    String kategorie = buchungskategorieUmbuchung,
    int? kontoId,
    int? gegenkontoId,
    String? vorherTyp,
    String? vorherKategorie,
  }) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: datum,
            beschreibung: beschreibung,
            kategorie: kategorie,
            typ: typ,
            betrag: betrag,
            kontoId: Value(kontoId),
            gegenkontoId: Value(gegenkontoId),
            vorherTyp: Value(vorherTyp),
            vorherKategorie: Value(vorherKategorie),
          ));
  await buchung(tag(2026, 2, 2), 'Ausgleich Karte alt', buchungstypUmbuchungAbgang, 312.40,
      kontoId: bestand,
      gegenkontoId: karte,
      vorherTyp: 'Ausgabe',
      vorherKategorie: 'Sonstiges');
  await buchung(tag(2026, 2, 2), 'Ausgleich vom Girokonto', buchungstypUmbuchungZugang, 312.40,
      kontoId: karte, gegenkontoId: bestand);
  await buchung(tag(2026, 7, 15), 'Übertrag auf Tagesgeld', buchungstypUmbuchungAbgang, 500.0,
      gegenkontoId: tagesgeld);
  await buchung(tag(2026, 7, 15), 'Übertrag vom Girokonto', buchungstypUmbuchungZugang, 500.0,
      kontoId: tagesgeld, gegenkontoId: bestand);
  final zinsen = await buchung(
      tag(2026, 7, 31), 'Zinsgutschrift Beispielbank', buchungstypEinnahme, 1.25,
      kategorie: 'Kapitalerträge', kontoId: tagesgeld);

  // Zahlungen: die erste Vertragszahlung beim Girokonto, dazu eine
  // Rückzahlung auf den ersten Kredit als Eingang.
  final vertragszahlung = await (db.select(db.zahlungen)
        ..where((z) => z.zahlungsart.equals(zahlungsartVertrag))
        ..orderBy([(z) => OrderingTerm(expression: z.id)])
        ..limit(1))
      .getSingle();
  await (db.update(db.zahlungen)..where((z) => z.id.equals(vertragszahlung.id)))
      .write(ZahlungenCompanion(kontoId: Value(bestand)));
  final kredit = await (db.select(db.kredite)
        ..orderBy([(k) => OrderingTerm(expression: k.id)])
        ..limit(1))
      .getSingle();
  await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
        datum: tag(2026, 9, 15),
        zahlungsart: zahlungsartKreditrate,
        zuordnung: kredit.name,
        betrag: 150.0,
        notiz: const Value('Rückzahlung zu viel gezahlter Rate'),
        gezahltVon: const Value(gezahltVonGemeinsam),
        kontoId: Value(bestand),
        zufluss: const Value(true),
      ));

  // Zwei Einlesevorgänge: einer mit allen Zählern und gemerkter Spaltenwahl,
  // einer ohne. Die Zähler sind feste Werte; gelesen = neu + bekannt +
  // vor_anfang + nach_schluss, vorgemerkt und die unlesbare Zeile daneben.
  final laufTagesgeld = await db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
        kontoId: tagesgeld,
        dateiname: const Value('umsaetze-tagesgeld-juli.csv'),
        eingelesenAm: tag(2026, 8, 2),
        von: tag(2026, 6, 30),
        bis: tag(2026, 7, 31),
        gelesen: const Value(5),
        neu: const Value(2),
        uebersprungen: const Value(1),
        vorgemerkt: const Value(1),
        vorAnfang: const Value(1),
        nachSchluss: const Value(1),
        bekannt: const Value(1),
        bankstand: const Value(5501.25),
        bankstandAm: Value(tag(2026, 7, 31)),
        importformat: const Value(
          '{"v":1,"kopf":true,"spalten":5,"datum":{"name":"buchungstag","nr":1},'
          '"betrag":{"name":"betrag","nr":1},"soll":null,"haben":null,'
          '"empfaenger":{"name":"empfänger","nr":1},'
          '"zweck":{"name":"verwendungszweck","nr":1},"status":null,"umkehren":false}',
        ),
      ));
  final giroEingelesen = vertragszahlung.datum.add(const Duration(days: 3));
  final laufGiro = await db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
        kontoId: bestand,
        dateiname: const Value('umsaetze-giro.csv'),
        eingelesenAm: giroEingelesen,
        von: vertragszahlung.datum,
        bis: vertragszahlung.datum,
        gelesen: const Value(1),
        bekannt: const Value(1),
      ));

  // Importverlauf: je Status eine Zeile.
  await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
        kontoId: tagesgeld,
        importlaufId: Value(laufTagesgeld),
        buchungstag: tag(2026, 7, 31),
        verwendungszweck: 'Zinsgutschrift Beispielbank',
        betrag: 1.25,
        status: 'übernommen',
        buchungId: Value(zinsen),
        verarbeitetAm: tag(2026, 8, 2),
      ));
  await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
        kontoId: bestand,
        importlaufId: Value(laufGiro),
        buchungstag: vertragszahlung.datum,
        verwendungszweck: 'Lastschrift ${vertragszahlung.zuordnung}',
        betrag: -vertragszahlung.betrag,
        status: 'erledigt',
        zahlungId: Value(vertragszahlung.id),
        verarbeitetAm: giroEingelesen,
      ));
  await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
        kontoId: tagesgeld,
        importlaufId: Value(laufTagesgeld),
        buchungstag: tag(2026, 7, 15),
        verwendungszweck: 'Übertrag vom Girokonto',
        betrag: 500.0,
        status: 'entfernt',
        verarbeitetAm: tag(2026, 8, 2),
      ));

  // Die erste Importzeile beim Tagesgeld, ausdrücklich mit dem Girokonto als
  // Gegenkonto und aus dem ersten Einlesevorgang.
  final importzeile = await (db.select(db.importzeilen)
        ..orderBy([(i) => OrderingTerm(expression: i.id)])
        ..limit(1))
      .getSingle();
  await (db.update(db.importzeilen)..where((i) => i.id.equals(importzeile.id)))
      .write(ImportzeilenCompanion(
    kontoId: Value(tagesgeld),
    gegenkontoManuell: Value(bestand),
    importlaufId: Value(laufTagesgeld),
  ));

  // Stichwörter: eines mit Gegenkonto, ein neues mit beiden Merkmalen. Der
  // Text des neuen kommt in keinem Umsatz vor.
  final haushaltsstichwort = await (db.select(db.stichworte)
        ..where((s) => s.ziel.equals('Haushaltsbuch'))
        ..orderBy([(s) => OrderingTerm(expression: s.position)])
        ..limit(1))
      .getSingle();
  await (db.update(db.stichworte)..where((s) => s.id.equals(haushaltsstichwort.id)))
      .write(StichworteCompanion(gegenkontoId: Value(tagesgeld)));
  final position = (await db.select(db.stichworte).get())
          .fold(0, (groesste, s) => s.position > groesste ? s.position : groesste) +
      1;
  const treuebonus = 'Gutschrift Beispielwerke Treuebonus';
  await db.into(db.stichworte).insert(StichworteCompanion.insert(
        position: position,
        stichwort: treuebonus,
        kategorie: 'Sonstiges',
        ziel: const Value('Haushaltsbuch'),
        nurText: const Value(true),
        keinUebertrag: const Value(true),
      ));
  final zwecke = [
    for (final i in await db.select(db.importzeilen).get()) i.verwendungszweck.toLowerCase(),
  ];
  expect(zwecke.where((z) => z.contains(treuebonus.toLowerCase())), isEmpty,
      reason: 'Der Text des neuen Stichworts darf in keinem Umsatz stehen');

  // Vermögen und Sparen: eine Position beim Tagesgeld, eine Sparrate und ein
  // Vertrag mit dem Tagesgeld als Zielkonto.
  final vermoegensposition = await (db.select(db.vermoegenspositionen)
        ..orderBy([(v) => OrderingTerm(expression: v.id)])
        ..limit(1))
      .getSingle();
  await (db.update(db.vermoegenspositionen)..where((v) => v.id.equals(vermoegensposition.id)))
      .write(VermoegenspositionenCompanion(kontoId: Value(tagesgeld)));
  await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
        bezeichnung: 'Sparrate Tagesgeld',
        kategorie: 'Sparen & Vorsorge',
        art: 'Fix',
        betrag: 200.0,
        intervall: 'monatlich',
        beginn: Value(tag(2026, 8, 1)),
        zielkontoId: Value(tagesgeld),
      ));
  await vertrag('Privathaftpflicht', VertraegeCompanion(zielkontoId: Value(tagesgeld)));

  // Abgleiche beim Tagesgeld im Juli und August.
  await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
        kontoId: tagesgeld,
        datum: tag(2026, 7, 31),
        kontostand: 5501.25,
        notiz: const Value('Auszug Juli'),
      ));
  await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
        kontoId: tagesgeld,
        datum: tag(2026, 8, 31),
        kontostand: 5501.25,
      ));

  // Summe laut Bank am 31.12.2026: Der Stand des Girokontos entsteht aus
  // seinen Bewegungen des Jahres; das Tagesgeld steht bei 5501,25 (5000 + 500
  // + 1,25), „Karte alt“ ist geschlossen und steht bei 0.
  final jahresbeginn = tag(2026, 1, 1);
  final jahresende = tag(2026, 12, 31);
  bool imJahr(DateTime d) => !d.isBefore(jahresbeginn) && !d.isAfter(jahresende);
  var giro = 1850.0;
  for (final b in await db.select(db.buchungen).get()) {
    if (kontoVon(b.kontoId, bestand) == bestand && imJahr(b.datum)) {
      giro += kontobewegungAusBuchung(b).betrag;
    }
  }
  for (final z in await db.select(db.zahlungen).get()) {
    if (kontoVon(z.kontoId, bestand) == bestand && imJahr(z.datum)) {
      giro += kontobewegungAusZahlung(z).betrag;
    }
  }
  giro = (giro * 100).round() / 100;
  const tagesgeldstand = 5501.25;
  const kartenstand = 0.0;
  await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
        kontoId: bestand,
        datum: jahresende,
        kontostand: giro,
      ));
  await db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
        kontoId: tagesgeld,
        datum: jahresende,
        kontostand: tagesgeldstand,
      ));

  // 2026 ist in den Beispieldaten das laufende Jahr und hat noch keine Zeile;
  // der Block legt sie abgeschlossen mit dem Kontostand aus den Konten an.
  final kontostandIst = ((giro + tagesgeldstand + kartenstand) * 100).round() / 100;
  await db.into(db.jahre).insert(JahreCompanion.insert(
        jahr: const Value(2026),
        einnahmen: 82400.0,
        ausgaben: 68150.0,
        gesamtvermoegen: 43800.0,
        schulden: 12950.0,
        standZum: Value(jahresende),
        abgeschlossenAm: Value(tag(2027, 1, 15)),
        kontostandQuelle: const Value('konten'),
        kontostandIst: Value(kontostandIst),
        notiz: const Value('Beispiel mit Konten'),
      ));
  final zeile2026 =
      await (db.select(db.jahre)..where((j) => j.jahr.equals(2026))).getSingle();
  final abgleiche = await (db.select(db.kontoabgleiche)
        ..where((a) => a.datum.equalsValue(jahresende)))
      .get();
  expect(abgleiche, hasLength(2));
  expect(
    zeile2026.kontostandIst,
    closeTo(abgleiche.fold(kartenstand, (summe, a) => summe + a.kontostand), 0.005),
  );

  // Termine: eine Reihe ohne Ende mit Notiz, eine mit Ende, ein abgehaktes
  // Vorkommen, ein Haken ohne Anlass und ein einmaliger Posten mit „bezahlt
  // am“ und tatsächlichem Betrag – je neue Spalte und Tabelle ein Wert.
  final tuev = await (db.select(db.termine)
        ..where((t) => t.termin.equals('Hauptuntersuchung (TÜV) Auto')))
      .getSingle();
  await (db.update(db.termine)..where((t) => t.id.equals(tuev.id))).write(
        const TermineCompanion(
          wiederholenMonate: Value(24),
          notiz: Value('Prüfstelle am Gewerbegebiet, ohne Termin'),
        ),
      );
  final rauchmelder = await db.into(db.termine).insert(TermineCompanion.insert(
        datum: tag(2026, 3, 1),
        termin: 'Rauchmelder prüfen',
        bereich: const Value('Wohnen'),
        wiederholenMonate: const Value(12),
        wiederholenBis: Value(tag(2030, 12, 31)),
        notiz: const Value('Ersatzbatterien im Flurschrank'),
      ));
  await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
        art: Terminart.eigener.name,
        kennung: Value('$rauchmelder'),
        anlass: const Value('2026-03-01'),
        erledigtAm: tag(2026, 3, 2),
        notiz: const Value('alle vier geprüft'),
        bezeichnung: 'Rauchmelder prüfen',
        bereich: 'Wohnen',
      ));
  await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
        art: Terminart.steuererklaerung.name,
        kennung: const Value('2025'),
        erledigtAm: tag(2026, 7, 20),
        bezeichnung: 'Steuererklärung 2025 (Pflichtabgabe)',
        bereich: 'Steuer',
      ));
  final nebenkosten = await (db.select(db.abrechnungen)
        ..where((a) => a.name.equals('Nebenkostenabrechnung')))
      .getSingle();
  await (db.update(db.abrechnungen)..where((a) => a.id.equals(nebenkosten.id))).write(
        AbrechnungenCompanion(
          bezahltAm: Value(tag(2026, 11, 20)),
          istBetrag: const Value(-238.9),
        ),
      );
  // Kündigungen 30 Tage vorher, Ablesungen gar nicht, eigene Termine nur am
  // Tag selbst.
  await db.setzeEinstellung(
      Einstellung.benachrichtigungJeGruppe, 'kuendigungen=30;ablesungen=aus;eigene=0');

  await _ergaenzeSteuererklaerungen(db);
  await _ergaenzeWohnungen(db);
}

/// Steuererklärungen, Angaben je Steuerjahr und Person, Vorauszahlungen und
/// Bewilligungen – direkt geschrieben, damit der Altstand nicht an den
/// Prüfungen der Repositories hängt. Keine Nummer ist fest angenommen.
Future<void> _ergaenzeSteuererklaerungen(AppDatenbank db) async {
  DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

  // Heute zwei eigene Erklärungen, 2026 noch eine gemeinsame.
  await db.setzeEinstellung(Einstellung.zusammenveranlagung, 'nein');
  await db.setzeEinstellung(Einstellung.haushaltsform, 'unverheiratet');

  // 2026: abgegeben, mit Bescheid, Nachzahlung und Vergleich zur Schätzung.
  final nachzahlung = await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
        name: 'Steuernachzahlung 2026',
        faelligAm: Value(tag(2027, 9, 24)),
        betrag: -312.45,
        quelle: const Value('Steuerbescheid vom 16.08.2027'),
        beruecksichtigen: const Value(true),
      ));
  await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
        steuerjahr: 2026,
        person: 'Gemeinsam',
        abgegebenAm: Value(tag(2027, 6, 14)),
        beratung: const Value(true),
        abgabepflicht: const Value('pflicht'),
        fristAbweichend: Value(tag(2027, 9, 30)),
        bescheidVom: Value(tag(2027, 8, 16)),
        zugangAm: Value(tag(2027, 8, 24)),
        bescheidErgebnis: const Value(-312.45),
        bescheidZve: const Value(61240),
        bescheidEinkommensteuer: const Value(9876),
        bescheidSoli: const Value(12.3),
        bescheidKirchensteuer: const Value(214.5),
        zahlbarBis: Value(tag(2027, 9, 24)),
        abrechnungId: Value(nachzahlung),
        schaetzungAm: Value(tag(2027, 6, 14)),
        schaetzungErgebnis: const Value(-280.1),
        schaetzungZve: const Value(61180),
        schaetzungEinkommensteuer: const Value(9858),
        schaetzungSoli: const Value(11.9),
        schaetzungKirchensteuer: const Value(213.9),
        schaetzungAbgeltungsteuer: const Value(48.2),
        schaetzungBereitsGezahlt: const Value(9851.9),
        schaetzungVorlaeufig: const Value(false),
        notiz: const Value('Per ELSTER'),
      ));
  // 2022: Person 2 gibt keine Erklärung ab. Für 2025 gibt es nur den Haken.
  await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
        steuerjahr: 2022,
        person: 'Person 2',
        keineErklaerungAm: Value(tag(2026, 11, 30)),
        abgabepflicht: const Value('freiwillig'),
      ));

  await db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
        steuerjahr: const Value(2026),
        form: 'zusammen',
        kinder: 1,
        status1: 'Arbeitnehmer',
        status2: 'Rentner mit Job',
        kirchensteuer1: true,
        kirchensteuer2: false,
        herkunft: 'abgabe',
        festgehaltenAm: tag(2027, 6, 14),
      ));
  await db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
        steuerjahr: const Value(2022),
        form: 'unverheiratet',
        kinder: 0,
        status1: 'Arbeitnehmer',
        status2: 'Nicht erwerbstätig',
        kirchensteuer1: true,
        kirchensteuer2: false,
        herkunft: 'bewusst',
        festgehaltenAm: tag(2026, 11, 30),
      ));

  await db.into(db.steuerpersonen).insert(SteuerpersonenCompanion.insert(
        steuerjahr: 2026,
        person: 'Person 1',
        steuerklasse: const Value('IV mit Faktor'),
        lohnersatz: const Value(1860),
        mehrereArbeitgeber: const Value(false),
        freibetrag: const Value(true),
        kapitalertraege: const Value(640.2),
        kapitalertragsteuer: const Value(32.01),
      ));
  await db.into(db.steuerpersonen).insert(SteuerpersonenCompanion.insert(
        steuerjahr: 2026,
        person: 'Person 2',
        steuerklasse: const Value('IV'),
      ));

  // Vorläufiger Lohn für 2027.
  await db.into(db.steuerangaben).insert(SteuerangabenCompanion.insert(
        steuerjahr: 2027,
        person: 'Person 1',
        bruttolohn: const Value(42000),
        vorlaeufig: const Value(true),
      ));

  // Die zweite Nebenkostenabrechnung, ihre Beträge nach § 35a als Belege
  // festgehalten – erhalten 2026, gewählt für das Steuerjahr 2025.
  final eckdaten = await db.update(db.nebenkosteneckdaten).write(NebenkosteneckdatenCompanion(
        abrechnungNr: const Value(2),
        paragraf35aFestgehaltenAm: Value(tag(2026, 11, 20)),
      ));
  expect(eckdaten, 1, reason: 'Eckdaten der Nebenkosten');
  const festgehalten = [
    (
      'Nebenkostenabrechnung – haushaltsnahe Dienstleistungen',
      'Haushaltsnahe Dienstleistungen',
      765.0,
    ),
    (
      'Nebenkostenabrechnung – Handwerkerleistungen',
      'Handwerkerleistungen (Arbeitskosten)',
      120.0,
    ),
  ];
  for (final (beschreibung, kategorie, betrag) in festgehalten) {
    await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: tag(2026, 10, 15),
          beschreibung: beschreibung,
          steuerkategorie: kategorie,
          person: const Value('Gemeinsam'),
          betrag: betrag,
          herkunft: const Value('nebenkosten'),
          nebenkostenNr: const Value(2),
          zeitraumVon: Value(tag(2025, 1, 1)),
          zeitraumBis: Value(tag(2025, 12, 31)),
          steuerjahr: const Value(2025),
        ));
  }

  // Ein Beleg aus einer Buchung und ein vorhandener, der jetzt auf seine
  // Vertragszahlung zeigt – so zählt nichts doppelt. `getSingle` verlangt
  // jeweils genau einen Treffer.
  final drogerie = await (db.select(db.buchungen)
        ..where((b) => b.beschreibung.equals('Drogerie') & b.datum.equalsValue(tag(2026, 11, 18))))
      .getSingle();
  await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
        datum: tag(2026, 11, 18),
        beschreibung: 'Drogerie',
        steuerkategorie: 'Krankheitskosten',
        person: const Value('Person 1'),
        betrag: 91.15,
        herkunft: const Value('buchung'),
        buchungId: Value(drogerie.id),
      ));
  final beitrag = await (db.select(db.zahlungen)
        ..where((z) =>
            z.zahlungsart.equals(zahlungsartVertrag) &
            z.zuordnung.equals('Privathaftpflicht') &
            z.datum.equalsValue(tag(2026, 7, 1)) &
            z.betrag.equals(65)))
      .getSingle();
  final haftpflicht = await (db.select(db.steuerbelege)
        ..where((s) =>
            s.beschreibung.equals('Privathaftpflicht') &
            s.datum.equalsValue(tag(2026, 7, 1)) &
            s.betrag.equals(65)))
      .getSingle();
  await (db.update(db.steuerbelege)..where((s) => s.id.equals(haftpflicht.id)))
      .write(SteuerbelegeCompanion(
    herkunft: const Value('zahlung'),
    zahlungId: Value(beitrag.id),
  ));

  final eltern = await (db.update(db.personen)..where((p) => p.person.equals('Person 1')))
      .write(const PersonenCompanion(elterneigenschaft: Value(true)));
  expect(eltern, 1, reason: 'Person 1');

  // Zwei Vorauszahlungen am selben Tag: die laufende mit ihrer Ausgabe und
  // eine nachträglich festgesetzte.
  final ausgabe = await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
        bezeichnung: 'Vorauszahlung Einkommensteuer',
        kategorie: 'Sonstiges',
        art: 'Fix',
        betrag: 275,
        intervall: 'vierteljährlich',
        beginn: Value(tag(2027, 3, 10)),
      ));
  await db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
        steuerjahr: 2027,
        person: 'Person 1',
        faelligAm: tag(2027, 3, 10),
        einkommensteuer: const Value(250),
        soli: const Value(5),
        kirchensteuer: const Value(20),
        bezahltAm: Value(tag(2027, 3, 9)),
        ausgabeId: Value(ausgabe),
        notiz: const Value('laut Bescheid'),
      ));
  await db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
        steuerjahr: 2027,
        person: 'Person 1',
        faelligAm: tag(2027, 3, 10),
        einkommensteuer: const Value(50),
      ));

  // Wohngeld bewilligt und als Einnahme erfasst, Kinderzuschlag nur beantragt.
  final einnahme = await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
        bezeichnung: 'Wohngeld',
        kategorie: 'Kindergeld & Zuschüsse',
        betrag: 180,
        intervall: 'monatlich',
        beginn: Value(tag(2027, 1, 1)),
        ende: Value(tag(2027, 12, 31)),
      ));
  await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
        art: 'wohngeld',
        von: Value(tag(2027, 1, 1)),
        bis: Value(tag(2027, 12, 31)),
        betragMonat: const Value(180),
        beantragtAm: Value(tag(2026, 11, 5)),
        bescheidVom: Value(tag(2026, 12, 1)),
        einnahmeId: Value(einnahme),
        notiz: const Value('Wohngeldstelle, Zimmer 12'),
      ));
  await db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
        art: 'kinderzuschlag',
        beantragtAm: Value(tag(2026, 11, 20)),
      ));
}

/// Drei Wohnungen, vier Abrechnungen mit einer Berichtigung und jede neue
/// Angabe an Zählern, Posten, Renten, Verträgen und Ausgaben. Alles davon ist
/// 2025 vorbei, bezahlt oder ohne Abrechnungsjahr: Steuer, Fälligkeiten und
/// das jüngste Ergebnis der Nebenkosten bleiben die der Finanzmappe.
Future<void> _ergaenzeWohnungen(AppDatenbank db) async {
  DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

  final miete = await (db.select(db.ausgaben)..where((a) => a.bezeichnung.equals('Warmmiete')))
      .getSingle();
  final stromvertrag =
      await (db.select(db.vertraege)..where((v) => v.name.equals('Strom'))).getSingle();
  final zinsen = await (db.select(db.einnahmen)
        ..where((e) => e.bezeichnung.equals('Zinsen & Dividenden')))
      .getSingle();
  final altersrente = await (db.select(db.einnahmen)
        ..where((e) => e.bezeichnung.equals('Altersrente Petra (netto vor Steuer)')))
      .getSingle();

  final wohnung = await ersteWohnung(db);
  await (db.update(db.objekte)..where((o) => o.id.equals(wohnung))).write(ObjekteCompanion(
    eingezogenAm: Value(tag(2020, 3, 1)),
    zahlungAusgabeId: Value(miete.id),
  ));
  final ferienhaus = await db.into(db.objekte).insert(ObjekteCompanion.insert(
        name: 'Ferienhaus',
        wohnform: const Value('Eigentumswohnung'),
        wohnflaeche: const Value(54),
        quote: const Value(0.5),
        meaEigen: const Value(84),
        meaGesamt: const Value(1000),
        selbstBewohnt: const Value(false),
        position: const Value(2),
        zahlungVertragId: Value(stromvertrag.id),
      ));
  await db.into(db.objekte).insert(ObjekteCompanion.insert(
        name: 'Frühere Wohnung',
        nebenkostenPauschale: const Value(true),
        beendetAm: Value(tag(2020, 2, 29)),
        position: const Value(3),
      ));

  await _ergaenzeAbrechnungen(db, wohnung: wohnung, ferienhaus: ferienhaus);

  // Strom im Ferienhaus: drei Zählwerke, am Vertrag, mit dem Anteil am
  // Eigentum.
  final strom = await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: 'Strom – Ferienhaus',
        medium: 'Strom',
        zaehlernummer: const Value('S9-4410276'),
        einheit: const Value('kWh'),
        standBeiBeginn: const Value(3210),
        objektId: Value(ferienhaus),
        ableseintervallTage: const Value(0),
        mitQuote: const Value(true),
        vertragId: Value(stromvertrag.id),
        vertragsart: const Value('sondervertrag'),
        anzahlZaehlwerke: const Value(3),
        zaehlwerkName: const Value('Tag'),
        zaehlwerk2Name: const Value('Nacht'),
        zaehlwerk3Name: const Value('Wochenende'),
        standBeiBeginn2: const Value(1640),
        standBeiBeginn3: const Value(240),
      ));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: strom,
        datum: tag(2025, 8, 31),
        stand: 4100,
        ablesart: const Value('versorger'),
        stand2: const Value(2050),
        stand3: const Value(310),
      ));
  await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
        zaehlerId: strom,
        datum: tag(2025, 11, 30),
        stand: 4390.5,
        notiz: const Value('Zählerwechsel'),
        neuerStand: const Value(2),
        ablesart: const Value('selbst'),
        stand2: const Value(2168.2),
        neuerStand2: const Value(1.5),
        stand3: const Value(341.7),
        neuerStand3: const Value(0.5),
      ));
  final strompreis = await db.into(db.preisstaende).insert(PreisstaendeCompanion.insert(
        zaehlerId: strom,
        gueltigAb: tag(2025, 1, 1),
        anbieter: const Value('Stadtwerke Musterstadt'),
        tarif: const Value('Strom Zeitfenster'),
        abschlagMonat: const Value(52),
        abschlaegeJahr: const Value(11),
        mitgeteiltAm: Value(tag(2024, 11, 18)),
      ));
  const stromteile = [
    ('Arbeitspreis Tag', 'einheit', 0.3312, 1, null),
    ('Arbeitspreis Nacht', 'einheit', 0.2689, 2, null),
    ('Arbeitspreis Wochenende', 'einheit', 0.2541, 3, null),
    ('Umlage', 'einheit', 0.0157, null, true),
    ('Grundpreis', 'jahr', 132.0, null, null),
  ];
  for (final (position, (bezeichnung, art, betrag, zaehlwerk, ohneAbzug))
      in stromteile.indexed) {
    await db.into(db.preisbestandteile).insert(PreisbestandteileCompanion.insert(
          preisstandId: strompreis,
          position: position,
          bezeichnung: bezeichnung,
          art: art,
          betrag: betrag,
          zaehlwerk: Value(zaehlwerk),
          ohneAbzugszaehler: Value(ohneAbzug),
        ));
  }
  // 572 € Abschläge gegen 531,60 € Kosten sind 40,40 € Guthaben, davon gehört
  // dem Haushalt die Hälfte.
  await db.into(db.zaehlerabrechnungen).insert(ZaehlerabrechnungenCompanion.insert(
        zaehlerId: strom,
        von: tag(2024, 9, 1),
        bis: tag(2025, 8, 31),
        anfangsstand: 3210,
        endstand: 4100,
        kosten: const Value(531.6),
        abschlaege: const Value(572),
        quote: const Value(0.5),
        rechnungAm: Value(tag(2025, 9, 22)),
        erhaltenAm: Value(tag(2025, 9, 25)),
        zahlungsziel: Value(tag(2025, 10, 15)),
        guthabenVerwendung: const Value('ausgezahlt'),
        co2MengeKg: const Value(498.2),
        co2Kosten: const Value(22.4),
        anfangsstand2: const Value(1640),
        endstand2: const Value(2050),
        anfangsstand3: const Value(240),
        endstand3: const Value(310),
      ));
  await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
        name: 'Jahresabrechnung Strom – Ferienhaus',
        faelligAm: Value(tag(2025, 10, 15)),
        betrag: 20.2,
        quelle: const Value('Rechnung vom 22.09.2025'),
        bezahltAm: Value(tag(2025, 10, 14)),
        istBetrag: const Value(20.2),
        herkunft: const Value('zaehler'),
        herkunftKennung: Value('$strom/2025-08-31'),
        herkunftBetrag: const Value(20.2),
        herkunftFaelligAm: Value(tag(2025, 10, 15)),
      ));

  // Ein abgeschlossener Gaszähler, eine Einspeisung und ein Gartenzähler hinter
  // dem Kaltwasser.
  await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: 'Gas – Ferienhaus',
        medium: 'Gas',
        einheit: const Value('m³'),
        objektId: Value(ferienhaus),
        abgeschlossenAm: Value(tag(2025, 12, 31)),
        ableseintervallTage: const Value(60),
        verbrauchsprofil: const Value('heizung'),
        anteilGleichmaessig: const Value(0.18),
        ausgabeId: Value(miete.id),
        eichungBis: Value(tag(2029, 12, 31)),
      ));
  await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: 'Solar – Ferienhaus',
        medium: 'Strom',
        einheit: const Value('kWh'),
        objektId: Value(ferienhaus),
        ableseintervallTage: const Value(0),
        richtung: const Value('einspeisung'),
        einnahmeId: Value(zinsen.id),
      ));
  final kaltwasser = await (db.select(db.zaehler)..where((z) => z.name.equals('Kaltwasser')))
      .getSingle();
  await db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: 'Garten',
        medium: 'Wasser',
        einheit: const Value('m³'),
        objektId: Value(wohnung),
        ableseintervallTage: const Value(0),
        hauptzaehlerId: Value(kaltwasser.id),
        unterzaehlerArt: const Value('abzug'),
        eichjahr: const Value(2021),
      ));

  // Neue Angaben an Zeilen, die es schon gibt.
  final gas = await (db.update(db.zaehler)..where((z) => z.name.equals('Gas Einliegerwohnung')))
      .write(const ZaehlerCompanion(co2WeitereGeraete: Value(true), co2Gewerblich: Value(false)));
  expect(gas, 1, reason: 'Gas Einliegerwohnung');
  final lieferung = await db.update(db.lieferungen).write(LieferungenCompanion(
        rechnungAm: Value(tag(2026, 10, 14)),
        co2MengeKg: const Value(5320),
        co2Kosten: const Value(319.2),
      ));
  expect(lieferung, 1, reason: 'Lieferung');
  final rente = await (db.update(db.rentenangaben)..where((r) => r.person.equals('Person 2')))
      .write(RentenangabenCompanion(
    gesetzlicheEinnahmeId: Value(altersrente.id),
    betriebsEinnahmeId: Value(altersrente.id),
    privateEinnahmeId: Value(altersrente.id),
  ));
  expect(rente, 1, reason: 'Rente von Person 2');
  await (db.update(db.vertraege)..where((v) => v.id.equals(stromvertrag.id)))
      .write(VertraegeCompanion(objektId: Value(wohnung)));
  await (db.update(db.ausgaben)..where((a) => a.id.equals(miete.id)))
      .write(AusgabenCompanion(objektId: Value(wohnung)));

  await db.setzeEinstellung(Einstellung.nebenkostenHoechsteNr, '5');
  await db.setzeEinstellung(Einstellung.zaehlerObjekt, '$wohnung');
  await db.setzeEinstellung(Einstellung.heizungMonatsanteile, '175;150;130;80;40;35;30;80;120;160');
  await db.setzeEinstellung(Einstellung.vorschlaegeAusgeblendet, 'nebenkosten/3');
}

/// Zur vorhandenen Abrechnung drei für 2024: eine Hausgeldabrechnung, ihre
/// Berichtigung und eine der gemieteten Wohnung bei Aus- und Einzug. Die
/// vorhandene bleibt, wie eine Umstellung sie zurücklässt.
Future<void> _ergaenzeAbrechnungen(
  AppDatenbank db, {
  required int wohnung,
  required int ferienhaus,
}) async {
  DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);
  final von = Value(tag(2024, 1, 1));
  final bis = Value(tag(2024, 12, 31));

  // 900 € Vorschüsse, davon 180 € für die Rücklage, gegen 672 € Verwaltung
  // sind 48 € Überdeckung. Das Dach zahlt die Rücklage.
  await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
        id: const Value(3),
        wohnform: const Value('Eigentumswohnung'),
        von: von,
        bis: bis,
        erhaltenAm: Value(tag(2025, 4, 30)),
        wohnflaeche: const Value(54),
        wohnflaecheHaus: const Value(648),
        einheiten: const Value(12),
        abrechnungNr: const Value(3),
        objektId: Value(ferienhaus),
        art: const Value('hausgeld'),
        abrechnungVom: Value(tag(2025, 4, 15)),
        zahlungsziel: Value(tag(2025, 6, 2)),
        beglichenAm: Value(tag(2025, 6, 2)),
        beschlussAm: Value(tag(2025, 5, 15)),
        faelligLautBeschluss: Value(tag(2025, 6, 2)),
        vorauszahlungSumme: const Value(900),
        vorauszahlungAngerechnet: const Value(880),
        vorauszahlungRuecklage: const Value(180),
        ergebnisLautAbrechnung: const Value(48),
        quote: const Value(0.5),
        mitQuote: const Value(true),
        meaEigen: const Value(84),
        meaGesamt: const Value(1000),
        paragraf35aGetragenHaushaltsnah: const Value(84),
        paragraf35aGetragenHandwerker: const Value(60.5),
      ));
  await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
        id: const Value(4),
        wohnform: const Value('Eigentumswohnung'),
        von: von,
        bis: bis,
        wohnflaeche: const Value(54),
        wohnflaecheHaus: const Value(648),
        einheiten: const Value(12),
        abrechnungNr: const Value(4),
        objektId: Value(ferienhaus),
        art: const Value('hausgeld'),
        berichtigtId: const Value(3),
        abrechnungVom: Value(tag(2025, 9, 1)),
        beglichenAm: Value(tag(2025, 11, 20)),
        beschlussAm: Value(tag(2025, 10, 20)),
        ergebnisLautAbrechnung: const Value(36.5),
        quote: const Value(0.5),
        meaEigen: const Value(84),
        meaGesamt: const Value(1000),
      ));
  // Zehn von zwölf Monaten: 1.300 € Vorauszahlung gegen 1.180 € Heizung und
  // 83,33 € für den Stellplatz sind 36,67 € Guthaben.
  await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
        id: const Value(5),
        von: von,
        bis: bis,
        erhaltenAm: Value(tag(2025, 10, 15)),
        wohnflaeche: const Value(85),
        wohnflaecheHaus: const Value(640),
        personen: const Value(3),
        personenHaus: const Value(19),
        einheiten: const Value(8),
        vorauszahlungMonat: const Value(130),
        abrechnungNr: const Value(5),
        objektId: Value(wohnung),
        art: const Value('beides'),
        abrechnungVom: Value(tag(2025, 10, 9)),
        ergebnisLautAbrechnung: const Value(36.67),
        nutzungVon: Value(tag(2024, 2, 1)),
        nutzungBis: Value(tag(2024, 11, 30)),
        zeitanteilArt: const Value('monate'),
        einwendungAm: Value(tag(2025, 10, 20)),
        einwendungNotiz: const Value('Stellplatz doppelt berechnet'),
        erledigtAm: Value(tag(2025, 11, 3)),
        erledigtNotiz: const Value('Berichtigung nicht nötig'),
        einsichtVerlangtAm: Value(tag(2025, 10, 21)),
        einsichtGenommenAm: Value(tag(2025, 10, 28)),
        verbrauchsanteilHeizung: const Value(70),
        verbrauchsanteilWarmwasser: const Value(60),
        verbrauchGeschaetzt: const Value(false),
        kuerzungNichtNachVerbrauch: const Value(false),
        kuerzungNichtFernablesbar: const Value(true),
        kuerzungOhneInformation: const Value(true),
        co2MengeKg: const Value(9450),
        co2Kosten: const Value(425.25),
        co2AnteilGenannt: const Value(true),
        co2StufeGenannt: const Value(false),
        co2GrundlagenGenannt: const Value(true),
      ));

  await db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
        kostenart: 'Verwaltung',
        schluessel: 'Miteigentumsanteile',
        kostenHaus: const Value(8000),
        eckdatenId: const Value(3),
        katalog: const Value('verwaltung'),
        anteilLautAbrechnung: const Value(672),
      ));
  await db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
        kostenart: 'Erneuerung Dach',
        schluessel: 'Miteigentumsanteile',
        kostenHaus: const Value(12500),
        eckdatenId: const Value(3),
        katalog: const Value('instandhaltung'),
        teil: const Value('aus_ruecklage'),
      ));
  await db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
        kostenart: 'Heizung laut Ablesedienst',
        betrkv: const Value('§ 2 Nr. 4'),
        schluessel: 'Direkt / Verbrauch',
        kostenHaus: const Value(1180),
        eckdatenId: const Value(5),
        katalog: const Value('nr4'),
        zeitanteil: const Value('voll'),
        heizkosten: const Value(true),
      ));
  await db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
        kostenart: 'Reinigung der Stellplätze',
        betrkv: const Value('§ 2 Nr. 9'),
        schluessel: 'Eigener Schlüssel',
        kostenHaus: const Value(2400),
        eckdatenId: const Value(5),
        katalog: const Value('nr9'),
        eigenerWert: const Value(1),
        gesamtwert: const Value(24),
        massEinheit: const Value('Stellplätze'),
        anteilLautAbrechnung: const Value(83.33),
        zeitanteil: const Value('anteilig'),
      ));
}
