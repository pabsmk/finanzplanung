// Vergleich der Steuerschätzung mit der eingefrorenen früheren Rechnung: Bei
// einer gemeinsamen Erklärung darf sich kein Betrag um ein Bit ändern.
import 'package:finanzplanung/data/seed/steuerlisten.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/rente/rentenverlauf.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/erklaerungsschaetzung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:finanzplanung/domain/steuer/vorauszahlungen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/vergleich_steuerbelege.dart' as alt;
import '../fixtures/vergleich_steuerschaetzung.dart' as alt;

typedef _Beleg = ({String kategorie, Belegperson person, double betrag, double erstattung});

typedef _Kapital = ({double ertraege, double steuer});

/// Neun Personen: leer, verschiedene Löhne, Renten und beides.
final _profile = <String, Personenangaben>{
  'leer': const Personenangaben(),
  'Lohn mit Beiträgen': const Personenangaben(
    bruttolohn: 48000,
    lohnsteuer: 5950,
    rvArbeitnehmer: 4464,
    rvArbeitgeber: 4464,
    krankenversicherung: 3984,
    pflegeversicherung: 1152,
    arbeitslosenversicherung: 624,
    entfernungKm: 17,
    arbeitstage: 210,
    homeofficeTage: 40,
  ),
  'krummer Lohn mit Kirche': const Personenangaben(
    kirchenmitglied: true,
    bruttolohn: 31234.56,
    lohnsteuer: 2187.43,
    solidaritaetszuschlag: 0.07,
    kirchensteuer: 196.87,
    rvArbeitnehmer: 2904.81,
    rvArbeitgeber: 2904.83,
    krankenversicherung: 2592.47,
    pflegeversicherung: 749.63,
    arbeitslosenversicherung: 406.05,
    entfernungKm: 12.3,
    arbeitstage: 187,
  ),
  'hoher Lohn': const Personenangaben(
    bruttolohn: 260000,
    lohnsteuer: 88000,
    solidaritaetszuschlag: 4840,
    rvArbeitnehmer: 9430.2,
    rvArbeitgeber: 9430.2,
    krankenversicherung: 6100,
    pflegeversicherung: 1700,
  ),
  'Lohn unter dem Pauschbetrag': const Personenangaben(bruttolohn: 700, lohnsteuer: 12.34),
  'Rente ab April': Personenangaben(
    status: 'Rentner',
    rentenbeginn: DateTime.utc(2026, 4, 1),
    gesetzlicheRente: 1433.33,
  ),
  'Rente mit Anpassung': Personenangaben(
    status: 'Rentner',
    rentenbeginn: DateTime.utc(2019, 7, 1),
    gesetzlicheRente: 1240,
    betriebsrente: 210.55,
    privateRente: 99.99,
    ertragsanteil: 0.18,
    rentenanpassungen: [
      Rentenanpassung(
        gueltigAb: DateTime.utc(2026, 7, 1),
        betraege: const Rentenbetraege(gesetzlich: 1286.38, betrieb: 213.71, privat: 99.99),
      ),
    ],
  ),
  'Rentner mit Job': Personenangaben(
    status: statusRentnerMitJob,
    regelaltersrenteAb: DateTime.utc(2024, 3, 1),
    rentenbeginn: DateTime.utc(2024, 3, 1),
    bruttolohn: 30000.5,
    lohnsteuer: 310,
    krankenversicherung: 2490.04,
    pflegeversicherung: 720.01,
    gesetzlicheRente: 1500,
    rentenfreibetragBescheid: 3111,
  ),
  'Lohn und Rente mit Kirche': Personenangaben(
    kirchenmitglied: true,
    rentenbeginn: DateTime.utc(2023, 1, 1),
    bruttolohn: 18765.43,
    lohnsteuer: 777.77,
    kirchensteuer: 69.99,
    rvArbeitnehmer: 1745.19,
    rvArbeitgeber: 1745.19,
    gesetzlicheRente: 987.65,
    betriebsrente: 301.02,
  ),
};

/// Je Kategorie mit Wirkung ein Beleg mit krummen Cent.
List<_Beleg> _ueberall(Belegperson person, double start) => [
      for (final (i, k) in steuerkategorien.indexed)
        if (k.bereich != 'Info')
          (
            kategorie: k.kategorie,
            person: person,
            betrag: start + i * 37.13,
            erstattung: i % 5 == 0 ? 10.07 : 0,
          ),
    ];

final _belegsaetze = <String, List<_Beleg>>{
  'keine Belege': const [],
  'gemeinsame Belege': _ueberall(Belegperson.gemeinsam, 101.01),
  'Belege von Person 1': _ueberall(Belegperson.person1, 88.88),
  'Belege von Person 2': _ueberall(Belegperson.person2, 143.57),
  'über allen Höchstbeträgen': [
    for (final (kategorie, person, betrag) in [
      ('Haushaltsnahe Dienstleistungen', Belegperson.gemeinsam, 30000.01),
      ('Handwerkerleistungen (Arbeitskosten)', Belegperson.person1, 5000.0),
      ('Handwerkerleistungen (Arbeitskosten)', Belegperson.gemeinsam, 5000.03),
      ('Kinderbetreuung', Belegperson.gemeinsam, 40000.05),
      ('Schulgeld', Belegperson.gemeinsam, 80000.07),
      ('Krankheitskosten', Belegperson.gemeinsam, 9000.09),
      ('Pflege / Behinderung', Belegperson.person2, 2500.5),
      ('Rürup / Basisrente', Belegperson.gemeinsam, 60000.0),
      ('Sonstige Vorsorge (Haftpflicht, BU, Unfall)', Belegperson.gemeinsam, 7000.11),
      ('Fortbildung', Belegperson.person1, 3000.33),
    ])
      (kategorie: kategorie, person: person, betrag: betrag, erstattung: 0),
  ],
};

const _kapital = <_Kapital>[
  (ertraege: 0, steuer: 0),
  (ertraege: 1800, steuer: 0),
  (ertraege: 1800, steuer: 450),
  (ertraege: 2500.37, steuer: 125.09),
];

alt.Personenangaben _alteAngaben(Personenangaben a) => alt.Personenangaben(
      status: a.status,
      kirchenmitglied: a.kirchenmitglied,
      regelaltersrenteAb: a.regelaltersrenteAb,
      rentenbeginn: a.rentenbeginn,
      bruttolohn: a.bruttolohn,
      lohnsteuer: a.lohnsteuer,
      solidaritaetszuschlag: a.solidaritaetszuschlag,
      kirchensteuer: a.kirchensteuer,
      rvArbeitnehmer: a.rvArbeitnehmer,
      rvArbeitgeber: a.rvArbeitgeber,
      krankenversicherung: a.krankenversicherung,
      pflegeversicherung: a.pflegeversicherung,
      arbeitslosenversicherung: a.arbeitslosenversicherung,
      entfernungKm: a.entfernungKm,
      arbeitstage: a.arbeitstage,
      homeofficeTage: a.homeofficeTage,
      gesetzlicheRente: a.gesetzlicheRente,
      betriebsrente: a.betriebsrente,
      privateRente: a.privateRente,
      rentenanpassungen: a.rentenanpassungen,
      rentenfreibetragBescheid: a.rentenfreibetragBescheid,
      ertragsanteil: a.ertragsanteil,
    );

/// Dieselben Eingaben in der heutigen und in der früheren Rechnung.
({Steuerschaetzung neu, alt.Steuerschaetzung alt}) _rechne({
  required Steuerform form,
  required Personenangaben person1,
  required Personenangaben person2,
  required int kinder,
  required _Kapital kapital,
  required List<_Beleg> belege,
  required Parametersatz parameter,
}) {
  final jahr = parameter.jahr;
  final tag = DateTime.utc(jahr, 5, 4);
  return (
    neu: Steuerschaetzung.berechne(
      haushalt: Haushaltsangaben(
        steuerjahr: jahr,
        form: form,
        kinder: kinder,
        kapitalertraege: kapital.ertraege,
        einbehalteneKapitalertragsteuer: kapital.steuer,
      ),
      person1: person1,
      person2: person2,
      belege: [
        for (final b in belege)
          Steuerbeleg(
            datum: tag,
            beschreibung: b.kategorie,
            kategorie: b.kategorie,
            person: b.person,
            betrag: b.betrag,
            erstattung: b.erstattung,
          ),
      ],
      parameter: parameter,
    ),
    alt: alt.Steuerschaetzung.berechne(
      haushalt: alt.Haushaltsangaben(
        steuerjahr: jahr,
        zusammenveranlagung: form == Steuerform.zusammen,
        kinder: kinder,
        kapitalertraege: kapital.ertraege,
        einbehalteneKapitalertragsteuer: kapital.steuer,
      ),
      person1: _alteAngaben(person1),
      person2: _alteAngaben(person2),
      belege: [
        for (final b in belege)
          alt.Steuerbeleg(
            datum: tag,
            beschreibung: b.kategorie,
            kategorie: b.kategorie,
            person: alt.Belegperson.von(b.person.bezeichnung),
            betrag: b.betrag,
            erstattung: b.erstattung,
          ),
      ],
      parameter: parameter,
    ),
  );
}

/// Die Werte des Jahres; dieselben Namen in beiden Rechnungen.
final _jahreswerte = <String, num Function(dynamic s)>{
  'sparerPauschbetrag': (s) => s.sparerPauschbetrag as num,
  'steuerpflichtigeKapitalertraege': (s) => s.steuerpflichtigeKapitalertraege as num,
  'abgeltungsteuer': (s) => s.abgeltungsteuer as num,
  'summeEinkuenfte': (s) => s.summeEinkuenfte as num,
  'sonderausgaben': (s) => s.sonderausgaben as num,
  'aussergewoehnlicheBelastungen': (s) => s.aussergewoehnlicheBelastungen as num,
  'zumutbareBelastung': (s) => s.zumutbareBelastung as num,
  'abziehbareBelastungen': (s) => s.abziehbareBelastungen as num,
  'zuVersteuerndesEinkommen': (s) => s.zuVersteuerndesEinkommen as num,
  'einkommensteuerTarif': (s) => s.einkommensteuerTarif as num,
  'ermaessigung35a': (s) => s.ermaessigung35a as num,
  'festzusetzendeSteuer': (s) => s.festzusetzendeSteuer as num,
  'solidaritaetszuschlag': (s) => s.solidaritaetszuschlag as num,
  'kirchensteuer': (s) => s.kirchensteuer as num,
  'steuerGesamt': (s) => s.steuerGesamt as num,
  'bereitsGezahlt': (s) => s.bereitsGezahlt as num,
  'ergebnisEinkommensteuer': (s) => s.ergebnisEinkommensteuer as num,
  'ergebnisKapital': (s) => s.ergebnisKapital as num,
  'erstattung': (s) => s.erstattung as num,
  'durchschnittssteuersatz': (s) => s.durchschnittssteuersatz as num,
};

