// Die Check-Liste der Zuschüsse für das Planjahr 2026, Zeile für Zeile mit
// festen Werten: Was sich für 2026 nicht ändern soll, fällt hier auf.
import 'dart:math' as math;

import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rentenplanung.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeld.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

/// Wortlaut der Zeile „Kindergeld“, wenn es unter den Einnahmen steht und wenn
/// nicht. Er steht nur hier, damit ein neuer Wortlaut keine Liste berührt.
const _kindergeldErfasst = '✔ in den Einnahmen erfasst';
const _kindergeldFehlt = '● nicht erfasst – bitte prüfen';

/// Eine Zeile der Check-Liste: Leistung, Status mit Zeichen, Betrag im Monat
/// und im Jahr, ob der Status als „zusätzlich möglich“ zählt und womit.
typedef _Zeile = (String, String, double?, double?, bool, double);

typedef _Einnahme = ({String bezeichnung, String kategorie, double monatlich});

const _gehalt = 'Gehalt';
const _zuschuss = 'Kindergeld & Zuschüsse';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

/// Arbeitslohn mit einbehaltener Steuer und Beiträgen.
Personenangaben _lohn(double brutto) => Personenangaben(
      bruttolohn: brutto,
      lohnsteuer: 500,
      rvArbeitnehmer: 1674,
      rvArbeitgeber: 1674,
      krankenversicherung: 1500,
      pflegeversicherung: 350,
    );

/// Jahrgang 1950, seit 2016 in Rente.
Personenangaben _rentner(double rente, {double betriebsrente = 0}) => Personenangaben(
      status: 'Rentner',
      regelaltersrenteAb: tag(2015, 12, 1),
      rentenbeginn: tag(2016, 1, 1),
      gesetzlicheRente: rente,
      betriebsrente: betriebsrente,
    );

Steuerbeleg _beleg(String kategorie, double betrag, [Belegperson wer = Belegperson.person1]) =>
    Steuerbeleg(
      datum: tag(2026, 4, 9),
      beschreibung: kategorie,
      kategorie: kategorie,
      person: wer,
      betrag: betrag,
    );

/// Die Prüfung eines Haushalts mit den gelieferten Werten für 2026, auf
/// demselben Weg wie in der App: über Steuerschätzung und Rentenplanung.
Zuschusspruefung _pruefe({
  required Zuschusseingaben eingaben,
  Steuerform form = Steuerform.zusammen,
  Personenangaben person1 = const Personenangaben(),
  Personenangaben person2 = const Personenangaben(),
  int kinder = 0,
  List<Steuerbeleg> belege = const [],
  List<_Einnahme> einnahmen = const [],
}) {
  final parameter = Parametersatz.ausSeed(2026, steuerparameter2026);
  Renteneingaben rente(Personenangaben p) => Renteneingaben(
        geburtsdatum: p.rentenbeginn == null ? null : tag(1950, 7, 14),
        status: p.status,
        abweichenderRentenbeginn: p.rentenbeginn,
        gesetzlicheRente: p.gesetzlicheRente,
        betriebsrente: p.betriebsrente,
      );
  return Zuschusspruefung.berechne(
    eingaben: eingaben,
    grundlagen: Zuschussgrundlagen.aus(
      steuer: Steuerschaetzung.berechne(
        haushalt: Haushaltsangaben(steuerjahr: 2026, form: form, kinder: kinder),
        person1: person1,
        person2: person2,
        belege: belege,
        parameter: parameter,
      ),
      rente: Rentenplanung.berechne(
        person1: rente(person1),
        person2: rente(person2),
        stichtag: tag(2026, 12, 3),
        kinder: kinder,
        parameter: parameter,
      ),
      personenstatus: (person1.status, person2.status),
      einnahmen: [
        for (final e in einnahmen)
          (kategorie: e.kategorie, bezeichnung: e.bezeichnung, monatlich: e.monatlich),
      ],
      riesterjahre: {
        for (final b in belege)
          if (b.kategorie == kategorieRiester) b.datum.year,
      },
      kredite: const [],
    ),
    parameter: parameter,
  );
}

Map<String, Object?> _kennzahlen(Zuschusspruefung p) => {
      'zusaetzlichMoeglich': p.zusaetzlichMoeglich,
      'hatEinkommen': p.hatEinkommen,
      'haushaltsmitglieder': p.haushaltsmitglieder,
      'belastung': p.belastung,
      'jahreseinkommen Person 1': p.person1.jahreseinkommen,
      'jahreseinkommen Person 2': p.person2.jahreseinkommen,
      'freibetraege': p.freibetraege,
      'gesamteinkommen': p.gesamteinkommen,
      'wohngeld Status': p.wohngeld.status.bezeichnung,
      'wohngeld Betrag': p.wohngeld.betrag,
      'wohngeld ungerundet': p.wohngeld.ungerundet,
      'wohngeld M': p.wohngeld.m,
      'wohngeld Y': p.wohngeld.y,
      'wohngeld Einkommensgrenze': p.wohngeld.einkommensgrenze,
      'szenario Status': p.szenario.status.bezeichnung,
      'szenario Einkommen': p.szenario.einkommen,
      'szenario Betrag': p.szenario.betrag,
      'unterkunftskosten': p.unterkunftskosten,
      'erwerbseinkommen': p.erwerbseinkommen,
      'nettoeinkommen': p.grundlagen.nettoeinkommen,
      'elternbedarf': p.elternbedarf,
      'kinderzuschlag': p.kinderzuschlag,
      'mindesteinkommenErreicht': p.mindesteinkommenErreicht,
      'bedarfGrundsicherung': p.bedarfGrundsicherung,
      'rentenNetto': p.grundlagen.rentenNetto,
    };

void _erwarte(
  Zuschusspruefung p, {
  required List<_Zeile> zeilen,
  required Map<String, Object?> kennzahlen,
}) {
  final ist = <_Zeile>[
    for (final z in p.zeilen)
      (
        z.leistung.bezeichnung,
        z.statustext,
        z.monat,
        z.jahr,
        z.status.zusaetzlich,
        z.zusaetzlich,
      ),
  ];
  expect(ist, hasLength(zeilen.length));
  for (final (i, soll) in zeilen.indexed) {
    expect(ist[i], soll, reason: 'Zeile ${i + 1}');
  }
  expect(_kennzahlen(p), kennzahlen);
}

