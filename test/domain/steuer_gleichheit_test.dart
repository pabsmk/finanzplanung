// Vergleich der Steuerschätzung mit der eingefrorenen früheren Rechnung: Bei
// einer gemeinsamen Erklärung darf sich kein Betrag um ein Bit ändern.
import 'package:finanzplanung/data/seed/steuerlisten.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/rente/rentenverlauf.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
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
}