/// Jeder Zahlenwert der Spalte einer Person.
final _personenwerte = <String, double Function(dynamic p)>{
  'aktivrente': (p) => p.aktivrente as double,
  'entfernungspauschale': (p) => p.entfernungspauschale as double,
  'homeofficePauschale': (p) => p.homeofficePauschale as double,
  'weitereWerbungskosten': (p) => p.weitereWerbungskosten as double,
  'werbungskostenAngesetzt': (p) => p.werbungskostenAngesetzt as double,
  'gewerkschaft': (p) => p.gewerkschaft as double,
  'rentenmonate': (p) => (p.rentenmonate as int).toDouble(),
  'gesetzlicheRente': (p) => p.gesetzlicheRente as double,
  'betriebsrente': (p) => p.betriebsrente as double,
  'privateRente': (p) => p.privateRente as double,
  'besteuerungsanteil': (p) => (p.besteuerungsanteil as double?) ?? -1,
  'rentenfreibetrag': (p) => p.rentenfreibetrag as double,
  'steuerpflichtigePrivateRente': (p) => p.steuerpflichtigePrivateRente as double,
  'werbungskostenRente': (p) => p.werbungskostenRente as double,
  'altersvorsorge': (p) => p.altersvorsorge as double,
  'altersvorsorgeAbziehbar': (p) => p.altersvorsorgeAbziehbar as double,
  'basisKvPv': (p) => p.basisKvPv as double,
  'sonstigeVorsorge': (p) => p.sonstigeVorsorge as double,
  'vorsorgeAbziehbar': (p) => p.vorsorgeAbziehbar as double,
  'kirchensteuerGezahlt': (p) => p.kirchensteuerGezahlt as double,
  'spenden': (p) => p.spenden as double,
  'kinderbetreuung': (p) => p.kinderbetreuung as double,
  'schulgeld': (p) => p.schulgeld as double,
  'uebrigeSonderausgaben': (p) => p.uebrigeSonderausgaben as double,
  'aussergewoehnlicheBelastungen': (p) => p.aussergewoehnlicheBelastungen as double,
  'steuerpflichtigerLohn': (p) => p.steuerpflichtigerLohn as double,
  'werbungskostenTatsaechlich': (p) => p.werbungskostenTatsaechlich as double,
  'einkuenfteLohn': (p) => p.einkuenfteLohn as double,
  'steuerpflichtigeRente': (p) => p.steuerpflichtigeRente as double,
  'einkuenfteRente': (p) => p.einkuenfteRente as double,
  'summeEinkuenfte': (p) => p.summeEinkuenfte as double,
  'sonderausgaben': (p) => p.sonderausgaben as double,
  'bereitsGezahlt': (p) => p.bereitsGezahlt as double,
};

void _gleich(Object neu, Object alt, String fall, String wert) {
  if (neu != alt) fail('$fall: $wert ist $neu statt $alt');
}

void _vergleiche(Steuerschaetzung neu, alt.Steuerschaetzung alt, String fall) {
  for (final MapEntry(key: name, value: wert) in _jahreswerte.entries) {
    _gleich(wert(neu), wert(alt), fall, name);
  }
  _gleich(neu.kapitalertraege, alt.haushalt.kapitalertraege, fall, 'kapitalertraege');
  _gleich(
    neu.einbehalteneKapitalertragsteuer,
    alt.haushalt.einbehalteneKapitalertragsteuer,
    fall,
    'einbehalteneKapitalertragsteuer',
  );
  final paare = [(neu.person1, alt.person1), (neu.person2, alt.person2)];
  for (final MapEntry(key: name, value: wert) in _personenwerte.entries) {
    _gleich(neu.summe((p) => wert(p)), alt.summe((p) => wert(p)), fall, 'Summe $name');
    for (final (i, (personNeu, personAlt)) in paare.indexed) {
      _gleich(wert(personNeu), wert(personAlt), fall, '$name von Person ${i + 1}');
    }
  }
  for (final (personNeu, personAlt) in paare) {
    _gleich(
      neu.zuVersteuerndesEinkommenVon(personNeu),
      alt.zuVersteuerndesEinkommenVon(personAlt),
      fall,
      'zuVersteuerndesEinkommenVon',
    );
    _gleich(
      neu.einkommensteuerVon(personNeu),
      alt.einkommensteuerVon(personAlt),
      fall,
      'einkommensteuerVon',
    );
  }
}

/// Eine Person mit Rente und Lohn, deren Regelaltersrente und Rentenbeginn sich
/// wie in der App aus dem Geburtsdatum ergeben; ohne Geburtsdatum gibt es beides
/// nicht.
Personenangaben _geboren(
  DateTime? geburtsdatum, {
  String status = 'Rentner',
  double rente = 0,
  double lohn = 0,
  bool kirche = false,
}) {
  final beginn = geburtsdatum == null ? null : regelaltersrenteAb(geburtsdatum);
  return Personenangaben(
    status: status,
    kirchenmitglied: kirche,
    geburtsdatum: geburtsdatum,
    regelaltersrenteAb: beginn,
    rentenbeginn: beginn,
    bruttolohn: lohn,
    lohnsteuer: lohn * 0.09,
    kirchensteuer: kirche ? lohn * 0.0081 : 0,
    krankenversicherung: lohn * 0.083,
    pflegeversicherung: lohn * 0.024,
    gesetzlicheRente: rente,
    betriebsrente: rente * 0.17,
  );
}

/// Ein Haushalt für die festen Beträge.
typedef _Haushalt = ({
  Personenangaben person1,
  Personenangaben person2,
  int kinder,
  _Kapital kapital,
  List<_Beleg> belege,
});

/// Zwölfmal 1.500 € gesetzliche Rente, seit 2020.
final _rentner = Personenangaben(
  status: 'Rentner',
  regelaltersrenteAb: DateTime.utc(2020, 2, 1),
  rentenbeginn: DateTime.utc(2020, 2, 1),
  gesetzlicheRente: 1500,
);

const _guterLohn = Personenangaben(
  bruttolohn: 112000,
  lohnsteuer: 30210.5,
  solidaritaetszuschlag: 1102.3,
  rvArbeitnehmer: 9430.2,
  rvArbeitgeber: 9430.2,
  krankenversicherung: 6100,
  pflegeversicherung: 1700,
);

_Beleg _b(String kategorie, Belegperson person, double betrag, [double erstattung = 0]) =>
    (kategorie: kategorie, person: person, betrag: betrag, erstattung: erstattung);

const _dienstleistung = 'Haushaltsnahe Dienstleistungen';
const _handwerker = 'Handwerkerleistungen (Arbeitskosten)';
const _kirchensteuer = 'Kirchensteuer (zusätzlich gezahlt)';
const _ohneKapital = (ertraege: 0.0, steuer: 0.0);

final _haushalte = <String, _Haushalt>{
  'krumme Cent, Kirchensteuer nur bei Person 1': (
    person1: _profile['krummer Lohn mit Kirche']!,
    person2: _profile['Lohn mit Beiträgen']!,
    kinder: 1,
    kapital: (ertraege: 2500.37, steuer: 125.09),
    belege: _ueberall(Belegperson.gemeinsam, 101.01),
  ),
  'nur eine gesetzliche Rente, kein Kind': (
    person1: _rentner,
    person2: const Personenangaben(),
    kinder: 0,
    kapital: _ohneKapital,
    belege: const [],
  ),
  'nur eine gesetzliche Rente, zwei Kinder': (
    person1: _rentner,
    person2: const Personenangaben(),
    kinder: 2,
    kapital: _ohneKapital,
    belege: const [],
  ),
  'beide mit Rente': (
    person1: _rentner,
    person2: _profile['Rente mit Anpassung']!,
    kinder: 0,
    kapital: _ohneKapital,
    belege: [_b('Werbungskosten Rente', Belegperson.person2, 147.35)],
  ),
  'Kapitalerträge mit einbehaltener Steuer': (
    person1: _profile['Lohn mit Beiträgen']!,
    person2: const Personenangaben(
      bruttolohn: 21000,
      lohnsteuer: 640,
      kapitalertraege: 1200.25,
      kapitalertragsteuer: 50.06,
    ),
    kinder: 0,
    kapital: (ertraege: 5000.37, steuer: 1000.09),
    belege: const [],
  ),
  'beide Töpfe nach § 35a, gemeinsam und je Person': (
    person1: _profile['Lohn mit Beiträgen']!,
    person2: _profile['krummer Lohn mit Kirche']!,
    kinder: 0,
    kapital: _ohneKapital,
    belege: [
      _b(_dienstleistung, Belegperson.gemeinsam, 1234.57),
      _b(_dienstleistung, Belegperson.person1, 310.4, 10.1),
      _b(_dienstleistung, Belegperson.person2, 12000),
      _b(_handwerker, Belegperson.gemeinsam, 1000.01),
      _b(_handwerker, Belegperson.person1, 5200),
      _b(_handwerker, Belegperson.person2, 77.7),
    ],
  ),
  'gezahlte und erstattete Kirchensteuer als Beleg': (
    person1: _profile['krummer Lohn mit Kirche']!,
    person2: _profile['Lohn und Rente mit Kirche']!,
    kinder: 0,
    kapital: _ohneKapital,
    belege: [
      _b(_kirchensteuer, Belegperson.person1, 300.55, 120.1),
      _b(_kirchensteuer, Belegperson.person2, 0, 84.2),
      _b(_kirchensteuer, Belegperson.gemeinsam, 60.31),
    ],
  ),
  'drei Kinder mit Betreuung, Schulgeld und Belastungen': (
    person1: _profile['Lohn mit Beiträgen']!,
    person2: _profile['krummer Lohn mit Kirche']!,
    kinder: 3,
    kapital: _ohneKapital,
    belege: [
      _b('Kinderbetreuung', Belegperson.gemeinsam, 7200.36),
      _b('Kinderbetreuung', Belegperson.person2, 900),
      _b('Schulgeld', Belegperson.person1, 2400.9),
      _b('Krankheitskosten', Belegperson.gemeinsam, 3100.45, 250),
      _b('Pflege / Behinderung', Belegperson.person2, 880),
    ],
  ),
  'eine Erklärung ohne Lohn, ihre Hälften verfallen': (
    person1: _profile['Lohn mit Beiträgen']!,
    person2: const Personenangaben(),
    kinder: 0,
    kapital: (ertraege: 2600.01, steuer: 150.03),
    belege: [
      _b(_handwerker, Belegperson.gemeinsam, 800.03),
      _b('Spenden & Mitgliedsbeiträge', Belegperson.gemeinsam, 250),
    ],
  ),
  'Milderungszone des Solidaritätszuschlags': (
    person1: _guterLohn,
    person2: _guterLohn,
    kinder: 0,
    kapital: _ohneKapital,
    belege: const [],
  ),
  'Nachzahlung bei zu wenig einbehaltener Lohnsteuer': (
    person1: const Personenangaben(kirchenmitglied: true, bruttolohn: 52345.67, lohnsteuer: 2100),
    person2: const Personenangaben(bruttolohn: 9800, lohnersatz: 4300, lohnVorlaeufig: true),
    kinder: 0,
    kapital: _ohneKapital,
    belege: const [],
  ),
  'Erstattung bei hohen Werbungskosten': (
    person1: const Personenangaben(
      bruttolohn: 61000,
      lohnsteuer: 11020.33,
      rvArbeitnehmer: 5673,
      rvArbeitgeber: 5673,
      krankenversicherung: 5200,
      pflegeversicherung: 1400,
      entfernungKm: 48,
      arbeitstage: 220,
    ),
    person2: _profile['Rentner mit Job']!,
    kinder: 1,
    kapital: _ohneKapital,
    belege: [
      _b('Fortbildung', Belegperson.person1, 2999.99),
      _b('Gewerkschaftsbeitrag', Belegperson.person1, 420),
    ],
  ),
};