void main() {
  group('Check-Liste für 2026', () {
    test('die Beispieldaten der Mappe', () {
      _erwarte(
        zuschusspruefungAus(Finanzmappe.laden()),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Kindergeld', _kindergeldErfasst, 259.0, 3108.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '✖ nur mit Wohngeld/KiZ', null, null,
            false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 39.583333333333336, 475.0, true,
            39.583333333333336),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '✖ Bedarf gedeckt', 0.0, 0.0, false, 0.0),
          ('Grundrentenzuschlag', 'automatisch', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 51.25,
          'hatEinkommen': true,
          'haushaltsmitglieder': 3,
          'belastung': 1200.0,
          'jahreseinkommen Person 1': 38491.74,
          'jahreseinkommen Person 2': 31478.4,
          'freibetraege': 0.0,
          'gesamteinkommen': 5830.845,
          'wohngeld Status': 'Einkommen zu hoch',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -1782.5932110383346,
          'wohngeld M': 856.8,
          'wohngeld Y': 5830.845,
          'wohngeld Einkommensgrenze': 2551.2034949182525,
          'szenario Status': 'Einkommen zu hoch',
          'szenario Einkommen': 3188.7,
          'szenario Betrag': 0.0,
          'unterkunftskosten': 950.0,
          'erwerbseinkommen': 6983.333333333333,
          'nettoeinkommen': 6780.193333333334,
          'elternbedarf': 1778.6666666666665,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 2162.0,
          'rentenNetto': 3166.0299999999997,
        },
      );
    });

    test('eine Person mit hohen Werbungskosten bekommt 351 € Wohngeld', () {
      _erwarte(
        _pruefe(
          form: Steuerform.allein,
          person1: _lohn(18000),
          belege: [_beleg('Arbeitsmittel', 3000)],
          einnahmen: const [(bezeichnung: 'Gehalt', kategorie: _gehalt, monatlich: 1250)],
          eingaben: const Zuschusseingaben(
            mietenstufe: 'IV',
            erwachsene: 1,
            bruttokaltmiete: 550,
            heizkosten: 80,
            szenarioMitglieder: 1,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 351.0, 4212.0, true, 351.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 14.583333333333334, 175.0, true,
            14.583333333333334),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1193.0, 14316.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 371.41666666666663,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 10500.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 875.0,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 351.0,
          'wohngeld ungerundet': 351.30045612500004,
          'wohngeld M': 640.6,
          'wohngeld Y': 875.0,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 571.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 1500.0,
          'nettoeinkommen': 1250.0,
          'elternbedarf': 1193.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1193.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('zwei Personen mit zwei Löhnen', () {
      _erwarte(
        _pruefe(
          person1: _lohn(18000),
          person2: _lohn(12000),
          einnahmen: const [
            (bezeichnung: 'Gehalt Markus', kategorie: _gehalt, monatlich: 1250),
            (bezeichnung: 'Gehalt Petra', kategorie: _gehalt, monatlich: 850.5),
          ],
          eingaben: const Zuschusseingaben(
            mietenstufe: 'IV',
            bruttokaltmiete: 700,
            heizkosten: 95.5,
            szenarioEinkommen: 1100,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 240.0, 2880.0, true, 240.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 29.166666666666668, 350.0, true,
            29.166666666666668),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 246.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1807.5, 21690.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 280.83333333333337,
          'hatEinkommen': true,
          'haushaltsmitglieder': 2,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 11739.0,
          'jahreseinkommen Person 2': 7538.999999999999,
          'freibetraege': 0.0,
          'gesamteinkommen': 1606.5,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 240.0,
          'wohngeld ungerundet': 239.8952201260001,
          'wohngeld M': 786.4,
          'wohngeld Y': 1606.5,
          'wohngeld Einkommensgrenze': 2079.243095593591,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 1100.0,
          'szenario Betrag': 469.0,
          'unterkunftskosten': 700.0,
          'erwerbseinkommen': 2500.0,
          'nettoeinkommen': 2100.5,
          'elternbedarf': 1807.5,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1807.5,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Familie mit zwei Kindern, niedrigem Lohn und Kindergeld', () {
      _erwarte(
        _pruefe(
          person1: _lohn(24000),
          kinder: 2,
          einnahmen: const [
            (bezeichnung: 'Gehalt', kategorie: _gehalt, monatlich: 1700),
            (bezeichnung: 'Kindergeld', kategorie: _zuschuss, monatlich: 518),
          ],
          eingaben: const Zuschusseingaben(
            mietenstufe: 'III',
            bruttokaltmiete: 800,
            heizkosten: 150,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 767.0, 9204.0, true, 767.0),
          ('Kindergeld', _kindergeldErfasst, 518.0, 6216.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '● möglich – KiZ-Lotse prüfen', 498.15, 5977.799999999999, true,
            498.15),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '● möglich', null, null, true, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 79.16666666666667, 950.0, true,
            79.16666666666667),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 246.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1962.0, 23544.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 1355.9833333333336,
          'hatEinkommen': true,
          'haushaltsmitglieder': 4,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 15938.999999999998,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 1328.2499999999998,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 767.0,
          'wohngeld ungerundet': 766.81806816675,
          'wohngeld M': 997.8,
          'wohngeld Y': 1328.2499999999998,
          'wohngeld Einkommensgrenze': 3451.5176467367423,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 586.0,
          'unterkunftskosten': 800.0,
          'erwerbseinkommen': 2000.0,
          'nettoeinkommen': 1700.0,
          'elternbedarf': 1487.0,
          'kinderzuschlag': 498.15,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1962.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Mindesteinkommen nicht erreicht und keine Wohnkosten eingetragen', () {
      _erwarte(
        _pruefe(
          person1: _lohn(8400),
          kinder: 2,
          einnahmen: const [
            (bezeichnung: 'Gehalt', kategorie: _gehalt, monatlich: 650),
            (bezeichnung: 'Kindergeld', kategorie: _zuschuss, monatlich: 518),
          ],
          eingaben: const Zuschusseingaben(mietenstufe: 'III'),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', 'Wohnkosten fehlen', 0.0, 0.0, false, 0.0),
          ('Kindergeld', _kindergeldErfasst, 518.0, 6216.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '✖ Mindesteinkommen nicht erreicht', 594.0, 7128.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '● möglich', null, null, true, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 79.16666666666667, 950.0, true,
            79.16666666666667),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 246.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1012.0, 12144.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 90.83333333333334,
          'hatEinkommen': true,
          'haushaltsmitglieder': 4,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 5019.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 418.25,
          'wohngeld Status': 'Wohnkosten fehlen',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': 132.819584788,
          'wohngeld M': 197.8,
          'wohngeld Y': 1132.0,
          'wohngeld Einkommensgrenze': 2105.0606325102103,
          'szenario Status': 'Wohnkosten fehlen',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 0.0,
          'unterkunftskosten': 0.0,
          'erwerbseinkommen': 700.0,
          'nettoeinkommen': 650.0,
          'elternbedarf': 1012.0,
          'kinderzuschlag': 594.0,
          'mindesteinkommenErreicht': false,
          'bedarfGrundsicherung': 1012.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Einkommen zu hoch für alles', () {
      _erwarte(
        _pruefe(
          person1: _lohn(95000),
          person2: _lohn(80000),
          kinder: 1,
          einnahmen: const [
            (bezeichnung: 'Gehalt Markus', kategorie: _gehalt, monatlich: 5000),
            (bezeichnung: 'Gehalt Petra', kategorie: _gehalt, monatlich: 4200),
            (bezeichnung: 'Kindergeld', kategorie: _zuschuss, monatlich: 259),
          ],
          eingaben: const Zuschusseingaben(
            mietenstufe: 'VI',
            bruttokaltmiete: 1500,
            heizkosten: 200,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Kindergeld', _kindergeldErfasst, 259.0, 3108.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '✖ nur mit Wohngeld/KiZ', null, null,
            false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 54.166666666666664, 650.0, true,
            54.166666666666664),
          ('Arbeitnehmersparzulage (VL)', '✖ Einkommen zu hoch', null, 246.0, false, 0.0),
          ('Wohnungsbauprämie', '✖ Einkommen zu hoch', 11.666666666666666, 140.0, false, 0.0),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 2712.0, 32544.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 54.166666666666664,
          'hatEinkommen': true,
          'haushaltsmitglieder': 3,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 65639.0,
          'jahreseinkommen Person 2': 55139.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 10064.833333333334,
          'wohngeld Status': 'Einkommen zu hoch',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -5505.184569726972,
          'wohngeld M': 1086.8,
          'wohngeld Y': 10064.833333333334,
          'wohngeld Einkommensgrenze': 2677.7003810312876,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 755.0,
          'unterkunftskosten': 1500.0,
          'erwerbseinkommen': 14583.333333333334,
          'nettoeinkommen': 9200.0,
          'elternbedarf': 2145.333333333333,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 2712.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Riester-Vertrag und vermögenswirksame Leistungen, eine Person über den Grenzen', () {
      _erwarte(
        _pruefe(
          form: Steuerform.unverheiratet,
          person1: _lohn(68000),
          person2: _lohn(34000),
          kinder: 1,
          belege: [_beleg('Riester-Beiträge', 1200, Belegperson.person2)],
          einnahmen: const [
            (bezeichnung: 'Gehalt Markus', kategorie: _gehalt, monatlich: 3600),
            (bezeichnung: 'Gehalt Petra', kategorie: _gehalt, monatlich: 2050),
            (bezeichnung: 'Kindergeld', kategorie: _zuschuss, monatlich: 259),
          ],
          eingaben: const Zuschusseingaben(
            mietenstufe: 'II',
            bruttokaltmiete: 900,
            heizkosten: 120,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Kindergeld', _kindergeldErfasst, 259.0, 3108.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '✖ nur mit Wohngeld/KiZ', null, null,
            false, 0.0),
          ('Riester-Zulagen', '✔ genutzt', 54.166666666666664, 650.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '● möglich für eine Person', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich für eine Person', 5.833333333333333, 70.0, true,
            5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 2032.0, 24384.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 5.833333333333333,
          'hatEinkommen': true,
          'haushaltsmitglieder': 3,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 46739.0,
          'jahreseinkommen Person 2': 22939.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 5806.5,
          'wohngeld Status': 'Einkommen zu hoch',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -1711.2064345547496,
          'wohngeld M': 786.8,
          'wohngeld Y': 5806.5,
          'wohngeld Einkommensgrenze': 2503.239676652985,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 536.0,
          'unterkunftskosten': 900.0,
          'erwerbseinkommen': 8500.0,
          'nettoeinkommen': 5650.0,
          'elternbedarf': 1692.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 2032.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Wohngeld knapp über dem Mindestbetrag', () {
      _erwarte(
        _knapp(27610),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 11.0, 132.0, true, 11.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 14.583333333333334, 175.0, true,
            14.583333333333334),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1113.0, 13356.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 31.416666666666668,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 18466.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 1538.8333333333333,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 11.0,
          'wohngeld ungerundet': 10.988121341833407,
          'wohngeld M': 640.6,
          'wohngeld Y': 1538.8333333333333,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 564.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 2300.8333333333335,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1113.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1113.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Wohngeld, das erst gerundet den Mindestbetrag von 10 € erreicht', () {
      _erwarte(
        _knapp(27650),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 10.0, 120.0, true, 10.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 14.583333333333334, 175.0, true,
            14.583333333333334),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1113.0, 13356.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 30.416666666666668,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 18494.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 1541.1666666666667,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 10.0,
          'wohngeld ungerundet': 9.719012491500086,
          'wohngeld M': 640.6,
          'wohngeld Y': 1541.1666666666667,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 564.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 2304.1666666666665,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1113.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1113.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Wohngeld knapp unter dem Mindestbetrag', () {
      _erwarte(
        _knapp(27660),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '● knapp darüber – Antrag prüfen', 0.0, 0.0, true, 0.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 14.583333333333334, 175.0, true,
            14.583333333333334),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1113.0, 13356.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 20.416666666666668,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 18501.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 1541.75,
          'wohngeld Status': 'knapp darüber – Antrag prüfen',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': 9.401655449750029,
          'wohngeld M': 640.6,
          'wohngeld Y': 1541.75,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 564.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 2305.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1113.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1113.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('elf Personen und 1 € Miete', () {
      _erwarte(
        _pruefe(
          person1: _lohn(12000),
          kinder: 9,
          einnahmen: const [
            (bezeichnung: 'Gehalt', kategorie: _gehalt, monatlich: 900),
            (bezeichnung: 'Kindergeld', kategorie: _zuschuss, monatlich: 2331),
          ],
          eingaben: const Zuschusseingaben(mietenstufe: 'IV', bruttokaltmiete: 1),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 426.0, 5112.0, true, 426.0),
          ('Kindergeld', _kindergeldErfasst, 2331.0, 27972.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '● möglich – KiZ-Lotse prüfen', 2673.0, 32076.0, true, 2673.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '● möglich', null, null, true, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 254.16666666666666, 3050.0, true,
            254.16666666666666),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 246.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1013.0, 12156.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 3364.833333333333,
          'hatEinkommen': true,
          'haushaltsmitglieder': 11,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 7538.999999999999,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 628.2499999999999,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 426.0,
          'wohngeld ungerundet': 425.86484118,
          'wohngeld M': 392.0,
          'wohngeld Y': 2717.0,
          'wohngeld Einkommensgrenze': 5725.496089263118,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 86.0,
          'unterkunftskosten': 1.0,
          'erwerbseinkommen': 1000.0,
          'nettoeinkommen': 900.0,
          'elternbedarf': 1012.1818181818181,
          'kinderzuschlag': 2673.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1013.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('alleinerziehend mit einem Kind und Freibeträgen', () {
      _erwarte(
        _pruefe(
          form: Steuerform.allein,
          person1: _lohn(14400),
          kinder: 1,
          einnahmen: const [
            (bezeichnung: 'Gehalt', kategorie: _gehalt, monatlich: 1010.4),
            (bezeichnung: 'Kindergeld', kategorie: _zuschuss, monatlich: 259),
          ],
          eingaben: const Zuschusseingaben(
            mietenstufe: 'V',
            erwachsene: 1,
            bruttokaltmiete: 620,
            heizkosten: 70,
            alleinerziehend: true,
            schwerbehinderte: 1,
            unterhalt: 600,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 625.0, 7500.0, true, 625.0),
          ('Kindergeld', _kindergeldErfasst, 259.0, 3108.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '● möglich – KiZ-Lotse prüfen', 250.92000000000002, 3011.04,
            true, 250.92000000000002),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '● möglich', null, null, true, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 39.583333333333336, 475.0, true,
            39.583333333333336),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '✔ in Steuerklasse II / Erklärung', null,
            4260.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1253.0, 15036.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 921.3366666666668,
          'hatEinkommen': true,
          'haushaltsmitglieder': 2,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 9219.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 3720.0,
          'gesamteinkommen': 458.25,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 625.0,
          'wohngeld ungerundet': 624.801952049,
          'wohngeld M': 762.6,
          'wohngeld Y': 679.0,
          'wohngeld Einkommensgrenze': 2064.9343216847037,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 625.0,
          'unterkunftskosten': 620.0,
          'erwerbseinkommen': 1200.0,
          'nettoeinkommen': 1010.4,
          'elternbedarf': 908.0,
          'kinderzuschlag': 250.92000000000002,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1253.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Rentnerpaar im Eigenheim, der Bedarf ist gedeckt', () {
      _erwarte(
        _pruefe(
          person1: _rentner(1800, betriebsrente: 250),
          person2: _rentner(1100),
          eingaben: const Zuschusseingaben(
            mietenstufe: 'III',
            heizkosten: 180,
            wohnform: wohnformEigenheim,
            wohnflaeche: 100,
            zinsen: 120,
            tilgung: 200,
            grundsteuer: 600,
            verwaltungskosten: 25,
            kalteNebenkosten: 140,
            szenarioWohnform: wohnformEigenheim,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '–', 0.0, 0.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '–', null, 0.0, false, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '✖ Bedarf gedeckt', 0.0, 0.0, false, 0.0),
          ('Grundrentenzuschlag', 'automatisch', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)',
            '● prüfen – vor Auftragsvergabe beantragen', null, null, true, 0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '● möglich bei Sanierung', null, null,
            true, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 11.666666666666666,
          'hatEinkommen': true,
          'haushaltsmitglieder': 2,
          'belastung': 695.0,
          'jahreseinkommen Person 1': 22048.2,
          'jahreseinkommen Person 2': 11788.2,
          'freibetraege': 0.0,
          'gesamteinkommen': 2819.7000000000003,
          'wohngeld Status': 'Einkommen zu hoch',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -380.94919382560005,
          'wohngeld M': 718.4,
          'wohngeld Y': 2819.7000000000003,
          'wohngeld Einkommensgrenze': 2036.7081898376302,
          'szenario Status': 'Einkommen zu hoch',
          'szenario Einkommen': 2819.7,
          'szenario Betrag': 0.0,
          'unterkunftskosten': 335.0,
          'erwerbseinkommen': 0.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1527.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': false,
          'bedarfGrundsicherung': 1527.0,
          'rentenNetto': 2774.45,
        },
      );
    });

    test('Rente unter dem Bedarf, aber keine Wohnkosten eingetragen', () {
      _erwarte(
        _pruefe(
          form: Steuerform.allein,
          person1: _rentner(500),
          eingaben: const Zuschusseingaben(mietenstufe: 'III', erwachsene: 1),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', 'Wohnkosten fehlen', 0.0, 0.0, false, 0.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '–', 0.0, 0.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '–', null, 0.0, false, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '● prüfen – Sozialamt', 127.75, 1533.0, true, 127.75),
          ('Grundrentenzuschlag', 'automatisch', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '● bei Grundsicherung möglich', null, null, true, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 133.58333333333334,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 5308.2,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 442.34999999999997,
          'wohngeld Status': 'Wohnkosten fehlen',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': 70.49058367110001,
          'wohngeld M': 110.4,
          'wohngeld Y': 442.34999999999997,
          'wohngeld Einkommensgrenze': 807.7276041058062,
          'szenario Status': 'Wohnkosten fehlen',
          'szenario Einkommen': 434.7,
          'szenario Betrag': 0.0,
          'unterkunftskosten': 0.0,
          'erwerbseinkommen': 0.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 563.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': false,
          'bedarfGrundsicherung': 563.0,
          'rentenNetto': 435.25,
        },
      );
    });

    test('eine Jahresrente unter dem Pauschbetrag neben anderen Einkünften', () {
      _erwarte(
        _pruefe(
          person1: _rentner(8),
          person2: _rentner(2000),
          eingaben: const Zuschusseingaben(
            mietenstufe: 'IV',
            bruttokaltmiete: 700,
            sonstigeEinkuenfte1: 1200,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 108.0, 1296.0, true, 108.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '–', 0.0, 0.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '–', null, 0.0, false, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '✖ Bedarf gedeckt', 0.0, 0.0, false, 0.0),
          ('Grundrentenzuschlag', 'automatisch', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 119.66666666666667,
          'hatEinkommen': true,
          'haushaltsmitglieder': 2,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 1074.6000000000001,
          'jahreseinkommen Person 2': 21508.2,
          'freibetraege': 0.0,
          'gesamteinkommen': 1881.8999999999999,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 108.0,
          'wohngeld ungerundet': 107.86806905800016,
          'wohngeld M': 786.4,
          'wohngeld Y': 1881.8999999999999,
          'wohngeld Einkommensgrenze': 2079.243095593591,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 1791.9,
          'szenario Betrag': 152.0,
          'unterkunftskosten': 700.0,
          'erwerbseinkommen': 0.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1712.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': false,
          'bedarfGrundsicherung': 1712.0,
          'rentenNetto': 1747.96,
        },
      );
    });

    test('Rentner mit Job, der Lohn ist ganz steuerfrei', () {
      _erwarte(
        _zurMiete(_rentnerMitJob(24000)),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '–', 0.0, 0.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '–', null, 0.0, false, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1113.0, 13356.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 5.833333333333333,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 21600.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 1800.0,
          'wohngeld Status': 'Einkommen zu hoch',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -134.23314739999998,
          'wohngeld M': 640.6,
          'wohngeld Y': 1800.0,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 564.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 2000.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1113.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1113.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Rentner mit Job, der Lohn ist nur zum Teil steuerfrei', () {
      _erwarte(
        _zurMiete(_rentnerMitJob(30000)),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '–', 0.0, 0.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '–', null, 0.0, false, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1113.0, 13356.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 5.833333333333333,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 25893.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 2157.75,
          'wohngeld Status': 'Einkommen zu hoch',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -343.5483160782499,
          'wohngeld M': 640.6,
          'wohngeld Y': 2157.75,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 564.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 2500.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1113.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1113.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('ein Lohn unter dem Pauschbetrag für Werbungskosten', () {
      _erwarte(
        _zurMiete(const Personenangaben(bruttolohn: 1000)),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 571.0, 6852.0, true, 571.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 14.583333333333334, 175.0, true,
            14.583333333333334),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1113.0, 13356.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 591.4166666666667,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 0.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 0.0,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 571.0,
          'wohngeld ungerundet': 571.173676852,
          'wohngeld M': 640.6,
          'wohngeld Y': 396.0,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 564.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 83.33333333333333,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1113.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': false,
          'bedarfGrundsicherung': 1113.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Wohngeld knapp darüber, Grundsicherung im Alter möglich', () {
      _erwarte(
        _pruefe(
          form: Steuerform.allein,
          person1: _rentner(1800),
          eingaben: const Zuschusseingaben(
            mietenstufe: 'IV',
            erwachsene: 1,
            bruttokaltmiete: 1200,
            heizkosten: 100,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '● knapp darüber – Antrag prüfen', 0.0, 0.0, true, 0.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '–', 0.0, 0.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '–', null, 0.0, false, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '● prüfen – Sozialamt', 296.0999999999999, 3553.199999999999,
            true, 296.0999999999999),
          ('Grundrentenzuschlag', 'automatisch', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '● bei Grundsicherung möglich', null, null, true, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 301.9333333333332,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 19348.2,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 1612.3500000000001,
          'wohngeld Status': 'knapp darüber – Antrag prüfen',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -29.243412439250015,
          'wohngeld M': 640.6,
          'wohngeld Y': 1612.3500000000001,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 1604.7,
          'szenario Betrag': 241.0,
          'unterkunftskosten': 1200.0,
          'erwerbseinkommen': 0.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1863.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': false,
          'bedarfGrundsicherung': 1863.0,
          'rentenNetto': 1566.9,
        },
      );
    });

    test('ein Riester-Beleg aus dem Vorjahr genügt', () {
      _erwarte(
        _zurMiete(
          _lohn(42000),
          belege: [
            Steuerbeleg(
              datum: tag(2025, 11, 20),
              beschreibung: 'Riester-Beiträge',
              kategorie: 'Riester-Beiträge',
              person: Belegperson.person1,
              betrag: 1200,
            ),
          ],
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '✔ genutzt', 14.583333333333334, 175.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 123.0, true, 0.0),
          ('Wohnungsbauprämie', '✖ Einkommen zu hoch', 5.833333333333333, 70.0, false, 0.0),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1113.0, 13356.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '–', null, null, false, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 0.0,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 28539.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 2378.25,
          'wohngeld Status': 'Einkommen zu hoch',
          'wohngeld Betrag': 0.0,
          'wohngeld ungerundet': -478.5426745947499,
          'wohngeld M': 640.6,
          'wohngeld Y': 2378.25,
          'wohngeld Einkommensgrenze': 1540.6501351022173,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 564.0,
          'unterkunftskosten': 550.0,
          'erwerbseinkommen': 3500.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1113.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1113.0,
          'rentenNetto': 0.0,
        },
      );
    });
  });

  group('Fälle, deren Ergebnis sich mit den neuen Regeln geändert hat', () {
    test('Rentnerhaushalt: Von Wohngeld und Grundsicherung im Alter zählt nur das Wohngeld', () {
      _erwarte(
        _pruefe(
          form: Steuerform.allein,
          person1: _rentner(1000),
          eingaben: const Zuschusseingaben(
            mietenstufe: 'IV',
            erwachsene: 1,
            bruttokaltmiete: 450,
            heizkosten: 70,
          ),
        ),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ entweder – oder mit Grundsicherung', 290.0, 3480.0, true,
            290.0),
          ('Kindergeld', '–', 0.0, 0.0, false, 0.0),
          ('Kinderzuschlag (KiZ)', '–', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '–', null, null, false, 0.0),
          ('Riester-Zulagen', '–', 0.0, 0.0, false, 0.0),
          ('Arbeitnehmersparzulage (VL)', '–', null, 0.0, false, 0.0),
          ('Wohnungsbauprämie', '● möglich', 5.833333333333333, 70.0, true, 5.833333333333333),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '● entweder – oder mit Wohngeld', 212.5, 2550.0, true, 0.0),
          ('Grundrentenzuschlag', 'automatisch', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '● bei Grundsicherung möglich', null, null, true, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 295.8333333333333,
          'hatEinkommen': true,
          'haushaltsmitglieder': 1,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 10708.2,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 892.35,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 290.0,
          'wohngeld ungerundet': 290.1823048085999,
          'wohngeld M': 560.4,
          'wohngeld Y': 892.35,
          'wohngeld Einkommensgrenze': 1492.2687238534845,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 884.7,
          'szenario Betrag': 408.0,
          'unterkunftskosten': 450.0,
          'erwerbseinkommen': 0.0,
          'nettoeinkommen': 0.0,
          'elternbedarf': 1083.0,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': false,
          'bedarfGrundsicherung': 1083.0,
          'rentenNetto': 870.5,
        },
      );
    });

    test('Kindergeld: Die Kategorie allein genügt nicht, wenn die Einnahme Wohngeld heißt', () {
      _erwarte(
        _mitEinnahme((bezeichnung: 'Wohngeld', kategorie: _zuschuss, monatlich: 180)),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 88.0, 1056.0, true, 88.0),
          ('Kindergeld', _kindergeldFehlt, 259.0, 3108.0, true, 259.0),
          ('Kinderzuschlag (KiZ)', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '● möglich', null, null, true, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 54.166666666666664, 650.0, true,
            54.166666666666664),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 246.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1992.0, 23904.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 412.83333333333337,
          'hatEinkommen': true,
          'haushaltsmitglieder': 3,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 28539.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 2378.25,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 88.0,
          'wohngeld ungerundet': 87.7089039710626,
          'wohngeld M': 856.8,
          'wohngeld Y': 2378.25,
          'wohngeld Einkommensgrenze': 2551.2034949182525,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 586.0,
          'unterkunftskosten': 850.0,
          'erwerbseinkommen': 3500.0,
          'nettoeinkommen': 2600.0,
          'elternbedarf': 1665.3333333333335,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1992.0,
          'rentenNetto': 0.0,
        },
      );
    });

    test('Kindergeld: Die Bezeichnung allein genügt nicht', () {
      _erwarte(
        _mitEinnahme((bezeichnung: 'Kindergeld', kategorie: 'Sonstiges', monatlich: 259)),
        zeilen: const [
          ('Wohngeld / Lastenzuschuss', '✔ Anspruch wahrscheinlich', 88.0, 1056.0, true, 88.0),
          ('Kindergeld', _kindergeldFehlt, 259.0, 3108.0, true, 259.0),
          ('Kinderzuschlag (KiZ)', '✖ Einkommen zu hoch', 0.0, 0.0, false, 0.0),
          ('Bildung & Teilhabe / Kita-Gebührenbefreiung', '● möglich', null, null, true, 0.0),
          ('Riester-Zulagen', '● möglich – Vertrag nötig', 54.166666666666664, 650.0, true,
            54.166666666666664),
          ('Arbeitnehmersparzulage (VL)', '● möglich', null, 246.0, true, 0.0),
          ('Wohnungsbauprämie', '● möglich', 11.666666666666666, 140.0, true, 11.666666666666666),
          ('Entlastungsbetrag Alleinerziehende (Steuer)', '–', null, 0.0, false, 0.0),
          ('Grundsicherung im Alter', '–', 1992.0, 23904.0, false, 0.0),
          ('Grundrentenzuschlag', '–', null, null, false, 0.0),
          ('Rundfunkbeitrag-Befreiung', '✖ nur bei Sozialleistungen', null, null, false, 0.0),
          ('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)', '–', null, null, false,
            0.0),
          ('Steuerbonus energetische Sanierung (§ 35c EStG)', '–', null, null, false, 0.0),
          ('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)', '● vor Ort prüfen', null, null,
            true, 0.0),
        ],
        kennzahlen: const {
          'zusaetzlichMoeglich': 412.83333333333337,
          'hatEinkommen': true,
          'haushaltsmitglieder': 3,
          'belastung': 0.0,
          'jahreseinkommen Person 1': 28539.0,
          'jahreseinkommen Person 2': 0.0,
          'freibetraege': 0.0,
          'gesamteinkommen': 2378.25,
          'wohngeld Status': 'Anspruch wahrscheinlich',
          'wohngeld Betrag': 88.0,
          'wohngeld ungerundet': 87.7089039710626,
          'wohngeld M': 856.8,
          'wohngeld Y': 2378.25,
          'wohngeld Einkommensgrenze': 2551.2034949182525,
          'szenario Status': 'Anspruch wahrscheinlich',
          'szenario Einkommen': 0.0,
          'szenario Betrag': 586.0,
          'unterkunftskosten': 850.0,
          'erwerbseinkommen': 3500.0,
          'nettoeinkommen': 2600.0,
          'elternbedarf': 1665.3333333333335,
          'kinderzuschlag': 0.0,
          'mindesteinkommenErreicht': true,
          'bedarfGrundsicherung': 1992.0,
          'rentenNetto': 0.0,
        },
      );
    });
  });

  group('Bescheid, Schätzung und andere Leistungen', () {
    // Je Leistung die drei Ausgänge der Schätzung. Beim Wohngeld und bei der
    // Grundsicherung ist die jeweils andere nicht möglich, damit es kein
    // Entweder–oder gibt.
    final faelle = {
      Leistung.wohngeld: {
        Zuschussstatus.anspruch: _haushalt(lohn: 18000, miete: 550),
        Zuschussstatus.nein: _haushalt(lohn: 90000, miete: 550),
        Zuschussstatus.entfaellt: _haushalt(lohn: 18000, miete: 0),
      },
      Leistung.kinderzuschlag: {
        Zuschussstatus.moeglich: _haushalt(lohn: 90000, kinder: 1),
        Zuschussstatus.nein: _haushalt(lohn: 90000, kinder: 1, netto: 9000),
        Zuschussstatus.entfaellt: _haushalt(lohn: 90000),
      },
      Leistung.grundsicherung: {
        Zuschussstatus.moeglich: _haushalt(lohn: 90000, rentenNetto: 500),
        Zuschussstatus.nein: _haushalt(lohn: 90000, rentenNetto: 5000),
        Zuschussstatus.entfaellt: _haushalt(lohn: 90000),
      },
    };
    const arten = {
      Leistung.wohngeld: Bewilligungsart.wohngeld,
      Leistung.kinderzuschlag: Bewilligungsart.kinderzuschlag,
      Leistung.grundsicherung: Bewilligungsart.grundsicherungAlter,
    };
    // Was die Leistung ausschließt, wie der Status es nennt und die Hinweise für
    // laufend und künftig.
    const andere = {
      Leistung.wohngeld: [
        (
          Bewilligungsart.grundsicherungsgeld,
          'Grundsicherung',
          Zeilenhinweis.grundsicherungsgeldLaeuft,
          Zeilenhinweis.grundsicherungsgeldKuenftig,
        ),
        (
          Bewilligungsart.grundsicherungAlter,
          'Grundsicherung',
          Zeilenhinweis.grundsicherungLaeuft,
          Zeilenhinweis.grundsicherungKuenftig,
        ),
      ],
      Leistung.kinderzuschlag: [
        (
          Bewilligungsart.grundsicherungsgeld,
          'Grundsicherung',
          Zeilenhinweis.grundsicherungsgeldLaeuft,
          Zeilenhinweis.grundsicherungsgeldKuenftig,
        ),
      ],
      Leistung.grundsicherung: [
        (
          Bewilligungsart.wohngeld,
          'Wohngeld',
          Zeilenhinweis.wohngeldLaeuft,
          Zeilenhinweis.wohngeldKuenftig,
        ),
      ],
    };
    final lagen = {
      null: null,
      Bescheidstand.laeuft: 'bewilligt bis 31.12.2027',
      Bescheidstand.kuenftig: 'bewilligt ab 31.12.2027',
      Bescheidstand.beantragt: 'beantragt am 31.12.2027',
      Bescheidstand.endetVorher: 'bewilligt bis 31.12.2027',
      Bescheidstand.abgelaufen: 'abgelaufen am 31.12.2027',
      Bescheidstand.ohneZeitraum: 'Bescheid vom 31.12.2027',
    };
    final ab = tag(2027, 6, 1);

    for (final MapEntry(key: leistung, value: ausgaenge) in faelle.entries) {
      for (final MapEntry(key: geschaetzt, value: haushalt) in ausgaenge.entries) {
        test('${leistung.bezeichnung}, geschätzt ${geschaetzt.name}: jede Lage, jeder Ausschluss',
            () {
          final schaetzung = haushalt().zeile(leistung);
          expect(schaetzung.status, geschaetzt);
          expect(schaetzung.schaetzung, isNull);
          final moeglich = geschaetzt.zusaetzlich;
          if (moeglich) expect(schaetzung.zusaetzlich, greaterThan(0));

          for (final MapEntry(key: stand, value: lagetext) in lagen.entries) {
            final bewilligt =
                stand == Bescheidstand.laeuft || stand == Bescheidstand.kuenftig;
            final eigener = stand == null
                ? null
                : Zeilenbescheid(
                    stand: stand,
                    monat: bewilligt ? 180 : null,
                    datum: tag(2027, 12, 31),
                  );
            for (final (art, name, laufend, kuenftig, wirkung) in [
              (null, '', null, null, null),
              for (final (art, name, laufend, kuenftig) in andere[leistung]!)
                for (final wirkung in [Bescheidstand.laeuft, Bescheidstand.kuenftig])
                  (art, name, laufend, kuenftig, wirkung),
            ]) {
              final grund = 'Lage ${stand?.name}, ${art?.name} ${wirkung?.name}';
              final z = haushalt(bescheide: {
                arten[leistung]!: ?eigener,
                ?art: ?(wirkung == null ? null : Zeilenbescheid(stand: wirkung, datum: ab)),
              }).zeile(leistung);

              if (bewilligt) {
                expect((z.status, z.text), (Zuschussstatus.bezogen, lagetext), reason: grund);
                expect((z.monat, z.jahr, z.zusaetzlich), (180, null, 0), reason: grund);
                expect((z.hinweis, z.schaetzung?.status), (null, geschaetzt), reason: grund);
                continue;
              }
              final gestrichen = moeglich && wirkung == Bescheidstand.laeuft;
              expect(z.status, gestrichen ? Zuschussstatus.nein : geschaetzt, reason: grund);
              expect(
                z.text,
                lagetext ??
                    (gestrichen ? 'in der Regel nicht neben $name' : schaetzung.text),
                reason: grund,
              );
              expect((z.monat, z.jahr), (schaetzung.monat, schaetzung.jahr), reason: grund);
              expect(z.zusaetzlich, gestrichen ? 0 : schaetzung.zusaetzlich, reason: grund);
              expect(
                (z.hinweis, z.hinweisAb),
                switch (wirkung) {
                  Bescheidstand.laeuft when moeglich => (laufend, null),
                  Bescheidstand.kuenftig when moeglich => (kuenftig, ab),
                  _ => (null, null),
                },
                reason: grund,
              );
              expect(z.bescheid, same(eigener), reason: grund);
            }
          }
        });
      }
    }

    test('laufend geht vor künftig, Grundsicherungsgeld vor Grundsicherung im Alter', () {
      Zeilenhinweis? hinweis(Bescheidstand geld, Bescheidstand alter) =>
          _haushalt(lohn: 18000, miete: 550)(bescheide: {
            Bewilligungsart.grundsicherungsgeld: Zeilenbescheid(stand: geld, datum: ab),
            Bewilligungsart.grundsicherungAlter: Zeilenbescheid(stand: alter, datum: ab),
          }).zeile(Leistung.wohngeld).hinweis;
      const laeuft = Bescheidstand.laeuft;
      const kuenftig = Bescheidstand.kuenftig;
      expect(hinweis(laeuft, laeuft), Zeilenhinweis.grundsicherungsgeldLaeuft);
      expect(hinweis(kuenftig, laeuft), Zeilenhinweis.grundsicherungLaeuft);
      expect(hinweis(kuenftig, kuenftig), Zeilenhinweis.grundsicherungsgeldKuenftig);
      expect(hinweis(Bescheidstand.beantragt, kuenftig), Zeilenhinweis.grundsicherungKuenftig);
      expect(hinweis(Bescheidstand.abgelaufen, Bescheidstand.endetVorher), isNull);
    });

    test('ein Bescheid ohne Betrag: kein Betrag, auch nicht der geschätzte', () {
      final z = _haushalt(lohn: 18000, miete: 550)(bescheide: {
        Bewilligungsart.wohngeld:
            Zeilenbescheid(stand: Bescheidstand.laeuft, datum: tag(2027, 12, 31)),
      }).zeile(Leistung.wohngeld);
      expect((z.monat, z.jahr, z.zusaetzlich, z.schaetzung!.monat), (null, null, 0, 351));
    });

    test('Wohngeld und Kinderzuschlag zählen zusammen', () {
      final p = _haushalt(lohn: 18000, miete: 550, kinder: 1)();
      expect(paarwirkung(Bewilligungsart.wohngeld, Bewilligungsart.kinderzuschlag),
          Paarwirkung.nebeneinander);
      expect(p.zeile(Leistung.wohngeld).zusaetzlich, greaterThan(0));
      expect(p.zeile(Leistung.kinderzuschlag).zusaetzlich, greaterThan(0));
      expect(p.entwederOder, isFalse);
    });

    test('laufendes Grundsicherungsgeld streicht Wohngeld und Kinderzuschlag, mehr nicht', () {
      final haushalt = _haushalt(lohn: 18000, miete: 550, kinder: 1);
      final vorher = haushalt();
      final p = haushalt(bescheide: {
        Bewilligungsart.grundsicherungsgeld:
            Zeilenbescheid(stand: Bescheidstand.laeuft, monat: 900, datum: tag(2027, 3, 31)),
      });
      for (final leistung in [Leistung.wohngeld, Leistung.kinderzuschlag]) {
        expect(p.zeile(leistung).status, Zuschussstatus.nein);
      }
      expect(
        p.zusaetzlichMoeglich,
        closeTo(
          vorher.zusaetzlichMoeglich - vorher.wohngeld.betrag - vorher.kinderzuschlag,
          1e-9,
        ),
      );
      expect(p.zeile(Leistung.bildungTeilhabe).statustext, '● möglich');
      expect(p.zeile(Leistung.sozialtarife).statustext, '● vor Ort prüfen');
      expect(p.zeilen, hasLength(14));
      expect(p.laufende.single.$1, Bewilligungsart.grundsicherungsgeld);
    });

    test('Bildung & Teilhabe und Sozialtarife folgen auch einem laufenden Bescheid', () {
      (String, String) folge(int kinder, Map<Bewilligungsart, Bescheidstand> stand) {
        final p = _haushalt(lohn: 90000, kinder: kinder, netto: 9000)(bescheide: {
          for (final MapEntry(:key, :value) in stand.entries)
            key: Zeilenbescheid(stand: value, datum: ab),
        });
        return (
          p.zeile(Leistung.bildungTeilhabe).statustext,
          p.zeile(Leistung.sozialtarife).statustext,
        );
      }

      const laeuft = Bescheidstand.laeuft;
      const wohngeld = Bewilligungsart.wohngeld;
      const kiz = Bewilligungsart.kinderzuschlag;
      expect(folge(1, {}), ('✖ nur mit Wohngeld/KiZ', '–'));
      expect(folge(1, {wohngeld: laeuft}), ('● möglich', '● vor Ort prüfen'));
      expect(folge(1, {kiz: laeuft}), ('● möglich', '● vor Ort prüfen'));
      expect(folge(1, {wohngeld: Bescheidstand.kuenftig, kiz: Bescheidstand.beantragt}),
          ('✖ nur mit Wohngeld/KiZ', '–'));
      // Ohne Kind in der Steuer setzt nur der Kinderzuschlag eines voraus.
      expect(folge(0, {kiz: laeuft}), ('● möglich', '● vor Ort prüfen'));
      expect(folge(0, {wohngeld: laeuft}), ('–', '● vor Ort prüfen'));
      expect(folge(1, {Bewilligungsart.grundsicherungAlter: laeuft}),
          ('✖ nur mit Wohngeld/KiZ', '–'));
    });

    test('was läuft, steht in fester Reihenfolge; Künftiges und Beantragtes fehlt', () {
      final p = _haushalt(lohn: 0)(bescheide: {
        for (final art in Bewilligungsart.values.reversed)
          art: Zeilenbescheid(stand: Bescheidstand.laeuft, datum: ab),
      });
      expect([for (final (art, _) in p.laufende) art], Bewilligungsart.values);
      final keine = _haushalt(lohn: 0)(bescheide: {
        Bewilligungsart.wohngeld: Zeilenbescheid(stand: Bescheidstand.kuenftig, datum: ab),
        Bewilligungsart.kinderzuschlag:
            Zeilenbescheid(stand: Bescheidstand.beantragt, datum: ab),
      });
      expect(keine.laufende, isEmpty);
    });
  });

  test('welche Leistungen es nebeneinander gibt, unabhängig von der Reihenfolge', () {
    const wohngeld = Bewilligungsart.wohngeld;
    const kiz = Bewilligungsart.kinderzuschlag;
    const geld = Bewilligungsart.grundsicherungsgeld;
    const alter = Bewilligungsart.grundsicherungAlter;
    for (final (a, b, wirkung) in const [
      (wohngeld, geld, Paarwirkung.ausgeschlossen),
      (wohngeld, alter, Paarwirkung.ausgeschlossen),
      (kiz, geld, Paarwirkung.ausgeschlossen),
      (wohngeld, kiz, Paarwirkung.nebeneinander),
      (kiz, alter, Paarwirkung.ohneRegel),
      (geld, alter, Paarwirkung.ohneRegel),
    ]) {
      expect((paarwirkung(a, b), paarwirkung(b, a)), (wirkung, wirkung), reason: '$a, $b');
    }
    for (final art in Bewilligungsart.values) {
      expect(paarwirkung(art, art), Paarwirkung.ohneRegel);
    }
  });

  group('Wohngeld oder Grundsicherung im Alter', () {
    // 351 € Wohngeld; der Bedarf ohne Heizkosten ist 563 € + 550 €.
    const bedarf = 1113.0;
    Zuschusspruefung mit(double grundsicherung, [Map<Bewilligungsart, Zeilenbescheid>? b]) =>
        _haushalt(lohn: 18000, miete: 550, rentenNetto: bedarf - grundsicherung)(
          bescheide: b ?? const {},
        );
    (double, double) zaehlt(Zuschusspruefung p) => (
          p.zeile(Leistung.wohngeld).zusaetzlich,
          p.zeile(Leistung.grundsicherung).zusaetzlich,
        );

    for (final (fall, betrag, erwartet, hinweise) in const [
      (
        'das Wohngeld ist höher',
        350.0,
        (351.0, 0.0),
        (Zeilenhinweis.entwederOderGezaehlt, Zeilenhinweis.entwederOderNichtGezaehlt),
      ),
      (
        'beide sind gleich hoch',
        351.0,
        (351.0, 0.0),
        (Zeilenhinweis.entwederOderGleich, Zeilenhinweis.entwederOderGleich),
      ),
      (
        'die Grundsicherung ist höher',
        352.0,
        (0.0, 352.0),
        (Zeilenhinweis.entwederOderNichtGezaehlt, Zeilenhinweis.entwederOderGezaehlt),
      ),
    ]) {
      test('$fall: Nur eine zählt, Status und Beträge bleiben', () {
        final p = mit(betrag);
        expect(p.entwederOder, isTrue);
        expect(zaehlt(p), erwartet);
        final (w, g) = (p.zeile(Leistung.wohngeld), p.zeile(Leistung.grundsicherung));
        expect((w.hinweis, g.hinweis), hinweise);
        expect(w.statustext, '✔ entweder – oder mit Grundsicherung');
        expect(g.statustext, '● entweder – oder mit Wohngeld');
        expect((w.monat, w.jahr, g.monat, g.jahr), (351, 351 * 12, betrag, betrag * 12));
        expect(w.schaetzung!.statustext, '✔ Anspruch wahrscheinlich');
        expect(g.schaetzung!.statustext, '● prüfen – Sozialamt');
        final uebrige = p.zeilen
            .where((z) => z != w && z != g)
            .fold(0.0, (summe, z) => summe + z.zusaetzlich);
        expect(p.zusaetzlichMoeglich, closeTo(uebrige + math.max(351, betrag), 1e-9));
        // Der Rundfunkbeitrag richtet sich weiter nach der Schätzung.
        expect(p.zeile(Leistung.rundfunkbeitrag).statustext, '● bei Grundsicherung möglich');
      });
    }

    test('ein Unterschied unter einem halben Cent zählt als gleich hoch', () {
      expect(mit(351.004).zeile(Leistung.wohngeld).hinweis, Zeilenhinweis.entwederOderGleich);
      expect(mit(351.01).zeile(Leistung.wohngeld).hinweis,
          Zeilenhinweis.entwederOderNichtGezaehlt);
    });

    test('ein Antrag ändert nichts daran; der Status nennt den Antrag', () {
      final p = mit(200, {
        Bewilligungsart.wohngeld:
            Zeilenbescheid(stand: Bescheidstand.beantragt, datum: tag(2027, 1, 5)),
      });
      expect(zaehlt(p), (351, 0));
      final w = p.zeile(Leistung.wohngeld);
      expect((w.text, w.hinweis),
          ('beantragt am 05.01.2027', Zeilenhinweis.entwederOderGezaehlt));
      expect(w.bescheid!.stand, Bescheidstand.beantragt);
      expect(w.schaetzung!.text, 'Anspruch wahrscheinlich');
    });

    test('es entfällt, sobald eine von beiden bewilligt ist', () {
      Zeilenbescheid bescheid(Bescheidstand stand) =>
          Zeilenbescheid(stand: stand, monat: 180, datum: tag(2027, 12, 31));
      final laeuft = bescheid(Bescheidstand.laeuft);
      final kuenftig = bescheid(Bescheidstand.kuenftig);
      const wohngeld = Bewilligungsart.wohngeld;
      const alter = Bewilligungsart.grundsicherungAlter;
      for (final (bescheide, erwartet) in [
        ({wohngeld: laeuft}, (0.0, 0.0)),
        ({alter: laeuft}, (0.0, 0.0)),
        // Eine künftige streicht die andere nicht.
        ({wohngeld: kuenftig}, (0.0, 200.0)),
        ({alter: kuenftig}, (351.0, 0.0)),
        ({wohngeld: laeuft, alter: kuenftig}, (0.0, 0.0)),
      ]) {
        final p = mit(200, bescheide);
        expect((p.entwederOder, zaehlt(p)), (false, erwartet));
      }
      // Beide bewilligt: Jede Zeile zeigt ihren Bescheid.
      final beide = mit(200, {wohngeld: laeuft, alter: laeuft});
      for (final leistung in [Leistung.wohngeld, Leistung.grundsicherung]) {
        final z = beide.zeile(leistung);
        expect((z.status, z.monat, z.hinweis), (Zuschussstatus.bezogen, 180, null));
      }
    });

    test('künftiges Grundsicherungsgeld: Eine zählt, das Wohngeld nennt den Beginn', () {
      final ab = tag(2027, 6, 1);
      for (final (betrag, erwartet, hinweis) in const [
        (200.0, (351.0, 0.0), Zeilenhinweis.entwederOderNichtGezaehlt),
        (351.0, (351.0, 0.0), Zeilenhinweis.entwederOderGleich),
        (400.0, (0.0, 400.0), Zeilenhinweis.entwederOderGezaehlt),
      ]) {
        final p = mit(betrag, {
          Bewilligungsart.grundsicherungsgeld:
              Zeilenbescheid(stand: Bescheidstand.kuenftig, datum: ab),
        });
        expect((p.entwederOder, zaehlt(p)), (true, erwartet));
        final (w, g) = (p.zeile(Leistung.wohngeld), p.zeile(Leistung.grundsicherung));
        expect((w.hinweis, w.hinweisAb), (Zeilenhinweis.grundsicherungsgeldKuenftig, ab));
        expect(w.text, 'entweder – oder mit Grundsicherung');
        expect((g.hinweis, g.hinweisAb), (hinweis, null));
      }
    });

    test('ein laufender Kinderzuschlag stört nicht, laufendes Grundsicherungsgeld schon', () {
      final laeuft = Zeilenbescheid(stand: Bescheidstand.laeuft, datum: tag(2027, 12, 31));
      final kiz = mit(200, {Bewilligungsart.kinderzuschlag: laeuft});
      expect((kiz.entwederOder, zaehlt(kiz)), (true, (351, 0)));
      final geld = mit(200, {Bewilligungsart.grundsicherungsgeld: laeuft});
      expect((geld.entwederOder, zaehlt(geld)), (false, (0, 200)));
    });
  });

  group('Bescheide zu einer Zeile', () {
    final stichtag = tag(2027, 3, 15);
    const wohngeld = Bewilligungsart.wohngeld;
    Bewilligung b(
      int id, {
      Bewilligungsart art = wohngeld,
      DateTime? von,
      DateTime? bis,
      double? betrag,
      DateTime? beantragt,
      DateTime? bescheid,
    }) =>
        Bewilligung(
          id: id,
          artText: art.text,
          von: von,
          bis: bis,
          betragMonat: betrag,
          beantragtAm: beantragt,
          bescheidVom: bescheid,
        );
    (Bescheidstand, double?, String)? lies(
      List<Bewilligung> alle, {
      DateTime? am,
      int jahr = 2027,
    }) {
      final z = zeilenbescheid(alle, wohngeld, stichtag: am ?? stichtag, jahr: jahr);
      return z == null ? null : (z.stand, z.monat, z.text);
    }

    test('ohne Bewilligung und bei einer anderen Leistung gibt es keinen', () {
      expect(lies(const []), isNull);
      expect(lies([b(1, art: Bewilligungsart.kinderzuschlag, beantragt: tag(2027, 1, 5))]), isNull);
    });

    test('jede Lage mit ihrem Text', () {
      final (von, bis) = (tag(2027, 1, 1), tag(2027, 12, 31));
      expect(lies([b(1, von: von, bis: bis, betrag: 180)]),
          (Bescheidstand.laeuft, 180, 'bewilligt bis 31.12.2027'));
      expect(lies([b(1, von: tag(2027, 4, 1), bis: bis, betrag: 180)]),
          (Bescheidstand.kuenftig, 180, 'bewilligt ab 01.04.2027'));
      expect(lies([b(1, beantragt: tag(2027, 1, 5), betrag: 180)]),
          (Bescheidstand.beantragt, null, 'beantragt am 05.01.2027'));
      expect(lies([b(1, von: tag(2026, 1, 1), bis: tag(2026, 12, 31), betrag: 180)]),
          (Bescheidstand.abgelaufen, null, 'abgelaufen am 31.12.2026'));
      expect(lies([b(1, bescheid: tag(2026, 11, 12))]),
          (Bescheidstand.ohneZeitraum, null, 'Bescheid vom 12.11.2026'));
      expect(lies([b(1, von: von)]),
          (Bescheidstand.ohneZeitraum, null, 'Zeitraum nicht eingetragen'));
    });

    test('zwei laufende: die Summe und das frühere Ende', () {
      List<Bewilligung> zwei(double? zweiter) => [
            b(1, von: tag(2027, 1, 1), bis: tag(2027, 12, 31), betrag: 180),
            b(2, von: tag(2027, 1, 1), bis: tag(2027, 6, 30), betrag: zweiter),
          ];
      const text = 'bewilligt bis 30.06.2027 (2 Bescheide)';
      expect(lies(zwei(60)), (Bescheidstand.laeuft, 240, text));
      expect(lies(zwei(null)), (Bescheidstand.laeuft, null, text));
      expect(lies(zwei(double.infinity)), (Bescheidstand.laeuft, null, text));
      expect(lies(zwei(double.nan)), (Bescheidstand.laeuft, null, text));
      expect(lies(zwei(0)), (Bescheidstand.laeuft, 180, text));
    });

    test('von den künftigen zählt der früheste Beginn', () {
      final alle = [
        b(1, von: tag(2027, 7, 1), bis: tag(2027, 12, 31), betrag: 200),
        b(2, von: tag(2027, 4, 1), bis: tag(2027, 6, 30), betrag: 180),
      ];
      expect(lies(alle), (Bescheidstand.kuenftig, 180, 'bewilligt ab 01.04.2027'));
      expect(
        lies([...alle, b(3, von: tag(2027, 4, 1), bis: tag(2027, 5, 31), betrag: 20)]),
        (Bescheidstand.kuenftig, 200, 'bewilligt ab 01.04.2027 (2 Bescheide)'),
      );
    });

    test('ein Bescheid, der vor dem Planjahr endet, zählt dafür nicht', () {
      final heute = tag(2026, 12, 25);
      final alt = b(1, von: tag(2026, 1, 1), bis: tag(2026, 12, 31), betrag: 180);
      const endet = (Bescheidstand.endetVorher, null, 'bewilligt bis 31.12.2026');
      expect(lies([alt], am: heute), endet);
      // Im Planjahr 2026 läuft er.
      expect(lies([alt], am: heute, jahr: 2026),
          (Bescheidstand.laeuft, 180, 'bewilligt bis 31.12.2026'));
      // Endet er am ersten Tag des Planjahres, zählt er.
      expect(
        lies([b(1, von: tag(2026, 1, 1), bis: tag(2027, 1, 1), betrag: 180)], am: heute),
        (Bescheidstand.laeuft, 180, 'bewilligt bis 01.01.2027'),
      );

      // Mit Folgebescheid oder neuem Antrag gilt deren Lage.
      final folge = b(2, von: tag(2027, 1, 1), bis: tag(2027, 12, 31), betrag: 210);
      expect(lies([alt, folge], am: heute),
          (Bescheidstand.kuenftig, 210, 'bewilligt ab 01.01.2027'));
      expect(lies([alt, b(2, beantragt: tag(2026, 12, 1))], am: heute),
          (Bescheidstand.beantragt, null, 'beantragt am 01.12.2026'));

      // Von mehreren das späteste Ende; Abgelaufenes ändert daran nichts.
      expect(
        lies([
          b(3, von: tag(2025, 1, 1), bis: tag(2025, 12, 31)),
          b(4, von: tag(2026, 12, 26), bis: tag(2026, 12, 30)),
          alt,
        ], am: heute),
        endet,
      );
    });

    test('ob ein laufender Bescheid von vor 2027 stammt', () {
      bool vor2027(List<Bewilligung> alle, [DateTime? am]) =>
          zeilenbescheid(alle, wohngeld, stichtag: am ?? stichtag, jahr: 2027)!.vor2027;
      Bewilligung mit(int id, DateTime? bescheid) =>
          b(id, von: tag(2026, 12, 1), bis: tag(2027, 11, 30), bescheid: bescheid);
      expect(vor2027([mit(1, tag(2026, 12, 31))]), isTrue);
      expect(vor2027([mit(1, tag(2027, 1, 1))]), isFalse);
      expect(vor2027([mit(1, null)]), isFalse);
      expect(vor2027([mit(1, null), mit(2, tag(2026, 12, 31))]), isTrue);
    });
  });

  test('Kindergeld: Kategorie und Wort in der Bezeichnung', () {
    expect(istKindergeld(_zuschuss, 'Kindergeld erstes Kind'), isTrue);
    expect(istKindergeld(_zuschuss, 'KINDERGELD'), isTrue);
    expect(istKindergeld(_zuschuss, 'Familienkindergeld 2026'), isTrue);
    expect(istKindergeld(_zuschuss, 'Wohngeld'), isFalse);
    expect(istKindergeld('Sonstiges', 'Kindergeld'), isFalse);
  });

  group('Riester-Zulagen', () {
    (String, double?, double?, double) riester(int jahr, Set<int> belege, {int arbeitnehmer = 1}) {
      final z = _haushalt(
        lohn: 90000,
        kinder: 1,
        jahr: jahr,
        riesterjahre: belege,
        arbeitnehmer: arbeitnehmer,
      )().zeile(Leistung.riester);
      return (z.statustext, z.monat, z.jahr, z.zusaetzlich);
    }

    test('bis 2026 genügt jeder Beleg', () {
      expect(riester(2026, {}), ('● möglich – Vertrag nötig', 475 / 12, 475, 475 / 12));
      for (final jahr in [2020, 2026, 2027]) {
        expect(riester(2026, {jahr}), ('✔ genutzt', 475 / 12, 475, 0));
      }
    });

    for (final jahr in [2027, 2028]) {
      test('$jahr entscheidet das Alter des Vertrags', () {
        expect(riester(jahr, {}), ('● möglich – Vertrag nötig', null, 840, 0));
        expect(riester(jahr, {}, arbeitnehmer: 2), ('● möglich – Vertrag nötig', null, 1380, 0));
        expect(riester(jahr, {2026}), ('✔ genutzt', 475 / 12, 475, 0));
        expect(riester(jahr, {2026, 2027}), ('✔ genutzt', 475 / 12, 475, 0));
        expect(riester(jahr, {2027}), ('✔ genutzt', null, null, 0));
      });
    }

    test('ohne Arbeitnehmer entfällt sie in jedem Jahr', () {
      for (final jahr in [2026, 2027]) {
        for (final belege in [<int>{}, {2026}, {2027}]) {
          expect(riester(jahr, belege, arbeitnehmer: 0), ('–', 0, 0, 0));
        }
      }
    });
  });

  test('was nur einen Jahresbetrag nennt: erst Riester, dann die Sparzulage', () {
    List<Leistung> jahr(int jahr, {double lohn = 0, Set<int> riester = const {}}) => [
          for (final z in _haushalt(lohn: lohn, jahr: jahr, riesterjahre: riester)()
              .jahresleistungen)
            z.leistung,
        ];
    expect(jahr(2026), [Leistung.sparzulage]);
    expect(jahr(2027), [Leistung.riester, Leistung.sparzulage]);
    expect(jahr(2027, riester: {2026}), [Leistung.sparzulage]);
    expect(jahr(2027, riester: {2027}), [Leistung.sparzulage]);
    expect(jahr(2027, lohn: 90000), [Leistung.riester]);
    expect(jahr(2026, lohn: 90000), isEmpty);
  });

  group('2027 mit vorläufigem Pauschbetrag', () {
    test('überall zählt das gerechnete Wohngeld von 301 €', () {
      final p = _haushalt(lohn: 18000, miete: 550, jahr: 2027)();
      expect(p.vorlaeufigesWohngeld!.betrag, 307);
      expect(p.zeile(Leistung.wohngeld).zusaetzlich, 301);
      expect(p.zusaetzlichMoeglich, closeTo(301 + 70 / 12, 1e-9));
      // 304 € Grundsicherung liegen zwischen 301 € und 307 €.
      final oder = _haushalt(lohn: 18000, miete: 550, jahr: 2027, rentenNetto: 1113 - 304)();
      expect(oder.zeile(Leistung.wohngeld).zusaetzlich, 0);
      expect(oder.zeile(Leistung.grundsicherung).zusaetzlich, 304);
    });

    test('gerechnet 0 €: Auch die Leistungen, die daran hängen, richten sich danach', () {
      final p = _haushalt(lohn: 27500, miete: 550, jahr: 2027)();
      expect(p.vorlaeufigesWohngeld!.betrag, 21);
      final z = p.zeile(Leistung.wohngeld);
      expect((z.statustext, z.monat, z.zusaetzlich), ('● knapp darüber – Antrag prüfen', 0, 0));
      expect(p.zeile(Leistung.sozialtarife).statustext, '–');

      final kind = _haushalt(lohn: 36750, miete: 5000, kinder: 1, netto: 9000, jahr: 2027);
      expect((kind().wohngeld.betrag, kind().vorlaeufigesWohngeld!.betrag), (0, 19));
      expect(kind().zeile(Leistung.bildungTeilhabe).statustext, '✖ nur mit Wohngeld/KiZ');
    });

    test('die Angabe bleibt neben einem Bescheid und bei ausgeschlossenem Wohngeld', () {
      for (final art in [Bewilligungsart.wohngeld, Bewilligungsart.grundsicherungAlter]) {
        final p = _haushalt(lohn: 18000, miete: 550, jahr: 2027)(bescheide: {
          art: Zeilenbescheid(
            stand: Bescheidstand.laeuft,
            monat: 180,
            datum: tag(2027, 12, 31),
          ),
        });
        expect(p.zeile(Leistung.wohngeld).zusaetzlich, 0);
        expect(p.wohngeld.betrag, 301);
        expect(p.vorlaeufigesWohngeld, (betrag: 307.0, pauschbetrag: 1430.0));
      }
    });
  });
}

/// Eine Person zur Miete, deren Lohn an der Grenze zum Wohngeld liegt.
Zuschusspruefung _knapp(double lohn) => _zurMiete(_lohn(lohn));

/// Hat die Regelaltersgrenze erreicht und arbeitet weiter, ohne Rente.
Personenangaben _rentnerMitJob(double brutto) => Personenangaben(
      status: 'Rentner mit Job',
      regelaltersrenteAb: tag(2015, 12, 1),
      bruttolohn: brutto,
    );

/// Eine Person allein zur Miete von 550 €.
Zuschusspruefung _zurMiete(Personenangaben person, {List<Steuerbeleg> belege = const []}) =>
    _pruefe(
      form: Steuerform.allein,
      person1: person,
      belege: belege,
      eingaben: const Zuschusseingaben(
        mietenstufe: 'IV',
        erwachsene: 1,
        bruttokaltmiete: 550,
      ),
    );

/// Ein Paar mit einem Kind und genau dieser einen Einnahme neben dem Gehalt.
Zuschusspruefung _mitEinnahme(_Einnahme einnahme) => _pruefe(
      person1: _lohn(42000),
      kinder: 1,
      einnahmen: [
        const (bezeichnung: 'Gehalt', kategorie: _gehalt, monatlich: 2600),
        einnahme,
      ],
      eingaben: const Zuschusseingaben(mietenstufe: 'III', bruttokaltmiete: 850, heizkosten: 130),
    );

/// Die Prüfung eines Haushalts mit [bescheide]n.
typedef _Haushalt = Zuschusspruefung Function({Map<Bewilligungsart, Zeilenbescheid> bescheide});

/// Eine erwachsene Person in Mietenstufe IV, deren Lohn, Einnahmen und Renten
/// unabhängig voneinander feststehen: Werbungskosten 2026 von 3.000 €, ab 2027
/// ein geltender Pauschbetrag von 1.230 € und ein geplanter von 1.430 €.
_Haushalt _haushalt({
  required double lohn,
  double miete = 0,
  int kinder = 0,
  double netto = 0,
  double rentenNetto = 0,
  int jahr = 2026,
  Set<int> riesterjahre = const {},
  int arbeitnehmer = 1,
}) =>
    ({Map<Bewilligungsart, Zeilenbescheid> bescheide = const {}}) => Zuschusspruefung.berechne(
          eingaben: Zuschusseingaben(mietenstufe: 'IV', erwachsene: 1, bruttokaltmiete: miete),
          grundlagen: Zuschussgrundlagen(
            kinder: kinder,
            person1: Einkommensangaben(
              bruttolohn: lohn,
              werbungskosten: 3000,
              zahltLohnsteuer: true,
              zahltRentenversicherung: true,
            ),
            person2: const Einkommensangaben(),
            erklaerungen: [
              (
                zuVersteuerndesEinkommen: lohn,
                koepfe: 1,
                arbeitnehmer: arbeitnehmer,
              ),
            ],
            kindergeldErfasst: true,
            riesterjahre: riesterjahre,
            nettoeinkommen: netto,
            kapitaldienst: null,
            rentenBrutto: 0,
            rentenNetto: rentenNetto,
          ),
          parameter: Parametersatz(jahr, {
            for (final p in steuerparameter2026) p.schluessel: p.wert,
            if (jahr >= 2027) ...{'P_ANPausch': 1430.0, 'P_WoGMin': 15.0},
          }),
          zuletztBeschlossenerPauschbetrag: jahr >= 2027 ? 1230 : null,
          bescheide: bescheide,
        );