/// Alle Beträge einer Erklärung, in der Reihenfolge der festen Listen.
final _erklaerungswerte = <String, num Function(Erklaerungsschaetzung e)>{
  'zuVersteuerndesEinkommen': (e) => e.zuVersteuerndesEinkommen,
  'einkommensteuerTarif': (e) => e.einkommensteuerTarif,
  'ermaessigung35a': (e) => e.ermaessigung35a,
  'festzusetzendeSteuer': (e) => e.festzusetzendeSteuer,
  'solidaritaetszuschlag': (e) => e.solidaritaetszuschlag,
  'kirchensteuer': (e) => e.kirchensteuer,
  'steuerGesamt': (e) => e.steuerGesamt,
  'bereitsGezahlt': (e) => e.bereitsGezahlt,
  'ergebnisEinkommensteuer': (e) => e.ergebnisEinkommensteuer,
  'ergebnisKapital': (e) => e.ergebnisKapital,
  'erstattung': (e) => e.erstattung,
  'durchschnittssteuersatz': (e) => e.durchschnittssteuersatz,
  'summeEinkuenfte': (e) => e.summeEinkuenfte,
  'sonderausgaben': (e) => e.sonderausgaben,
  'altersvorsorgeAbziehbar': (e) => e.summe((p) => p.altersvorsorgeAbziehbar),
  'basisKvPv': (e) => e.summe((p) => p.basisKvPv),
  'sonstigeVorsorge': (e) => e.summe((p) => p.sonstigeVorsorge),
  'vorsorgeAbziehbar': (e) => e.summe((p) => p.vorsorgeAbziehbar),
  'kirchensteuerGezahlt': (e) => e.summe((p) => p.kirchensteuerGezahlt),
  'uebrigeSonderausgaben': (e) => e.summe((p) => p.uebrigeSonderausgaben),
  'aussergewoehnlicheBelastungen': (e) => e.aussergewoehnlicheBelastungen,
  'zumutbareBelastung': (e) => e.zumutbareBelastung,
  'abziehbareBelastungen': (e) => e.abziehbareBelastungen,
  'kapitalertraege': (e) => e.kapitalertraege,
  'einbehalteneKapitalertragsteuer': (e) => e.einbehalteneKapitalertragsteuer,
  'sparerPauschbetrag': (e) => e.sparerPauschbetrag,
  'steuerpflichtigeKapitalertraege': (e) => e.steuerpflichtigeKapitalertraege,
  'abgeltungsteuer': (e) => e.abgeltungsteuer,
  'kostenHaushaltsnah': (e) => e.kostenHaushaltsnah,
  'kostenHandwerker': (e) => e.kostenHandwerker,
};

/// Die festen Werte einer Erklärung: wem sie gehört, ob sie zählt, ob sie auf
/// vorläufigem Lohn beruht, ob sie Lohn oder Rente enthält und die Beträge nach
/// [_erklaerungswerte].
typedef _Erklaerungssoll = (Belegperson, bool, bool, bool, List<num>);

/// Was wegfällt: Person, Belege, Kapitalerträge, einbehaltene Steuer.
typedef _Verfallsoll = (Belegperson, double, double, double);

/// Die festen Werte eines Jahres: die Erklärungen, das zu versteuernde
/// Einkommen, die Steuer, „bereits gezahlt“, das Ergebnis und was verfällt.
typedef _Jahressoll = ({
  List<_Erklaerungssoll> erklaerungen,
  (double, double, double, double) jahr,
  _Verfallsoll? verfallend,
});

/// Je Haushalt, Form und Jahr die abgelesenen Beträge.
const _fest = <(String, Steuerform, int), _Jahressoll>{
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        57371.553000000014, 7698, 300.0, 7398.0, 0.0, 262.28, 7660.28, 8334.369999999999,
        674.0899999999992, 0.0, 674.0899999999992, 0.12894892351964043, 75621.05200000001,
        18249.498999999996, 7729.729999999999, 8613.68, 1465.23, 8613.68, 706.3100000000001,
        1906.089, 1342.98, 2360.0, 0.0, 2500.37, 125.09, 2000.0, 500.3699999999999, 125.09, 732.22,
        769.35,
      ]),
    ],
    jahr: (57371.553000000014, 7660.28, 8334.369999999999, 674.0899999999992),
    verfallend: null,
  ),
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        22214.666, 2126, 150.0, 1976.0, 0.0, 177.84, 2153.84, 2384.37, 230.52999999999975, 0.0,
        230.52999999999975, 0.08895024575206308, 29789.082000000002, 7574.416, 3085.2699999999995,
        3437.6600000000003, 623.64, 3437.6600000000003, 451.59000000000003, 1051.486, 671.49,
        740.0, 0.0, 1250.19, 62.55, 1000.0, 250.19000000000005, 62.55, 366.11, 384.68,
      ]),
      (Belegperson.person2, true, false, true, [
        35156.887, 5716, 150.0, 5566.0, 0.0, 0.0, 5566.0, 5950.0, 384.0, -0.00999999999999801,
        383.99, 0.15831890917987135, 45831.97, 10675.082999999999, 4644.459999999999, 5176.02,
        841.59, 5176.02, 254.72, 854.6030000000001, 671.49, 1222.0, 0.0, 1250.18, 62.54, 1000.0,
        250.18000000000006, 62.55, 366.11, 384.67,
      ]),
    ],
    jahr: (57371.56, 7719.84, 8334.37, 614.52),
    verfallend: null,
  ),
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        22214.666, 2126, 150.0, 1976.0, 0.0, 177.84, 2153.84, 2384.37, 230.52999999999975, 0.0,
        230.52999999999975, 0.08895024575206308, 29789.082000000002, 7574.416, 3085.2699999999995,
        3437.6600000000003, 623.64, 3437.6600000000003, 451.59000000000003, 1051.486, 671.49,
        740.0, 0.0, 1250.19, 62.55, 1000.0, 250.19000000000005, 62.55, 366.11, 384.68,
      ]),
      (Belegperson.person2, true, false, true, [
        35156.887, 5716, 150.0, 5566.0, 0.0, 0.0, 5566.0, 5950.0, 384.0, -0.00999999999999801,
        383.99, 0.15831890917987135, 45831.97, 10675.082999999999, 4644.459999999999, 5176.02,
        841.59, 5176.02, 254.72, 854.6030000000001, 671.49, 1222.0, 0.0, 1250.18, 62.54, 1000.0,
        250.18000000000006, 62.55, 366.11, 384.67,
      ]),
    ],
    jahr: (57371.56, 7719.84, 8334.37, 614.52),
    verfallend: null,
  ),
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        19789.173000000003, 1518, 300.0, 1218.0, 0.0, 109.62, 1327.62, 2384.37, 1056.75,
        -249.99999999999997, 806.75, 0.06154880752217386, 29217.652000000002, 8808.499,
        3265.7299999999996, 3636.6800000000003, 841.23, 3636.6800000000003, 706.31,
        1906.0890000000002, 1342.98, 723.0, 619.98, 2500.37, 125.09, 1000.0, 1500.37, 375.09,
        732.22, 769.35,
      ]),
    ],
    jahr: (19789.173000000003, 1327.62, 2384.37, 806.75),
    verfallend: null,
  ),
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        57248.731000000014, 7576, 262.0, 7314.0, 0.0, 258.66, 7572.66, 8334.369999999999,
        761.7099999999991, 0.0, 761.7099999999991, 0.12775829039773823, 75498.23000000001,
        18249.498999999996, 7729.729999999999, 8613.68, 1465.23, 8613.68, 706.3100000000001,
        1906.089, 1342.98, 2355.0, 0.0, 2500.37, 125.09, 2000.0, 500.3699999999999, 125.09, 732.22,
        769.35,
      ]),
    ],
    jahr: (57248.731000000014, 7572.66, 8334.369999999999, 761.7099999999991),
    verfallend: null,
  ),
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        22091.844, 2054, 131.0, 1923.0, 0.0, 173.07, 2096.07, 2384.37, 288.2999999999997, 0.0,
        288.2999999999997, 0.08704569885610272, 29666.260000000002, 7574.416, 3085.2699999999995,
        3437.6600000000003, 623.64, 3437.6600000000003, 451.59000000000003, 1051.486, 671.49,
        737.0, 0.0, 1250.19, 62.55, 1000.0, 250.19000000000005, 62.55, 366.11, 384.68,
      ]),
      (Belegperson.person2, true, false, true, [
        35156.887, 5668, 131.0, 5537.0, 0.0, 0.0, 5537.0, 5950.0, 413.0, -0.00999999999999801,
        412.99, 0.1574940352369651, 45831.97, 10675.082999999999, 4644.459999999999, 5176.02,
        841.59, 5176.02, 254.72, 854.6030000000001, 671.49, 1222.0, 0.0, 1250.18, 62.54, 1000.0,
        250.18000000000006, 62.55, 366.11, 384.67,
      ]),
    ],
    jahr: (57248.73, 7633.07, 8334.37, 701.29),
    verfallend: null,
  ),
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        22091.844, 2054, 131.0, 1923.0, 0.0, 173.07, 2096.07, 2384.37, 288.2999999999997, 0.0,
        288.2999999999997, 0.08704569885610272, 29666.260000000002, 7574.416, 3085.2699999999995,
        3437.6600000000003, 623.64, 3437.6600000000003, 451.59000000000003, 1051.486, 671.49,
        737.0, 0.0, 1250.19, 62.55, 1000.0, 250.19000000000005, 62.55, 366.11, 384.68,
      ]),
      (Belegperson.person2, true, false, true, [
        35156.887, 5668, 131.0, 5537.0, 0.0, 0.0, 5537.0, 5950.0, 413.0, -0.00999999999999801,
        412.99, 0.1574940352369651, 45831.97, 10675.082999999999, 4644.459999999999, 5176.02,
        841.59, 5176.02, 254.72, 854.6030000000001, 671.49, 1222.0, 0.0, 1250.18, 62.54, 1000.0,
        250.18000000000006, 62.55, 366.11, 384.67,
      ]),
    ],
    jahr: (57248.73, 7633.07, 8334.37, 701.29),
    verfallend: null,
  ),
  ('krumme Cent, Kirchensteuer nur bei Person 1', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        19789.173000000003, 1477, 262.0, 1215.0, 0.0, 109.35, 1324.35, 2384.37, 1060.02,
        -249.99999999999997, 810.02, 0.061397209474089685, 29217.652000000002, 8808.499,
        3265.7299999999996, 3636.6800000000003, 841.23, 3636.6800000000003, 706.31,
        1906.0890000000002, 1342.98, 723.0, 619.98, 2500.37, 125.09, 1000.0, 1500.37, 375.09,
        732.22, 769.35,
      ]),
    ],
    jahr: (19789.173000000003, 1324.35, 2384.37, 810.02),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        11895.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2403.0, 0.0, 2331.0,
        0.0, 2331.0, 0.0, 72.0, 0.0, 572.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11895.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11931.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2367.0, 0.0, 2331.0,
        0.0, 2331.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11931.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11931.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2367.0, 0.0, 2331.0,
        0.0, 2331.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11931.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        11931.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2367.0, 0.0, 2331.0,
        0.0, 2331.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11931.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        11841.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2457.0, 0.0, 2385.0,
        0.0, 2385.0, 0.0, 72.0, 0.0, 572.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11841.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11877.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2421.0, 0.0, 2385.0,
        0.0, 2385.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11877.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11877.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2421.0, 0.0, 2385.0,
        0.0, 2385.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11877.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, kein Kind', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        11877.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2421.0, 0.0, 2385.0,
        0.0, 2385.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11877.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        12003.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2295.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 72.0, 0.0, 286.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12003.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        12039.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2259.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 36.0, 0.0, 286.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12039.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        12039.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2259.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 36.0, 0.0, 286.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12039.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        12039.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2259.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 36.0, 0.0, 286.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12039.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        12003.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2295.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 72.0, 0.0, 286.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12003.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        12039.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2259.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 36.0, 0.0, 286.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12039.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        12039.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2259.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 36.0, 0.0, 286.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12039.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('nur eine gesetzliche Rente, zwei Kinder', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        12039.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2259.0, 0.0, 2223.0,
        0.0, 2223.0, 0.0, 36.0, 0.0, 286.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (12039.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        24430.489999999998, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        28796.489999999998, 4366.0, 0.0, 4294.0, 0.0, 4294.0, 0.0, 72.0, 0.0, 1286.0, 0.0, 0.0,
        0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (24430.489999999998, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11931.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2367.0, 0.0, 2331.0,
        0.0, 2331.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        12499.49, 21, 0.0, 21.0, 0.0, 0.0, 21.0, 0.0, -21.0, 0.0, -21.0, 0.0016800685467967093,
        14498.49, 1999.0, 0.0, 1963.0, 0.0, 1963.0, 0.0, 36.0, 0.0, 725.0, 0.0, 0.0, 0.0, 1000.0,
        0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (24430.49, 21.0, 0.0, -21.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11931.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2367.0, 0.0, 2331.0,
        0.0, 2331.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        12499.49, 21, 0.0, 21.0, 0.0, 0.0, 21.0, 0.0, -21.0, 0.0, -21.0, 0.0016800685467967093,
        14498.49, 1999.0, 0.0, 1963.0, 0.0, 1963.0, 0.0, 36.0, 0.0, 725.0, 0.0, 0.0, 0.0, 1000.0,
        0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (24430.49, 21.0, 0.0, -21.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        11931.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2367.0, 0.0, 2331.0,
        0.0, 2331.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11931.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        24591.730000000003, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        29093.730000000003, 4502.0, 0.0, 4430.0, 0.0, 4430.0, 0.0, 72.0, 0.0, 1301.0, 0.0, 0.0,
        0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (24591.730000000003, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11877.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2421.0, 0.0, 2385.0,
        0.0, 2385.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        12714.730000000001, 21, 0.0, 21.0, 0.0, 0.0, 21.0, 0.0, -21.0, 0.0, -21.0,
        0.001651627679077731, 14795.730000000001, 2081.0, 0.0, 2045.0, 0.0, 2045.0, 0.0, 36.0, 0.0,
        740.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (24591.73, 21.0, 0.0, -21.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        11877.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2421.0, 0.0, 2385.0,
        0.0, 2385.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        12714.730000000001, 21, 0.0, 21.0, 0.0, 0.0, 21.0, 0.0, -21.0, 0.0, -21.0,
        0.001651627679077731, 14795.730000000001, 2081.0, 0.0, 2045.0, 0.0, 2045.0, 0.0, 36.0, 0.0,
        740.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (24591.73, 21.0, 0.0, -21.0),
    verfallend: null,
  ),
  ('beide mit Rente', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        11877.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 14298.0, 2421.0, 0.0, 2385.0,
        0.0, 2385.0, 0.0, 36.0, 0.0, 715.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (11877.0, 0.0, 0.0, 0.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        56660.399999999994, 7502, 0.0, 7502.0, 0.0, 0.0, 7502.0, 6590.0, -912.0, 250.0, -662.0,
        0.13240287749468765, 66173.4, 9513.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 72.0, 0.0,
        3306.0, 0.0, 5000.37, 1000.09, 2000.0, 3000.37, 750.09, 0.0, 0.0,
      ]),
    ],
    jahr: (56660.399999999994, 7502.0, 6590.0, -662.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6252, 0.0, 6252.0, 0.0, 0.0, 6252.0, 5950.0, -302.0, 250.0, -52.0,
        0.16930976212140908, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 3800.12, 950.03, 1000.0, 2800.12, 700.03, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        19734.0, 1505, 0.0, 1505.0, 0.0, 0.0, 1505.0, 640.0, -865.0, 0.0, -865.0,
        0.07626431539475018, 19770.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 1033.0, 0.0,
        1200.25, 50.06, 1000.0, 200.25, 50.06, 0.0, 0.0,
      ]),
    ],
    jahr: (56660.4, 7757.0, 6590.0, -917.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6252, 0.0, 6252.0, 0.0, 0.0, 6252.0, 5950.0, -302.0, 250.0, -52.0,
        0.16930976212140908, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 3800.12, 950.03, 1000.0, 2800.12, 700.03, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        19734.0, 1505, 0.0, 1505.0, 0.0, 0.0, 1505.0, 640.0, -865.0, 0.0, -865.0,
        0.07626431539475018, 19770.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 1033.0, 0.0,
        1200.25, 50.06, 1000.0, 200.25, 50.06, 0.0, 0.0,
      ]),
    ],
    jahr: (56660.4, 7757.0, 6590.0, -917.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36926.4, 6252, 0.0, 6252.0, 0.0, 0.0, 6252.0, 5950.0, -302.0, 0.0, -302.0,
        0.16930976212140908, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 5000.37, 1000.09, 1000.0, 4000.37, 1000.09, 0.0, 0.0,
      ]),
    ],
    jahr: (36926.4, 6252.0, 5950.0, -302.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        56460.399999999994, 7358, 0.0, 7358.0, 0.0, 0.0, 7358.0, 6590.0, -768.0, 250.0, -518.0,
        0.1303214288244504, 65973.4, 9513.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 72.0, 0.0, 3294.0,
        0.0, 5000.37, 1000.09, 2000.0, 3000.37, 750.09, 0.0, 0.0,
      ]),
    ],
    jahr: (56460.399999999994, 7358.0, 6590.0, -518.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6203, 0.0, 6203.0, 0.0, 0.0, 6203.0, 5950.0, -253.0, 250.0, -3.0,
        0.16798279821482734, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 3800.12, 950.03, 1000.0, 2800.12, 700.03, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        19534.0, 1414, 0.0, 1414.0, 0.0, 0.0, 1414.0, 640.0, -774.0, 0.0, -774.0,
        0.07238660796559844, 19570.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 1021.0, 0.0,
        1200.25, 50.06, 1000.0, 200.25, 50.06, 0.0, 0.0,
      ]),
    ],
    jahr: (56460.4, 7617.0, 6590.0, -777.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6203, 0.0, 6203.0, 0.0, 0.0, 6203.0, 5950.0, -253.0, 250.0, -3.0,
        0.16798279821482734, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 3800.12, 950.03, 1000.0, 2800.12, 700.03, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        19534.0, 1414, 0.0, 1414.0, 0.0, 0.0, 1414.0, 640.0, -774.0, 0.0, -774.0,
        0.07238660796559844, 19570.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 1021.0, 0.0,
        1200.25, 50.06, 1000.0, 200.25, 50.06, 0.0, 0.0,
      ]),
    ],
    jahr: (56460.4, 7617.0, 6590.0, -777.0),
    verfallend: null,
  ),
  ('Kapitalerträge mit einbehaltener Steuer', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36926.4, 6203, 0.0, 6203.0, 0.0, 0.0, 6203.0, 5950.0, -253.0, 0.0, -253.0,
        0.16798279821482734, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 5000.37, 1000.09, 1000.0, 4000.37, 1000.09, 0.0, 0.0,
      ]),
    ],
    jahr: (36926.4, 6203.0, 5950.0, -253.0),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        60590.65000000001, 8600, 3907.0, 4693.0, 0.0, 165.86, 4858.86, 8334.369999999999,
        3475.5099999999993, 0.0, 3475.5099999999993, 0.07745419466534852, 76407.96, 15817.31,
        7368.8099999999995, 8215.630000000001, 1030.05, 8215.630000000001, 196.87, 232.87, 0.0,
        3920.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 13534.869999999999, 6277.71,
      ]),
    ],
    jahr: (60590.65000000001, 4858.86, 8334.369999999999, 3475.5099999999993),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6252, 784.0, 5468.0, 0.0, 0.0, 5468.0, 5950.0, 482.0, 0.0, 482.0,
        0.1480783396161012, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0, 2631.0,
        0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 917.5899999999999, 5700.01,
      ]),
      (Belegperson.person2, true, false, true, [
        23664.25, 2500, 2116.0, 384.0, 0.0, 34.56, 418.56, 2384.37, 1965.81, 0.0, 1965.81,
        0.01622700909599924, 30004.56, 6340.3099999999995, 2904.8099999999995, 3238.63, 406.05,
        3238.63, 196.87, 196.87, 0.0, 1647.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 12617.28, 577.7,
      ]),
    ],
    jahr: (60590.65, 5886.56, 8334.37, 2447.81),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6252, 784.0, 5468.0, 0.0, 0.0, 5468.0, 5950.0, 482.0, 0.0, 482.0,
        0.1480783396161012, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0, 2631.0,
        0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 917.5899999999999, 5700.01,
      ]),
      (Belegperson.person2, true, false, true, [
        23664.25, 2500, 2116.0, 384.0, 0.0, 34.56, 418.56, 2384.37, 1965.81, 0.0, 1965.81,
        0.01622700909599924, 30004.56, 6340.3099999999995, 2904.8099999999995, 3238.63, 406.05,
        3238.63, 196.87, 196.87, 0.0, 1647.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 12617.28, 577.7,
      ]),
    ],
    jahr: (60590.65, 5886.56, 8334.37, 2447.81),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36926.4, 6252, 1507.0, 4745.0, 0.0, 0.0, 4745.0, 5950.0, 1205.0, 0.0, 1205.0,
        0.12849885177000736, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 1534.87, 6200.01,
      ]),
    ],
    jahr: (36926.4, 4745.0, 5950.0, 1205.0),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        60390.65000000001, 8454, 3607.0, 4847.0, 0.0, 170.61, 5017.61, 8334.369999999999,
        3316.7599999999993, 0.0, 3316.7599999999993, 0.08026076884418365, 76207.96, 15817.31,
        7368.8099999999995, 8215.630000000001, 1030.05, 8215.630000000001, 196.87, 232.87, 0.0,
        3908.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 13534.869999999999, 6277.71,
      ]),
    ],
    jahr: (60390.65000000001, 5017.61, 8334.369999999999, 3316.7599999999993),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6203, 634.0, 5569.0, 0.0, 0.0, 5569.0, 5950.0, 381.0, 0.0, 381.0,
        0.15081351011742275, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 917.5899999999999, 5700.01,
      ]),
      (Belegperson.person2, true, false, true, [
        23464.25, 2406, 2087.0, 319.0, 0.0, 28.71, 347.71, 2384.37, 2036.6599999999999, 0.0,
        2036.6599999999999, 0.013595150068721565, 29804.56, 6340.3099999999995, 2904.8099999999995,
        3238.63, 406.05, 3238.63, 196.87, 196.87, 0.0, 1635.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0,
        12617.28, 577.7,
      ]),
    ],
    jahr: (60390.65, 5916.71, 8334.37, 2417.66),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36926.4, 6203, 634.0, 5569.0, 0.0, 0.0, 5569.0, 5950.0, 381.0, 0.0, 381.0,
        0.15081351011742275, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0,
        2631.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 917.5899999999999, 5700.01,
      ]),
      (Belegperson.person2, true, false, true, [
        23464.25, 2406, 2087.0, 319.0, 0.0, 28.71, 347.71, 2384.37, 2036.6599999999999, 0.0,
        2036.6599999999999, 0.013595150068721565, 29804.56, 6340.3099999999995, 2904.8099999999995,
        3238.63, 406.05, 3238.63, 196.87, 196.87, 0.0, 1635.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0,
        12617.28, 577.7,
      ]),
    ],
    jahr: (60390.65, 5916.71, 8334.37, 2417.66),
    verfallend: null,
  ),
  ('beide Töpfe nach § 35a, gemeinsam und je Person', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36926.4, 6203, 1207.0, 4996.0, 0.0, 0.0, 4996.0, 5950.0, 954.0, 0.0, 954.0,
        0.1352961566792322, 46403.4, 9477.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 36.0, 0.0, 2631.0,
        0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 1534.87, 6200.01,
      ]),
    ],
    jahr: (36926.4, 4996.0, 5950.0, 954.0),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        50896.78, 5938, 0.0, 5938.0, 0.0, 534.42, 6472.42, 3232.13, -3240.29, 0.0, -3240.29,
        0.11666749841542039, 60828.03, 9931.25, 4650.0, 4773.63, 406.05, 4773.63, 507.62, 507.62,
        0.0, 2985.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50896.78, 6472.42, 3232.13, -3240.29),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        23453.64, 2445, 0.0, 2445.0, 0.0, 220.05, 2665.05, 2384.37, -280.6800000000003, 0.0,
        -280.6800000000003, 0.1042482105123128, 30004.56, 6550.92, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 407.48, 407.48, 0.0, 1647.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        27443.14, 3507, 0.0, 3507.0, 0.0, 315.63, 3822.63, 847.76, -2974.87, 0.0, -2974.87,
        0.12779149907772944, 30823.47, 3380.33, 1745.19, 1535.0, 0.0, 1535.0, 100.13999999999999,
        100.13999999999999, 0.0, 1696.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50896.78, 6487.68, 3232.13, -3255.55),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        23453.64, 2445, 0.0, 2445.0, 0.0, 220.05, 2665.05, 2384.37, -280.6800000000003, 0.0,
        -280.6800000000003, 0.1042482105123128, 30004.56, 6550.92, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 407.48, 407.48, 0.0, 1647.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        27443.14, 3507, 0.0, 3507.0, 0.0, 315.63, 3822.63, 847.76, -2974.87, 0.0, -2974.87,
        0.12779149907772944, 30823.47, 3380.33, 1745.19, 1535.0, 0.0, 1535.0, 100.13999999999999,
        100.13999999999999, 0.0, 1696.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50896.78, 6487.68, 3232.13, -3255.55),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        23423.49, 2437, 0.0, 2437.0, 0.0, 219.33, 2656.33, 2384.37, -271.96000000000004, 0.0,
        -271.96000000000004, 0.10404085813002246, 30004.56, 6581.07, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 437.63, 437.63, 0.0, 1647.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (23423.49, 2656.33, 2384.37, -271.96000000000004),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        50461.78, 5738, 0.0, 5738.0, 0.0, 516.42, 6254.42, 3232.13, -3022.29, 0.0, -3022.29,
        0.11370982157189065, 60428.03, 9966.25, 4650.0, 4808.63, 406.05, 4808.63, 507.62, 507.62,
        0.0, 2961.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50461.78, 6254.42, 3232.13, -3022.29),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        23253.64, 2351, 0.0, 2351.0, 0.0, 211.59, 2562.59, 2384.37, -178.22000000000025, 0.0,
        -178.22000000000025, 0.10110245105712483, 29804.56, 6550.92, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 407.48, 407.48, 0.0, 1635.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        27208.14, 3400, 0.0, 3400.0, 0.0, 306.0, 3706.0, 847.76, -2858.24, 0.0, -2858.24,
        0.12496260310333598, 30623.47, 3415.33, 1745.19, 1570.0, 0.0, 1570.0, 100.13999999999999,
        100.13999999999999, 0.0, 1684.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50461.78, 6268.59, 3232.13, -3036.46),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        23253.64, 2351, 0.0, 2351.0, 0.0, 211.59, 2562.59, 2384.37, -178.22000000000025, 0.0,
        -178.22000000000025, 0.10110245105712483, 29804.56, 6550.92, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 407.48, 407.48, 0.0, 1635.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        27208.14, 3400, 0.0, 3400.0, 0.0, 306.0, 3706.0, 847.76, -2858.24, 0.0, -2858.24,
        0.12496260310333598, 30623.47, 3415.33, 1745.19, 1570.0, 0.0, 1570.0, 100.13999999999999,
        100.13999999999999, 0.0, 1684.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50461.78, 6268.59, 3232.13, -3036.46),
    verfallend: null,
  ),
  ('gezahlte und erstattete Kirchensteuer als Beleg', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        23223.49, 2344, 0.0, 2344.0, 0.0, 210.96, 2554.96, 2384.37, -170.59000000000015, 0.0,
        -170.59000000000015, 0.10093228881619429, 29804.56, 6581.07, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 437.63, 437.63, 0.0, 1635.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (23223.49, 2554.96, 2384.37, -170.59000000000015),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        50712.64200000001, 5890, 0.0, 5890.0, 0.0, 208.16, 6098.16, 8334.369999999999,
        2236.209999999999, 0.0, 2236.209999999999, 0.11614460946444083, 76407.96,
        22981.868000000002, 7368.8099999999995, 8215.630000000001, 1030.05, 8215.630000000001,
        196.87, 7397.428, 3730.45, 1017.0, 2713.45, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50712.64200000001, 6098.16, 8334.369999999999, 2236.209999999999),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        32400.756000000005, 4903, 0.0, 4903.0, 0.0, 0.0, 4903.0, 5950.0, 1047.0, 0.0, 1047.0,
        0.15132362960913626, 46403.4, 13041.414, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 3600.414,
        1425.23, 464.0, 961.23, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        18058.886, 1097, 0.0, 1097.0, 0.0, 98.73, 1195.73, 2384.37, 1188.6399999999999, 0.0,
        1188.6399999999999, 0.060745718202108376, 30004.56, 9940.454, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 196.87, 3797.014, 2305.2200000000003, 300.0, 2005.2200000000003, 0.0, 0.0,
        1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50459.65, 6098.73, 8334.37, 2235.64),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        32400.756000000005, 4903, 0.0, 4903.0, 0.0, 0.0, 4903.0, 5950.0, 1047.0, 0.0, 1047.0,
        0.15132362960913626, 46403.4, 13041.414, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 3600.414,
        1425.23, 464.0, 961.23, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        18058.886, 1097, 0.0, 1097.0, 0.0, 98.73, 1195.73, 2384.37, 1188.6399999999999, 0.0,
        1188.6399999999999, 0.060745718202108376, 30004.56, 9940.454, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 196.87, 3797.014, 2305.2200000000003, 300.0, 2005.2200000000003, 0.0, 0.0,
        1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50459.65, 6098.73, 8334.37, 2235.64),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        28095.392, 3686, 0.0, 3686.0, 0.0, 0.0, 3686.0, 5950.0, 2264.0, 0.0, 2264.0,
        0.1311958914828453, 46403.4, 15921.558, 4464.0, 4977.0, 624.0, 4977.0, 0.0,
        6480.558000000001, 2850.45, 464.0, 2386.45, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (28095.392, 3686.0, 5950.0, 2264.0),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        50508.64200000001, 5750, 0.0, 5750.0, 0.0, 202.39, 5952.39, 8334.369999999999,
        2381.9799999999987, 0.0, 2381.9799999999987, 0.11384190452002252, 76207.96,
        22981.868000000002, 7368.8099999999995, 8215.630000000001, 1030.05, 8215.630000000001,
        196.87, 7397.428, 3730.45, 1013.0, 2717.45, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50508.64200000001, 5952.39, 8334.369999999999, 2381.9799999999987),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        32400.756000000005, 4857, 0.0, 4857.0, 0.0, 0.0, 4857.0, 5950.0, 1093.0, 0.0, 1093.0,
        0.14990390964951555, 46403.4, 13041.414, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 3600.414,
        1425.23, 464.0, 961.23, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        17856.886, 1007, 0.0, 1007.0, 0.0, 90.63, 1097.63, 2384.37, 1286.7399999999998, 0.0,
        1286.7399999999998, 0.05639281115419564, 29804.56, 9940.454, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 196.87, 3797.014, 2305.2200000000003, 298.0, 2007.2200000000003, 0.0, 0.0,
        1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50257.65, 5954.63, 8334.37, 2379.74),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        32400.756000000005, 4857, 0.0, 4857.0, 0.0, 0.0, 4857.0, 5950.0, 1093.0, 0.0, 1093.0,
        0.14990390964951555, 46403.4, 13041.414, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 3600.414,
        1425.23, 464.0, 961.23, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        17856.886, 1007, 0.0, 1007.0, 0.0, 90.63, 1097.63, 2384.37, 1286.7399999999998, 0.0,
        1286.7399999999998, 0.05639281115419564, 29804.56, 9940.454, 2904.8099999999995, 3238.63,
        406.05, 3238.63, 196.87, 3797.014, 2305.2200000000003, 298.0, 2007.2200000000003, 0.0, 0.0,
        1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50257.65, 5954.63, 8334.37, 2379.74),
    verfallend: null,
  ),
  ('drei Kinder mit Betreuung, Schulgeld und Belastungen', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        28095.392, 3642, 0.0, 3642.0, 0.0, 0.0, 3642.0, 5950.0, 2308.0, 0.0, 2308.0,
        0.12962979836693506, 46403.4, 15921.558, 4464.0, 4977.0, 624.0, 4977.0, 0.0,
        6480.558000000001, 2850.45, 464.0, 2386.45, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (28095.392, 3642.0, 5950.0, 2308.0),
    verfallend: null,
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36712.4, 2336, 160.0, 2176.0, 0.0, 0.0, 2176.0, 5950.0, 3774.0, 0.030000000000001137,
        3774.03, 0.05927152678658981, 46403.4, 9691.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 250.0,
        0.0, 2167.0, 0.0, 2600.01, 150.03, 2000.0, 600.0100000000002, 150.0, 0.0, 800.03,
      ]),
    ],
    jahr: (36712.4, 2176.0, 5950.0, 3774.03),
    verfallend: null,
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36837.4, 6225, 80.0, 6145.0, 0.0, 0.0, 6145.0, 5950.0, -195.0, 0.01999999999999602,
        -194.98000000000002, 0.16681416169436497, 46403.4, 9566.0, 4464.0, 4977.0, 624.0, 4977.0,
        0.0, 125.0, 0.0, 2631.0, 0.0, 1300.01, 75.02, 1000.0, 300.01, 75.0, 0.0, 400.02,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 80.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.010000000000005116, 0.010000000000005116,
        0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 1300.0, 75.01, 1000.0,
        300.0, 75.0, 0.0, 400.01,
      ]),
    ],
    jahr: (36837.4, 6145.0, 5950.0, -194.98),
    verfallend: (Belegperson.person2, 525.01, 1300.0, 75.01),
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36837.4, 6225, 80.0, 6145.0, 0.0, 0.0, 6145.0, 5950.0, -195.0, 0.01999999999999602,
        -194.98000000000002, 0.16681416169436497, 46403.4, 9566.0, 4464.0, 4977.0, 624.0, 4977.0,
        0.0, 125.0, 0.0, 2631.0, 0.0, 1300.01, 75.02, 1000.0, 300.01, 75.0, 0.0, 400.02,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 80.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.010000000000005116, 0.010000000000005116,
        0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 1300.0, 75.01, 1000.0,
        300.0, 75.0, 0.0, 400.01,
      ]),
    ],
    jahr: (36837.4, 6145.0, 5950.0, -194.98),
    verfallend: (Belegperson.person2, 525.01, 1300.0, 75.01),
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36712.4, 6187, 160.0, 6027.0, 0.0, 0.0, 6027.0, 5950.0, -77.0, -249.97, -326.97,
        0.164167965047232, 46403.4, 9691.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 250.0, 0.0, 2631.0,
        0.0, 2600.01, 150.03, 1000.0, 1600.0100000000002, 400.0, 0.0, 800.03,
      ]),
    ],
    jahr: (36712.4, 6027.0, 5950.0, -326.97),
    verfallend: null,
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36712.4, 2254, 120.0, 2134.0, 0.0, 0.0, 2134.0, 5950.0, 3816.0, 0.030000000000001137,
        3816.03, 0.05812749915559865, 46403.4, 9691.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 250.0,
        0.0, 2167.0, 0.0, 2600.01, 150.03, 2000.0, 600.0100000000002, 150.0, 0.0, 800.03,
      ]),
    ],
    jahr: (36712.4, 2134.0, 5950.0, 3816.03),
    verfallend: null,
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36837.4, 6176, 60.0, 6116.0, 0.0, 0.0, 6116.0, 5950.0, -166.0, 0.01999999999999602,
        -165.98000000000002, 0.16602691829499366, 46403.4, 9566.0, 4464.0, 4977.0, 624.0, 4977.0,
        0.0, 125.0, 0.0, 2631.0, 0.0, 1300.01, 75.02, 1000.0, 300.01, 75.0, 0.0, 400.02,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 60.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.010000000000005116, 0.010000000000005116,
        0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 1300.0, 75.01, 1000.0,
        300.0, 75.0, 0.0, 400.01,
      ]),
    ],
    jahr: (36837.4, 6116.0, 5950.0, -165.98),
    verfallend: (Belegperson.person2, 525.01, 1300.0, 75.01),
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        36837.4, 6176, 60.0, 6116.0, 0.0, 0.0, 6116.0, 5950.0, -166.0, 0.01999999999999602,
        -165.98000000000002, 0.16602691829499366, 46403.4, 9566.0, 4464.0, 4977.0, 624.0, 4977.0,
        0.0, 125.0, 0.0, 2631.0, 0.0, 1300.01, 75.02, 1000.0, 300.01, 75.0, 0.0, 400.02,
      ]),
      (Belegperson.person2, false, false, false, [
        0.0, 0, 60.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.010000000000005116, 0.010000000000005116,
        0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 0.0, 0.0, 125.0, 0.0, 0.0, 0.0, 1300.0, 75.01, 1000.0,
        300.0, 75.0, 0.0, 400.01,
      ]),
    ],
    jahr: (36837.4, 6116.0, 5950.0, -165.98),
    verfallend: (Belegperson.person2, 525.01, 1300.0, 75.01),
  ),
  ('eine Erklärung ohne Lohn, ihre Hälften verfallen', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        36712.4, 6138, 120.0, 6018.0, 0.0, 0.0, 6018.0, 5950.0, -68.0, -249.97, -317.97,
        0.16392281626916247, 46403.4, 9691.0, 4464.0, 4977.0, 624.0, 4977.0, 0.0, 250.0, 0.0,
        2631.0, 0.0, 2600.01, 150.03, 1000.0, 1600.0100000000002, 400.0, 0.0, 800.03,
      ]),
    ],
    jahr: (36712.4, 6018.0, 5950.0, -317.97),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        187495.6, 56476, 0.0, 56476.0, 1877.34, 0.0, 58353.34, 62625.6, 4272.260000000002, 0.0,
        4272.260000000002, 0.30121240178436187, 221540.0, 34044.4, 18860.4, 15112.0, 0.0, 15112.0,
        0.0, 72.0, 0.0, 12628.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (187495.6, 58353.34, 62625.6, 4272.260000000002),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        93747.8, 28238, 0.0, 28238.0, 938.67, 0.0, 29176.67, 31312.8, 2136.130000000001, 0.0,
        2136.130000000001, 0.30121240178436187, 110770.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7089.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        93747.8, 28238, 0.0, 28238.0, 938.67, 0.0, 29176.67, 31312.8, 2136.130000000001, 0.0,
        2136.130000000001, 0.30121240178436187, 110770.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7089.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (187495.6, 58353.34, 62625.6, 4272.26),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        93747.8, 28238, 0.0, 28238.0, 938.67, 0.0, 29176.67, 31312.8, 2136.130000000001, 0.0,
        2136.130000000001, 0.30121240178436187, 110770.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7089.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        93747.8, 28238, 0.0, 28238.0, 938.67, 0.0, 29176.67, 31312.8, 2136.130000000001, 0.0,
        2136.130000000001, 0.30121240178436187, 110770.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7089.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (187495.6, 58353.34, 62625.6, 4272.26),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        93747.8, 28238, 0.0, 28238.0, 938.67, 0.0, 29176.67, 31312.8, 2136.130000000001, 0.0,
        2136.130000000001, 0.30121240178436187, 110770.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7089.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (93747.8, 29176.67, 31312.8, 2136.130000000001),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        187095.6, 56096, 0.0, 56096.0, 1832.12, 0.0, 57928.12, 62625.6, 4697.479999999996, 0.0,
        4697.479999999996, 0.29982532993827754, 221140.0, 34044.4, 18860.4, 15112.0, 0.0, 15112.0,
        0.0, 72.0, 0.0, 12604.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (187095.6, 57928.12, 62625.6, 4697.479999999996),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        93547.8, 28048, 0.0, 28048.0, 916.06, 0.0, 28964.06, 31312.8, 2348.739999999998, 0.0,
        2348.739999999998, 0.29982532993827754, 110570.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7075.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        93547.8, 28048, 0.0, 28048.0, 916.06, 0.0, 28964.06, 31312.8, 2348.739999999998, 0.0,
        2348.739999999998, 0.29982532993827754, 110570.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7075.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (187095.6, 57928.12, 62625.6, 4697.48),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        93547.8, 28048, 0.0, 28048.0, 916.06, 0.0, 28964.06, 31312.8, 2348.739999999998, 0.0,
        2348.739999999998, 0.29982532993827754, 110570.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7075.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        93547.8, 28048, 0.0, 28048.0, 916.06, 0.0, 28964.06, 31312.8, 2348.739999999998, 0.0,
        2348.739999999998, 0.29982532993827754, 110570.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7075.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (187095.6, 57928.12, 62625.6, 4697.48),
    verfallend: null,
  ),
  ('Milderungszone des Solidaritätszuschlags', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        93547.8, 28048, 0.0, 28048.0, 916.06, 0.0, 28964.06, 31312.8, 2348.739999999998, 0.0,
        2348.739999999998, 0.29982532993827754, 110570.0, 17022.2, 9430.2, 7556.0, 0.0, 7556.0,
        0.0, 36.0, 0.0, 7075.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (93547.8, 28964.06, 31312.8, 2348.739999999998),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, true, true, [
        59613.67, 8324, 0.0, 8324.0, 0.0, 641.59, 8965.59, 2100.0, -6865.59, 0.0, -6865.59,
        0.13963240310485833, 59685.67, 72.0, 0.0, 0.0, 0.0, 0.0, 0.0, 72.0, 0.0, 2916.0, 0.0, 0.0,
        0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (59613.67, 8965.59, 2100.0, -6865.59),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        51079.67, 10929, 0.0, 10929.0, 0.0, 983.61, 11912.61, 2100.0, -9812.61, 0.0, -9812.61,
        0.213959878754111, 51115.67, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 2914.0, 0.0, 0.0,
        0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, true, true, [
        8534.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 8570.0, 36.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 36.0, 0.0, 429.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (59613.67, 11912.61, 2100.0, -9812.61),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        51079.67, 10929, 0.0, 10929.0, 0.0, 983.61, 11912.61, 2100.0, -9812.61, 0.0, -9812.61,
        0.213959878754111, 51115.67, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 2914.0, 0.0, 0.0,
        0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, true, true, [
        8534.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 8570.0, 36.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 36.0, 0.0, 429.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (59613.67, 11912.61, 2100.0, -9812.61),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        51079.67, 10929, 0.0, 10929.0, 0.0, 983.61, 11912.61, 2100.0, -9812.61, 0.0, -9812.61,
        0.213959878754111, 51115.67, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 2914.0, 0.0, 0.0,
        0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (51079.67, 11912.61, 2100.0, -9812.61),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, true, true, [
        59213.67, 8124, 0.0, 8124.0, 0.0, 627.93, 8751.93, 2100.0, -6651.93, 0.0, -6651.93,
        0.13719804903158342, 59285.67, 72.0, 0.0, 0.0, 0.0, 0.0, 0.0, 72.0, 0.0, 2892.0, 0.0, 0.0,
        0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (59213.67, 8751.93, 2100.0, -6651.93),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        50879.67, 10791, 0.0, 10791.0, 0.0, 971.19, 11762.19, 2100.0, -9662.19, 0.0, -9662.19,
        0.2120886397258473, 50915.67, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 2902.0, 0.0, 0.0,
        0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, true, true, [
        8334.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 8370.0, 36.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 36.0, 0.0, 419.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (59213.67, 11762.19, 2100.0, -9662.19),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        50879.67, 10791, 0.0, 10791.0, 0.0, 971.19, 11762.19, 2100.0, -9662.19, 0.0, -9662.19,
        0.2120886397258473, 50915.67, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 2902.0, 0.0, 0.0,
        0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, true, true, [
        8334.0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 8370.0, 36.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 36.0, 0.0, 419.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (59213.67, 11762.19, 2100.0, -9662.19),
    verfallend: null,
  ),
  ('Nachzahlung bei zu wenig einbehaltener Lohnsteuer', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        50879.67, 10791, 0.0, 10791.0, 0.0, 971.19, 11762.19, 2100.0, -9662.19, 0.0, -9662.19,
        0.2120886397258473, 50915.67, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 36.0, 0.0, 2902.0, 0.0, 0.0,
        0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (50879.67, 11762.19, 2100.0, -9662.19),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.zusammen, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        55654.69999999999, 7224, 0.0, 7224.0, 0.0, 0.0, 7224.0, 11330.33, 4106.33, 0.0, 4106.33,
        0.12980035828061245, 73124.70999999999, 17470.010000000002, 5673.0, 11725.01, 0.0,
        11725.01, 0.0, 72.0, 0.0, 2260.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (55654.69999999999, 7224.0, 11330.33, 4106.33),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.einzeln, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        41466.21, 7677, 0.0, 7677.0, 0.0, 0.0, 7677.0, 11020.33, 3343.33, 0.0, 3343.33,
        0.18513869485540155, 53567.21, 12101.0, 5673.0, 6392.0, 0.0, 6392.0, 0.0, 36.0, 0.0,
        1478.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        14188.49, 288, 0.0, 288.0, 0.0, 0.0, 288.0, 310.0, 22.0, 0.0, 22.0, 0.020298143072307203,
        19557.5, 5369.01, 0.0, 5333.01, 0.0, 5333.01, 0.0, 36.0, 0.0, 433.0, 0.0, 0.0, 0.0, 1000.0,
        0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (55654.7, 7965.0, 11330.33, 3365.33),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.unverheiratet, 2026): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        41466.21, 7677, 0.0, 7677.0, 0.0, 0.0, 7677.0, 11020.33, 3343.33, 0.0, 3343.33,
        0.18513869485540155, 53567.21, 12101.0, 5673.0, 6392.0, 0.0, 6392.0, 0.0, 36.0, 0.0,
        1478.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        14188.49, 288, 0.0, 288.0, 0.0, 0.0, 288.0, 310.0, 22.0, 0.0, 22.0, 0.020298143072307203,
        19557.5, 5369.01, 0.0, 5333.01, 0.0, 5333.01, 0.0, 36.0, 0.0, 433.0, 0.0, 0.0, 0.0, 1000.0,
        0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (55654.7, 7965.0, 11330.33, 3365.33),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.allein, 2026): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        41466.21, 7677, 0.0, 7677.0, 0.0, 0.0, 7677.0, 11020.33, 3343.33, 0.0, 3343.33,
        0.18513869485540155, 53567.21, 12101.0, 5673.0, 6392.0, 0.0, 6392.0, 0.0, 36.0, 0.0,
        1478.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (41466.21, 7677.0, 11020.33, 3343.33),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.zusammen, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        55454.69999999999, 7082, 0.0, 7082.0, 0.0, 0.0, 7082.0, 11330.33, 4248.33, 0.0, 4248.33,
        0.12770784081421416, 72924.70999999999, 17470.010000000002, 5673.0, 11725.01, 0.0,
        11725.01, 0.0, 72.0, 0.0, 2252.0, 0.0, 0.0, 0.0, 2000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (55454.69999999999, 7082.0, 11330.33, 4248.33),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.einzeln, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        41466.21, 7623, 0.0, 7623.0, 0.0, 0.0, 7623.0, 11020.33, 3397.33, 0.0, 3397.33,
        0.18383642970987704, 53567.21, 12101.0, 5673.0, 6392.0, 0.0, 6392.0, 0.0, 36.0, 0.0,
        1478.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        13988.49, 218, 0.0, 218.0, 0.0, 0.0, 218.0, 310.0, 92.0, 0.0, 92.0, 0.015584241043886796,
        19357.5, 5369.01, 0.0, 5333.01, 0.0, 5333.01, 0.0, 36.0, 0.0, 427.0, 0.0, 0.0, 0.0, 1000.0,
        0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (55454.7, 7841.0, 11330.33, 3489.33),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.unverheiratet, 2027): (
    erklaerungen: [
      (Belegperson.person1, true, false, true, [
        41466.21, 7623, 0.0, 7623.0, 0.0, 0.0, 7623.0, 11020.33, 3397.33, 0.0, 3397.33,
        0.18383642970987704, 53567.21, 12101.0, 5673.0, 6392.0, 0.0, 6392.0, 0.0, 36.0, 0.0,
        1478.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      (Belegperson.person2, true, false, true, [
        13988.49, 218, 0.0, 218.0, 0.0, 0.0, 218.0, 310.0, 92.0, 0.0, 92.0, 0.015584241043886796,
        19357.5, 5369.01, 0.0, 5333.01, 0.0, 5333.01, 0.0, 36.0, 0.0, 427.0, 0.0, 0.0, 0.0, 1000.0,
        0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (55454.7, 7841.0, 11330.33, 3489.33),
    verfallend: null,
  ),
  ('Erstattung bei hohen Werbungskosten', Steuerform.allein, 2027): (
    erklaerungen: [
      (Belegperson.gemeinsam, true, false, true, [
        41466.21, 7623, 0.0, 7623.0, 0.0, 0.0, 7623.0, 11020.33, 3397.33, 0.0, 3397.33,
        0.18383642970987704, 53567.21, 12101.0, 5673.0, 6392.0, 0.0, 6392.0, 0.0, 36.0, 0.0,
        1478.0, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0, 0.0, 0.0,
      ]),
    ],
    jahr: (41466.21, 7623.0, 11020.33, 3397.33),
    verfallend: null,
  ),
};

void main() {
  final satz2026 = Parametersatz.ausSeed(2026, steuerparameter2026);
  final satz2027 = Parametersatz(2027, {
    for (final p in steuerparameter2026) p.schluessel: p.wert,
    for (final p in steuerparameter2027) p.schluessel: p.wert,
  });

  /// Vergleicht alle Fälle und gibt sie zurück, um das Raster selbst zu prüfen.
  List<Steuerschaetzung> raster(
    Parametersatz satz,
    List<int> kinderzahlen,
    List<_Kapital> kapital,
  ) {
    final faelle = <Steuerschaetzung>[];
    for (final MapEntry(key: name1, value: person1) in _profile.entries) {
      for (final MapEntry(key: name2, value: person2) in _profile.entries) {
        for (final kinder in kinderzahlen) {
          for (final k in kapital) {
            for (final MapEntry(key: belegname, value: belege) in _belegsaetze.entries) {
              final (:neu, :alt) = _rechne(
                form: Steuerform.zusammen,
                person1: person1,
                person2: person2,
                kinder: kinder,
                kapital: k,
                belege: belege,
                parameter: satz,
              );
              _vergleiche(neu, alt, '$name1 / $name2, $kinder Kinder, $k, $belegname');
              faelle.add(neu);
            }
          }
        }
      }
    }
    return faelle;
  }

  test('gemeinsame Erklärung: jeder Betrag wie in der eingefrorenen Rechnung', () {
    final faelle = raster(satz2026, const [0, 1, 3], _kapital);
    expect(faelle, hasLength(4860));

    // Das Raster trifft die Stellen, an denen eine Abweichung entstehen könnte.
    final freigrenze = 2 * satz2026.wert('P_SoliFG');
    void trifft(String was, bool Function(Steuerschaetzung s) bedingung) =>
        expect(faelle.any(bedingung), isTrue, reason: was);
    trifft(
      'Milderungszone',
      (s) =>
          s.festzusetzendeSteuer > freigrenze &&
          s.solidaritaetszuschlag < s.festzusetzendeSteuer * 0.055 - 1,
    );
    trifft('Kirchensteuer', (s) => s.kirchensteuer > 0);
    trifft('abziehbare Belastungen', (s) => s.abziehbareBelastungen > 0);
    trifft('Höchstbetrag Kinderbetreuung', (s) => s.person1.kinderbetreuung == 4800 * 3 / 2);
    trifft('Höchstbetrag Schulgeld', (s) => s.person2.schulgeld == 5000 * 3 / 2);
    trifft('Höchstbetrag § 35a', (s) => s.ermaessigung35a == 5200);
    trifft(
      'Steuer durch § 35a auf 0',
      (s) => s.einkommensteuerTarif > 0 && s.festzusetzendeSteuer == 0,
    );
    trifft('Aktivrente', (s) => s.person1.aktivrente > 0);
    trifft('Abgeltungsteuer', (s) => s.abgeltungsteuer > 0);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('gemeinsame Erklärung: ebenso mit den Werten für 2027', () {
    expect(satz2027.wert('P_HWQuote'), isNot(satz2026.wert('P_HWQuote')));
    expect(raster(satz2027, const [1], [_kapital.last]), hasLength(405));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('eine Person: Steuer und Ergebnis wie früher ohne Zusammenveranlagung', () {
    // Ohne gemeinsame Belege, Belastungen, Kinderbetreuung und Schulgeld – nur
    // dort rechnete die frühere Fassung für eine Person anders.
    const ausgenommen = {
      'Kinderbetreuung',
      'Schulgeld',
      'Krankheitskosten',
      'Pflege / Behinderung',
    };
    final eigene = [
      for (final b in _belegsaetze['Belege von Person 1']!)
        if (!ausgenommen.contains(b.kategorie)) b,
    ];
    var faelle = 0;
    for (final MapEntry(key: name, value: person1) in _profile.entries) {
      for (final kinder in [0, 1, 3]) {
        for (final k in _kapital) {
          for (final belege in [const <_Beleg>[], eigene]) {
            final (:neu, :alt) = _rechne(
              form: Steuerform.allein,
              person1: person1,
              person2: const Personenangaben(),
              kinder: kinder,
              kapital: k,
              belege: belege,
              parameter: satz2026,
            );
            final fall = '$name, $kinder Kinder, $k, ${belege.length} Belege';
            _gleich(neu.festzusetzendeSteuer, alt.festzusetzendeSteuer, fall, 'festzusetzen');
            _gleich(neu.erstattung, alt.erstattung, fall, 'erstattung');
            faelle++;
          }
        }
      }
    }
    expect(faelle, 9 * 3 * 4 * 2);
  });

  test('gemeinsame Erklärung: Jahrgang 1955 und ohne Geburtsdatum wie eingefroren', () {
    final jahrgang1955 = [
      for (final geburtsdatum in [
        DateTime.utc(1955),
        DateTime.utc(1955, 6, 17),
        DateTime.utc(1955, 12, 31),
      ]) ...[
        _geboren(geburtsdatum, rente: 1500),
        _geboren(geburtsdatum, rente: 1433.33, kirche: true),
        _geboren(geburtsdatum, status: statusRentnerMitJob, rente: 987.65, lohn: 31234.56),
      ],
    ];
    // Ohne Geburtsdatum beginnt keine Rente, auch wenn ein Betrag eingetragen ist.
    final ohneGeburtsdatum = [
      const Personenangaben(),
      _geboren(null, rente: 1500),
      _geboren(null, status: 'Arbeitnehmer', lohn: 48000.01),
      _geboren(null, status: 'Arbeitnehmer', lohn: 27654.32, kirche: true),
    ];
    var faelle = 0;
    final personen = [...jahrgang1955, ...ohneGeburtsdatum];
    for (final satz in [satz2026, satz2027]) {
      for (final (i, person1) in personen.indexed) {
        for (final (j, person2) in personen.indexed) {
          for (final kinder in [0, 2]) {
            for (final belege in ['keine Belege', 'gemeinsame Belege']) {
              final (:neu, :alt) = _rechne(
                form: Steuerform.zusammen,
                person1: person1,
                person2: person2,
                kinder: kinder,
                kapital: _kapital.last,
                belege: _belegsaetze[belege]!,
                parameter: satz,
              );
              _vergleiche(neu, alt, '${satz.jahr}, $i / $j, $kinder Kinder, $belege');
              faelle++;
              // Der Fall ist nicht leer: Rente gibt es genau bei Jahrgang 1955.
              expect(neu.person1.gesetzlicheRente > 0, i < jahrgang1955.length);
              expect(neu.person2.gesetzlicheRente > 0, j < jahrgang1955.length);
            }
          }
        }
      }
    }
    expect(faelle, 2 * 13 * 13 * 2 * 2);
  });

  test('geboren ab dem 01.01.1940: ohne Angabe zu Kindern wie eingefroren', () {
    final person = _geboren(DateTime.utc(1940), rente: 1500);
    for (final satz in [satz2026, satz2027]) {
      for (final kinder in [0, 2]) {
        final (:neu, :alt) = _rechne(
          form: Steuerform.zusammen,
          person1: person,
          person2: const Personenangaben(),
          kinder: kinder,
          kapital: _ohneKapital,
          belege: const [],
          parameter: satz,
        );
        _vergleiche(neu, alt, '${satz.jahr}, $kinder Kinder');
      }
    }
  });

  test('geboren vor dem 01.01.1940: ohne Kinder fällt der Zuschlag für Kinderlose weg', () {
    final person = _geboren(DateTime.utc(1939, 12, 31), rente: 1500);
    // Zwölfmal 131,25 € Krankenversicherung und zwölfmal 54 € statt 63 €
    // (2026) oder 67,50 € (2027) Pflegeversicherung.
    for (final (satz, vorher) in [(satz2026, 2331.0), (satz2027, 2385.0)]) {
      for (final (kinder, soll) in [(0, vorher), (2, 2223.0)]) {
        final (:neu, :alt) = _rechne(
          form: Steuerform.zusammen,
          person1: person,
          person2: const Personenangaben(),
          kinder: kinder,
          kapital: _ohneKapital,
          belege: const [],
          parameter: satz,
        );
        final fall = '${satz.jahr}, $kinder Kinder';
        expect(alt.person1.basisKvPv, soll, reason: fall);
        expect(neu.person1.basisKvPv, 2223, reason: fall);
        expect(neu.person1.pflegebeitragsgrund, Pflegebeitragsgrund.vor1940, reason: fall);
        expect(
          neu.zuVersteuerndesEinkommen - alt.zuVersteuerndesEinkommen,
          soll - 2223,
          reason: fall,
        );
      }
    }
  });

  group('Ohne Vorauszahlungen', () {
    /// Rechnet [ohne] mit [raten] noch einmal; jeder Betrag muss gleich sein.
    void pruefe(Steuerschaetzung ohne, Ratenlage raten, String fall) {
      final mit = Steuerschaetzung.berechne(
        haushalt: ohne.haushalt,
        person1: ohne.person1.angaben,
        person2: ohne.person2.angaben,
        belege: ohne.belege.belege,
        parameter: ohne.parameter,
        raten: raten,
      );
      for (final MapEntry(key: name, value: wert) in _jahreswerte.entries) {
        _gleich(wert(mit), wert(ohne), fall, name);
      }
      _gleich(mit.lohnabzug, ohne.bereitsGezahlt, fall, 'lohnabzug');
      _gleich(mit.vorauszahlungen, 0, fall, 'vorauszahlungen');
      _gleich(mit.vorauszahlungenGeplant, 0, fall, 'vorauszahlungenGeplant');
      if (mit.verfallend != ohne.verfallend) fail('$fall: verfallend');
      final paare = [(mit.person1, ohne.person1), (mit.person2, ohne.person2)];
      for (final MapEntry(key: name, value: wert) in _personenwerte.entries) {
        _gleich(mit.summe((p) => wert(p)), ohne.summe((p) => wert(p)), fall, 'Summe $name');
        for (final (a, b) in paare) {
          _gleich(wert(a), wert(b), fall, name);
        }
      }
      for (final (a, b) in paare) {
        _gleich(mit.zuVersteuerndesEinkommenVon(a), ohne.zuVersteuerndesEinkommenVon(b), fall,
            'zuVersteuerndesEinkommenVon');
        _gleich(mit.einkommensteuerVon(a), ohne.einkommensteuerVon(b), fall, 'einkommensteuerVon');
      }
      _gleich(mit.erklaerungen.length, ohne.erklaerungen.length, fall, 'Erklärungen');
      for (final (i, e) in mit.erklaerungen.indexed) {
        final o = ohne.erklaerungen[i];
        final von = '$fall, ${e.schluessel.person.bezeichnung}';
        _gleich(e.zaehlt, o.zaehlt, von, 'zaehlt');
        for (final MapEntry(key: name, value: wert) in _erklaerungswerte.entries) {
          _gleich(wert(e), wert(o), von, name);
        }
      }
    }

    /// Ohne den Parameter, mit einem Jahr ohne Raten und mit einer leeren Liste.
    void pruefeBeide(Steuerschaetzung ohne, String fall) {
      final leer = ratenlage(
        const [],
        jahr: ohne.steuerjahr,
        formVon: (_) => ohne.form,
        stichtag: DateTime.utc(ohne.steuerjahr, 7, 1),
      );
      pruefe(ohne, Ratenlage.keine, '$fall, keine');
      pruefe(ohne, leer, '$fall, leere Liste');
    }

    for (final form in Steuerform.values) {
      test('${form.text}: jeder Betrag der festen Haushalte ist gleich', () {
        for (final MapEntry(key: name, value: h) in _haushalte.entries) {
          for (final satz in [satz2026, satz2027]) {
            final (:neu, alt: _) = _rechne(
              form: form,
              person1: h.person1,
              person2: h.person2,
              kinder: h.kinder,
              kapital: h.kapital,
              belege: h.belege,
              parameter: satz,
            );
            pruefeBeide(neu, '$name, ${satz.jahr}');
          }
        }
      });

      test('${form.text}: jeder Betrag jedes Paares ist gleich', () {
        var faelle = 0;
        for (final MapEntry(key: name1, value: person1) in _profile.entries) {
          for (final MapEntry(key: name2, value: person2) in _profile.entries) {
            for (final MapEntry(key: saetze, value: belege) in _belegsaetze.entries) {
              final (:neu, alt: _) = _rechne(
                form: form,
                person1: person1,
                person2: person2,
                kinder: 1,
                kapital: _kapital.last,
                belege: belege,
                parameter: satz2026,
              );
              pruefeBeide(neu, '$name1 / $name2, $saetze');
              faelle++;
            }
          }
        }
        expect(faelle, 9 * 9 * 5);
      });
    }
  });

  group('Feste Beträge je Erklärung', () {
    for (final MapEntry(key: name, value: h) in _haushalte.entries) {
      for (final satz in [satz2026, satz2027]) {
        test('$name, ${satz.jahr}', () {
          for (final form in Steuerform.values) {
            final s = _rechne(
              form: form,
              person1: h.person1,
              person2: h.person2,
              kinder: h.kinder,
              kapital: h.kapital,
              belege: h.belege,
              parameter: satz,
            ).neu;
            final soll = _fest[(name, form, satz.jahr)]!;
            final fall = '$name, ${form.text}, ${satz.jahr}';
            expect(s.erklaerungen, hasLength(soll.erklaerungen.length), reason: fall);
            for (final (i, e) in s.erklaerungen.indexed) {
              final (person, zaehlt, vorlaeufig, hatLohnOderRente, werte) = soll.erklaerungen[i];
              final von = '$fall, ${person.bezeichnung}';
              expect(
                (e.schluessel.person, e.zaehlt, e.vorlaeufig, e.hatLohnOderRente),
                (person, zaehlt, vorlaeufig, hatLohnOderRente),
                reason: von,
              );
              expect(werte, hasLength(_erklaerungswerte.length), reason: von);
              for (final (k, MapEntry(key: wert, value: lies))
                  in _erklaerungswerte.entries.indexed) {
                _gleich(lies(e), werte[k], von, wert);
              }
            }
            expect(
              (s.zuVersteuerndesEinkommen, s.steuerGesamt, s.bereitsGezahlt, s.erstattung),
              soll.jahr,
              reason: fall,
            );
            final v = s.verfallend;
            expect(
              v == null ? null : (v.person, v.belege, v.kapitalertraege, v.kapitalertragsteuer),
              soll.verfallend,
              reason: fall,
            );
          }
        });
      }
    }

    test('jeder Haushalt steht mit jeder Form für beide Jahre da', () {
      expect(_fest.keys.toSet(), {
        for (final name in _haushalte.keys)
          for (final form in Steuerform.values)
            for (final jahr in [2026, 2027]) (name, form, jahr),
      });
      final namen = _erklaerungswerte.keys.toList();
      bool gibtEs(bool Function(num Function(String name) wert) bedingung) => _fest.values.any(
            (f) => f.erklaerungen.any((e) => bedingung((name) => e.$5[namen.indexOf(name)])),
          );
      expect(gibtEs((w) => w('erstattung') > 0), isTrue);
      expect(gibtEs((w) => w('erstattung') < 0), isTrue);
      expect(gibtEs((w) => w('kirchensteuer') > 0), isTrue);
      expect(gibtEs((w) => w('abziehbareBelastungen') > 0), isTrue);
      expect(gibtEs((w) => w('ermaessigung35a') > 0), isTrue);
      expect(
        gibtEs((w) =>
            w('solidaritaetszuschlag') > 0 &&
            w('solidaritaetszuschlag') < w('festzusetzendeSteuer') * 0.055 - 1),
        isTrue,
        reason: 'Milderungszone',
      );
      expect(_fest.values.any((f) => f.verfallend != null), isTrue);
    });
  });
}
