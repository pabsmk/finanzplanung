import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/nebenkosten_repository.dart' show belegherkunftNebenkosten;
import '../../data/steuer_repository.dart';
import '../../domain/rente/rentenverlauf.dart';
import '../../domain/steuer/aufteilung.dart' show VerfallendeBetraege;
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/erklaerungsschaetzung.dart';
import '../../domain/steuer/steuerbelege.dart';
import '../../domain/steuer/steuerschaetzung.dart';
import '../../domain/steuer/vorauszahlungen.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../shell/modulkuerzel.dart';
import '../termine/terminziel.dart' show Nebenkostenziel;
import '../termine/titelhinweis.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/listenausgabe.dart';
import '../widgets/modulkopf.dart';
import '../widgets/personentabelle.dart';
import '../widgets/planjahrfehler.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/wertetabelle.dart';
import '../widgets/zeitraumwahl.dart';
import '../zaehler/nebenkosten_anbieter.dart'
    show nebenkostenuebersichtProvider, paragraf35aStaendeProvider;
import 'belegausgabe.dart';
import 'erklaerungen_anbieter.dart';
import 'erklaerungskarte.dart';
import 'steuer_anbieter.dart';
import 'steuer_dialoge.dart';
import 'vorauszahlungen_anbieter.dart';
import 'vorauszahlungskarte.dart';

const _untertitel = 'Grobe Schätzung aus Lohnsteuerbescheinigung, Renten und Belegen – '
    'ersetzt keine Steuerberatung.';

/// Frühestes und spätestes Jahr der Jahreswahl.
const _minJahr = 2000;
const _maxJahr = 2100;

/// Was die Schätzung auslässt; bei getrennten Erklärungen kommt etwas dazu.
List<String> _nichtBeruecksichtigt(Steuerform form) => [
      'Altersentlastungsbetrag (ab 64 Jahren für Lohn und Nebeneinkünfte) und '
          'Versorgungsfreibetrag (Pensionen)',
      'Günstigerprüfung Kinderfreibetrag gegen Kindergeld, Riester-Günstigerprüfung (Anlage AV)',
      'Progressionsvorbehalt (z. B. Eltern-, Kranken-, Arbeitslosengeld), Selbstständigkeit, '
          'Vermietung',
      'Teilmonate bei Aktivrente im Jahr des Erreichens der Regelaltersgrenze',
      'Exakte Kirchensteuer bei glaubensverschiedener Ehe, Kirchgeld',
      if (form.zweiErklaerungen) 'Eine andere als die hälftige Aufteilung gemeinsamer Belege',
      if (form == Steuerform.einzeln)
        '§ 35a: Die App rechnet vorsichtig mit dem halben Höchstbetrag je Person.',
    ];

List<String> _tipps(Steuerform form) => [
      'Belege digital ablegen (Foto oder PDF), 10 Jahre Aufbewahrung empfohlen',
      '§ 35a: nur Arbeits-, Maschinen- und Fahrtkosten, nur unbar gezahlt',
      'Krankheitskosten nur mit Verordnung, abzüglich Erstattung',
      'Spenden über 300 € nur mit Zuwendungsbestätigung',
      if (form != Steuerform.allein) 'Gemeinsame Belege zählen bei beiden Personen je zur Hälfte',
    ];

enum _Bereich {
  uebersicht('Übersicht'),
  arbeitslohn('Arbeitslohn'),
  renten('Renten & Kapital'),
  abzuege('Abzüge'),
  belege('Belege');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

String _jaNein(bool wert) => wert ? 'Ja' : 'Nein';

String _anzahlBelege(int anzahl) => anzahl == 1 ? '1 Beleg' : '$anzahl Belege';

/// Betrag in einem Hinweis: ganze Beträge ohne Nachkommastellen.
String _kurz(double betrag) => betrag == betrag.roundToDouble() ? euroGanz(betrag) : euro(betrag);

/// Anteil mit höchstens einer Nachkommastelle, z. B. „18 %“ oder „83,5 %“.
String _anteil(double anteil) =>
    prozent(anteil, nachkommastellen: (anteil * 1000).round() % 10 == 0 ? 0 : 1);

/// Was eine Rentenanpassung gegenüber den Beträgen davor ändert, z. B.
/// „gesetzliche Rente +46,38 € (+3,7 %)“.
String _aenderung(Rentenbetraege vorher, Rentenbetraege neu) {
  final teile = [
    for (final (rente, alt, wert) in [
      ('gesetzliche Rente', vorher.gesetzlich, neu.gesetzlich),
      ('Betriebsrente', vorher.betrieb, neu.betrieb),
      ('private Rente', vorher.privat, neu.privat),
    ])
      if ((wert - alt).abs() >= 0.005)
        '$rente ${euroMitVorzeichen(wert - alt)}'
            '${alt > 0 ? ' (${wert > alt ? '+' : ''}'
                '${prozent((wert - alt) / alt, nachkommastellen: 1)})' : ''}',
  ];
  return teile.isEmpty ? 'unverändert' : teile.join(' · ');
}

/// Der Zusatz der Kennzahl „Steuer gesamt“. Als „gezahlt“ steht dort nur, was
/// geleistet ist; noch geplante Vorauszahlungen stehen daneben.
String gezahltZusatz(Steuerschaetzung s) {
  final geplant = s.vorauszahlungenGeplant;
  if (geplant == 0) return 'bereits gezahlt ${euro(s.bereitsGezahlt)}';
  return 'gezahlt ${euro(summeAufCent([s.bereitsGezahlt, -geplant]))}, geplant ${euro(geplant)}';
}

/// Die Kirchensteuer aus Vorauszahlungen, die im Haushalt als Sonderausgabe
/// zählt, auf den Cent.
Kirchensteueranteil _kirchensteuerAusRaten(Steuerschaetzung s) => (
      gezahlt: summeAufCent([s.summe((p) => p.kirchensteuerAusRaten.gezahlt)]),
      geplant: summeAufCent([s.summe((p) => p.kirchensteuerAusRaten.geplant)]),
    );

/// Baut die Zeilen der Steuertabellen aus einer Schätzung.
class _Zeilen {
  const _Zeilen(this.u);

  final Steueruebersicht u;

  Steuerschaetzung get s => u.schaetzung;

  double _p(String schluessel) => s.parameter.wert(schluessel);

  bool get _zwei => u.zweiErklaerungen;

  bool get _zusammen => s.form == Steuerform.zusammen;

  /// Einer von drei Texten je nachdem, wie abgegeben wird.
  String _jeForm({required String zusammen, required String zwei, required String eine}) =>
      _zusammen
          ? zusammen
          : _zwei
              ? zwei
              : eine;

  /// Ob die Beträge der Person in die Summe eingehen. Eine Erklärung, die nicht
  /// zählt, steht mit 0 da – auch die Hälfte gemeinsamer Belege und die
  /// Pauschbeträge –, damit die Spalten in jeder Zeile die Summe ergeben.
  bool _zaehlt(Belegperson person) => _zusammen
      ? true
      : _zwei
          ? s.erklaerungVon(person)!.zaehlt
          : person == Belegperson.person1;

  /// Ein Betrag in der Spalte einer Person. Bei zwei Erklärungen auf den Cent
  /// gerundet wie in der Summe: Bei halben Cent rundete der Text sonst anders,
  /// und die Spalten ergäben sie nicht. Bei nur einer Person bleibt die Spalte
  /// der anderen leer, denn eine Erklärung von ihr gibt es nicht.
  String _spalte(
    Belegperson person,
    double Function() wert, [
    String Function(double betrag) text = euro,
  ]) {
    if (s.form == Steuerform.allein && person == Belegperson.person2) return '';
    if (!_zaehlt(person)) return text(0);
    return text(_zwei ? summeAufCent([wert()]) : wert());
  }

  /// Beträge beider Personen und ihre Summe.
  Personenzeile _betraege(
    String position,
    double Function(Personenergebnis person) wert, {
    String hinweis = '',
    bool summe = false,
  }) =>
      Personenzeile(
        position,
        person1: _spalte(Belegperson.person1, () => wert(s.person1)),
        person2: _spalte(Belegperson.person2, () => wert(s.person2)),
        haushalt: euro(
          _zwei ? summeAufCent(s.zaehlende.map((e) => e.summe(wert))) : s.summe(wert),
        ),
        hinweis: hinweis,
        summe: summe,
      );

  /// Beträge, die es je Erklärung gibt: bei zweien je Person und ihre Summe, bei
  /// der gemeinsamen nur für den Haushalt.
  Personenzeile _jeErklaerung(
    String position,
    double Function(Erklaerungsschaetzung erklaerung) wert, {
    String Function(double betrag) text = euro,
    String hinweis = '',
    bool summe = false,
  }) {
    if (_zusammen) {
      return _haushalt(
        position,
        text(wert(s.erklaerungen.single)),
        hinweis: hinweis,
        summe: summe,
      );
    }
    String von(Belegperson person) => _spalte(
          person,
          () => wert(_zwei ? s.erklaerungVon(person)! : s.erklaerungen.single),
          text,
        );
    return Personenzeile(
      position,
      person1: von(Belegperson.person1),
      person2: von(Belegperson.person2),
      haushalt: text(_zwei ? summeAufCent(s.zaehlende.map(wert)) : wert(s.erklaerungen.single)),
      hinweis: hinweis,
      summe: summe,
    );
  }

  /// Angaben je Person ohne Summe.
  Personenzeile _jePerson(
    String position,
    String Function(Personenergebnis person) wert, {
    String hinweis = '',
  }) =>
      Personenzeile(position, person1: wert(s.person1), person2: wert(s.person2), hinweis: hinweis);

  /// Ein Wert, der nur für den Haushalt gilt.
  Personenzeile _haushalt(
    String position,
    String wert, {
    String hinweis = '',
    bool summe = false,
  }) =>
      Personenzeile(position, haushalt: wert, hinweis: hinweis, summe: summe);

  /// Rechenweg der gesetzlichen Rente, wenn sich die Monatsrente im Steuerjahr
  /// ändert, z. B. „6 × 1.240,00 € + 6 × 1.286,38 €“; sonst `null`.
  static String? _rechenweg(Personenergebnis person) {
    final teile = <(int, double)>[];
    for (final abschnitt in person.rentenabschnitte) {
      final monatsrente = abschnitt.betraege.gesetzlich;
      if (teile.isNotEmpty && teile.last.$2 == monatsrente) {
        teile.last = (teile.last.$1 + abschnitt.monate, monatsrente);
      } else {
        teile.add((abschnitt.monate, monatsrente));
      }
    }
    if (teile.length < 2) return null;
    return [for (final (monate, monatsrente) in teile) '$monate × ${euro(monatsrente)}']
        .join(' + ');
  }

  /// Hinweis zur gesetzlichen Rente: nach einer Anpassung im Steuerjahr der
  /// Rechenweg, bei zwei betroffenen Personen mit Namen. Wessen Rente nicht
  /// zählt, bleibt weg.
  String get _hinweisGesetzlicheRente {
    final wege = [
      if (_zaehlt(Belegperson.person1))
        if (_rechenweg(s.person1) case final weg?) (u.namen.$1, weg),
      if (_zaehlt(Belegperson.person2))
        if (_rechenweg(s.person2) case final weg?) (u.namen.$2, weg),
    ];
    return switch (wege) {
      [] => 'Monatsrente × Rentenmonate',
      [(_, final weg)] => weg,
      _ => [for (final (name, weg) in wege) '$name: $weg'].join(' · '),
    };
  }

  String get veranlagung => [
        switch (s.form) {
          Steuerform.zusammen => 'Zusammenveranlagung',
          Steuerform.einzeln => 'Einzelveranlagung',
          Steuerform.unverheiratet => 'Zwei Erklärungen, nicht verheiratet',
          Steuerform.allein => 'Eine Person',
        },
        switch (s.haushalt.kinder) {
          0 => 'kein Kind mit Kindergeld',
          1 => '1 Kind mit Kindergeld',
          final kinder => '$kinder Kinder mit Kindergeld',
        },
      ].join(' · ');

  /// „ · Petra zählt nicht mit“ hinter der Zusammenfassung jeder Tabelle mit
  /// Beträgen, sonst leer.
  String get zaehltNicht => [
        for (final e in s.erklaerungen)
          if (!e.zaehlt) ' · ${u.personenname(e.schluessel.person)} zählt nicht mit',
      ].join();

  /// Wessen Arbeitslohn noch vorläufig ist.
  List<String> get _vorlaeufig => [
        if (u.lohnVorlaeufig.$1) u.namen.$1,
        if (u.lohnVorlaeufig.$2) u.namen.$2,
      ];

  String get zusammenfassungLohn => _vorlaeufig.isEmpty
      ? 'Werte der Lohnsteuerbescheinigung'
      : 'vorläufig: ${aufzaehlung(_vorlaeufig)}';

  String get zusammenfassungAngaben => switch (u.jahresstand.festgehaltenAm) {
        final am? => 'für ${u.steuerjahr} festgehalten am ${datumText(am)}',
        null => 'Status und Kirchensteuer aus Einstellungen › Personen',
      };

  List<Personenzeile> get steuerberechnung => [
        _betraege(
          'Summe der Einkünfte',
          (p) => p.summeEinkuenfte,
          hinweis: 'ohne Kapitalerträge (Abgeltungsteuer)',
        ),
        _betraege(
          'Sonderausgaben gesamt',
          (p) => p.sonderausgaben,
          hinweis: 'Vorsorge und weitere Sonderausgaben',
        ),
        _jeErklaerung(
          'Abziehbare außergewöhnliche Belastungen',
          (e) => e.abziehbareBelastungen,
          hinweis: 'über der zumutbaren Belastung',
        ),
        if (_zusammen) ...[
          // Teilwerte der gemeinsamen Erklärung, wie sie die Finanzmappe zeigt.
          Personenzeile(
            'Zu versteuerndes Einkommen',
            person1: euro(s.zuVersteuerndesEinkommenVon(s.person1)),
            person2: euro(s.zuVersteuerndesEinkommenVon(s.person2)),
            haushalt: euro(s.zuVersteuerndesEinkommen),
            hinweis: 'Personenspalten nur bei Einzelveranlagung',
            summe: true,
          ),
          Personenzeile(
            'Einkommensteuer lt. Tarif',
            person1: euro(s.einkommensteuerVon(s.person1).toDouble()),
            person2: euro(s.einkommensteuerVon(s.person2).toDouble()),
            haushalt: euro(s.einkommensteuerTarif.toDouble()),
            hinweis: 'Splittingtarif bei Zusammenveranlagung',
          ),
        ] else ...[
          _jeErklaerung(
            'Zu versteuerndes Einkommen',
            (e) => e.zuVersteuerndesEinkommen,
            summe: true,
          ),
          _jeErklaerung(
            'Einkommensteuer lt. Tarif',
            (e) => e.einkommensteuerTarif.toDouble(),
            hinweis: _zwei ? 'Grundtarif je Person' : 'Grundtarif',
          ),
        ],
        _jeErklaerung(
          'Steuerermäßigung § 35a',
          (e) => e.ermaessigung35a,
          hinweis: _hinweis35a,
        ),
        _jeErklaerung('Festzusetzende Einkommensteuer', (e) => e.festzusetzendeSteuer),
        _jeErklaerung(
          'Solidaritätszuschlag',
          (e) => e.solidaritaetszuschlag,
          hinweis: _zwei
              ? 'Freigrenze je Person, darüber Milderungszone'
              : 'Freigrenze, darüber Milderungszone',
        ),
        _jeErklaerung(
          'Kirchensteuer',
          (e) => e.kirchensteuer,
          hinweis: _jeForm(
            zusammen: 'vereinfacht nach Einkünfteanteil der Mitglieder',
            zwei: 'je Person, nur für Mitglieder',
            eine: 'nur für Mitglieder',
          ),
        ),
        _jeErklaerung('Steuer gesamt', (e) => e.steuerGesamt, summe: true),
        _jeErklaerung(
          'Bereits gezahlt (Lohnsteuer, Soli, Kirchensteuer)',
          (e) => e.lohnabzug,
          hinweis: _vorlaeufig.isEmpty
              ? 'laut Lohnsteuerbescheinigung'
              : 'vorläufig – Lohnsteuerbescheinigung ${u.steuerjahr} fehlt noch',
        ),
        if (s.erklaerungen.any((e) => !e.vorauszahlungen.leer)) ..._vorauszahlungen,
        _jeErklaerung(
          'Ergebnis Einkommensteuer',
          (e) => e.ergebnisEinkommensteuer,
          text: euroMitVorzeichen,
        ),
        _jeErklaerung(
          'Ergebnis Kapitalerträge',
          (e) => e.ergebnisKapital,
          text: euroMitVorzeichen,
          hinweis: 'einbehalten abzüglich Abgeltungsteuer',
        ),
        _jeErklaerung(
          'Voraussichtliche Erstattung (+) / Nachzahlung (–)',
          (e) => e.erstattung,
          text: euroMitVorzeichen,
          hinweis: 'grobe Schätzung',
          summe: true,
        ),
        _durchschnittssteuersatz,
      ];

  /// Die angerechneten Raten und was damit gezahlt ist. Solange noch geplante
  /// dabei sind, sagt es auch die Zwischensumme.
  List<Personenzeile> get _vorauszahlungen {
    final geplant = s.vorauszahlungenGeplant;
    return [
      _jeErklaerung(
        'Vorauszahlungen',
        (e) => e.vorauszahlungen.summe,
        hinweis: geplant == 0 ? 'als bezahlt eingetragen' : 'davon ${euro(geplant)} geplant',
      ),
      _jeErklaerung(
        geplant == 0 ? 'Bereits gezahlt gesamt' : 'Gezahlt und geplant gesamt',
        (e) => e.bereitsGezahlt,
        summe: true,
      ),
    ];
  }

  /// Satz und Höchstbetrag je Topf. Gilt für Handwerker ein eigener Satz, steht er
  /// dabei; sonst gilt der eine für beide.
  String get _hinweis35a {
    final (haushalt, handwerker) = (_p('P_HHQuote'), _p('P_HWQuote'));
    String hoechstens(String schluessel) =>
        _kurz(_p(schluessel) * s.erklaerungen.first.anteilHoechstbetrag35a);
    return '${_anteil(haushalt)}, ${_zwei ? 'je Person max.' : 'max.'} '
        '${hoechstens('P_HHMax')} Haushalt + '
        '${handwerker == haushalt ? '' : '${_anteil(handwerker)}, max. '}'
        '${hoechstens('P_HWMax')} Handwerker';
  }

  /// Der Satz über beide ist das Verhältnis der Summen, keine Summe der Sätze.
  Personenzeile get _durchschnittssteuersatz {
    String satz(double wert) => prozent(wert, nachkommastellen: 1);
    String von(Belegperson person) => switch (s.form) {
          Steuerform.zusammen => '',
          Steuerform.allein when person == Belegperson.person2 => '',
          Steuerform.allein => satz(s.durchschnittssteuersatz),
          _ => satz(_zaehlt(person) ? s.erklaerungVon(person)!.durchschnittssteuersatz : 0),
        };
    return Personenzeile(
      'Durchschnittssteuersatz',
      person1: von(Belegperson.person1),
      person2: von(Belegperson.person2),
      haushalt: satz(s.durchschnittssteuersatz),
      hinweis: _zwei
          ? 'Steuer / zu versteuerndes Einkommen, je Person und zusammen'
          : 'Steuer / zu versteuerndes Einkommen',
    );
  }

  /// Wo sich Status und Kirchensteuer für dieses Jahr ändern lassen: Sind sie
  /// festgehalten, wirkt eine Änderung an der Person hier nicht mehr.
  String get _hinweisPersonen =>
      u.jahresstand.festgehaltenAm == null ? 'Einstellungen › Personen' : 'Haushalt ändern';

  List<Personenzeile> get persoenlicheAngaben => [
        _jePerson('Status', (p) => p.angaben.status, hinweis: _hinweisPersonen),
        _jePerson(
          'Regelaltersgrenze im Steuerjahr erreicht',
          (p) => p.angaben.regelaltersrenteAb == null ? '–' : _jaNein(p.regelaltersgrenzeErreicht),
          hinweis: 'Voraussetzung für die Aktivrente',
        ),
        _jePerson(
          'Kirchenmitglied',
          (p) => _jaNein(p.angaben.kirchenmitglied),
          hinweis: _hinweisPersonen,
        ),
        if (_zusammen)
          _haushalt(
            'Zusammenveranlagung (Ehe/Lebenspartner)',
            _jaNein(true),
            hinweis: 'Splittingtarif, doppelte Pausch- und Freibeträge',
          )
        else
          _haushalt(
            'Erklärungen',
            _zwei ? 'Zwei' : 'Eine',
            hinweis: switch (s.form) {
              Steuerform.einzeln => 'verheiratet oder verpartnert, jede Person für sich',
              Steuerform.unverheiratet => 'nicht verheiratet, jede Person für sich',
              _ => 'nur eine Person',
            },
          ),
        _haushalt(
          'Kinder mit Kindergeld',
          '${s.haushalt.kinder}',
          hinweis: 'Kinderbetreuung, Schulgeld, zumutbare Belastung',
        ),
      ];

  List<Personenzeile> get arbeitslohn => [
        _betraege(
          'Bruttoarbeitslohn (Zeile 3)',
          (p) => p.angaben.bruttolohn,
          hinweis: '0, wenn kein Arbeitslohn',
        ),
        _betraege(
          'davon steuerfrei: Aktivrente',
          (p) => p.aktivrente,
          hinweis: 'max. ${_kurz(_p('P_Aktivrente'))} im Jahr ab Regelaltersgrenze',
        ),
        _betraege('Steuerpflichtiger Arbeitslohn', (p) => p.steuerpflichtigerLohn, summe: true),
        _betraege('Einbehaltene Lohnsteuer (Zeile 4)', (p) => p.angaben.lohnsteuer),
        _betraege(
          'Einbehaltener Solidaritätszuschlag (Zeile 5)',
          (p) => p.angaben.solidaritaetszuschlag,
        ),
        _betraege('Einbehaltene Kirchensteuer (Zeile 6/7)', (p) => p.angaben.kirchensteuer),
        _betraege(
          'AN-Anteil Rentenversicherung (Zeile 23)',
          (p) => p.angaben.rvArbeitnehmer,
          hinweis: 'bei Aktivrente in der Regel 0',
        ),
        _betraege('AG-Anteil Rentenversicherung (Zeile 22)', (p) => p.angaben.rvArbeitgeber),
        _betraege(
          'AN-Anteil Krankenversicherung (Zeile 25)',
          (p) => p.angaben.krankenversicherung,
        ),
        _betraege('AN-Anteil Pflegeversicherung (Zeile 26)', (p) => p.angaben.pflegeversicherung),
        _betraege(
          'AN-Anteil Arbeitslosenversicherung (Zeile 27)',
          (p) => p.angaben.arbeitslosenversicherung,
        ),
        _jePerson(
          'Steuerklasse',
          (p) => switch (p.angaben.steuerklasse) {
            null || '' => '–',
            final klasse => klasse,
          },
          hinweis: _nurFuerPflicht,
        ),
        _jePerson(
          'Lohnersatzleistungen',
          (p) => switch (p.angaben.lohnersatz) {
            null => '–',
            0 => 'keine',
            final betrag => euro(betrag),
          },
          hinweis: _nurFuerPflicht,
        ),
      ];

  static const _nurFuerPflicht = 'nur für Abgabepflicht und Frist, nicht in der Schätzung';

  List<Personenzeile> get werbungskosten => [
        _jePerson(
          'Entfernung Wohnung – erste Tätigkeitsstätte',
          (p) => '${zahlKurz(p.angaben.entfernungKm)} km',
          hinweis: 'einfache Strecke',
        ),
        _jePerson('Arbeitstage vor Ort', (p) => '${p.angaben.arbeitstage}'),
        _jePerson(
          'Homeoffice-Tage',
          (p) => '${p.angaben.homeofficeTage}',
          hinweis: 'nicht an denselben Tagen wie Fahrten',
        ),
        _betraege(
          'Entfernungspauschale',
          (p) => p.entfernungspauschale,
          hinweis: '${_kurz(_p('P_Km'))} je km ab dem ersten Kilometer',
        ),
        _betraege(
          'Homeoffice-Pauschale',
          (p) => p.homeofficePauschale,
          hinweis: '${_kurz(_p('P_HOTag'))} je Tag, höchstens ${_kurz(_p('P_HOMax'))}',
        ),
        _betraege(
          'Weitere Werbungskosten (Belege)',
          (p) => p.weitereWerbungskosten,
          hinweis: 'Arbeitsmittel, Fortbildung, Kontoführung …',
        ),
        _betraege('Werbungskosten tatsächlich', (p) => p.werbungskostenTatsaechlich),
        _betraege(
          'Werbungskosten angesetzt',
          (p) => p.werbungskostenAngesetzt,
          hinweis: 'mindestens der Pauschbetrag von ${_kurz(_p('P_ANPausch'))}',
        ),
        _betraege(
          'Gewerkschaftsbeiträge',
          (p) => p.gewerkschaft,
          hinweis: 'zusätzlich zum Pauschbetrag',
        ),
        _betraege(
          'Einkünfte aus nichtselbständiger Arbeit',
          (p) => p.einkuenfteLohn,
          summe: true,
        ),
      ];

  List<Personenzeile> get renten => [
        _jePerson(
          'Rentenbeginn',
          (p) => p.angaben.rentenbeginn == null ? '–' : datumText(p.angaben.rentenbeginn!),
          hinweis: 'Regelaltersrente oder abweichender Beginn',
        ),
        _jePerson('Rentenmonate im Steuerjahr', (p) => '${p.rentenmonate}'),
        _betraege(
          'Gesetzliche Rente brutto',
          (p) => p.gesetzlicheRente,
          hinweis: _hinweisGesetzlicheRente,
        ),
        _jePerson(
          'Besteuerungsanteil',
          (p) => p.besteuerungsanteil == null ? '' : _anteil(p.besteuerungsanteil!),
          hinweis: 'nach dem Jahr des Rentenbeginns (§ 22 EStG)',
        ),
        _jePerson(
          'Rentenfreibetrag laut Steuerbescheid',
          (p) => switch (p.angaben.rentenfreibetragBescheid) {
            final bescheid? when bescheid > 0 => euro(bescheid),
            _ => '',
          },
          hinweis: 'steht im Jahr nach Rentenbeginn fest, Anpassungen ändern ihn nicht',
        ),
        _betraege('Rentenfreibetrag angesetzt', (p) => p.rentenfreibetrag),
        _betraege(
          'Steuerpflichtiger Teil der gesetzlichen Rente',
          (p) => p.steuerpflichtigeRente,
        ),
        _betraege(
          'Betriebsrente / Riester-Leistungen',
          (p) => p.betriebsrente,
          hinweis: 'voll steuerpflichtig (Anlage R-AV/bAV)',
        ),
        _betraege('Private Rente (Leibrente)', (p) => p.privateRente),
        _jePerson(
          'Ertragsanteil private Rente',
          (p) => p.angaben.ertragsanteil == 0 ? '–' : _anteil(p.angaben.ertragsanteil),
          hinweis: 'z. B. 18 % bei Beginn mit 65, 17 % mit 67',
        ),
        _betraege(
          'Steuerpflichtiger Teil der privaten Rente',
          (p) => p.steuerpflichtigePrivateRente,
        ),
        _betraege(
          'Werbungskosten Renten',
          (p) => p.werbungskostenRente,
          hinweis: 'mindestens ${_kurz(_p('P_WKRente'))}, z. B. Rentenberatung',
        ),
        _betraege('Einkünfte aus Renten', (p) => p.einkuenfteRente, summe: true),
      ];

  /// Woher die Kapitalerträge des Haushalts stammen, hinter „je Person“.
  String get zusammenfassungKapital {
    if (!_zwei) return 'gilt für den Haushalt';
    final (eigen1, eigen2) = _eigeneErtraege;
    // Mit zwei eigenen Beträgen zählt der des Haushalts nicht mehr.
    if (eigen1 && eigen2) return 'je Person';
    final betrag = euro(s.haushalt.kapitalertraege);
    if (u.kapitalertraegeEigene != null) return 'je Person · $betrag von Hand eingetragen';
    final teil = u.kapitalertraegeAnteilig ? ', nur der Teil für ${u.steuerjahr}' : '';
    return 'je Person · $betrag aus den Einnahmen$teil';
  }

  (bool, bool) get _eigeneErtraege => (
        s.person1.angaben.kapitalertraege != null,
        s.person2.angaben.kapitalertraege != null,
      );

  String get _hinweisKapital {
    if (_zwei) {
      return switch (_eigeneErtraege) {
        (true, true) => 'eigene Beträge je Person',
        (true, false) => '${u.namen.$1}: eigener Betrag, ${u.namen.$2}: Rest',
        (false, true) => '${u.namen.$1}: Rest, ${u.namen.$2}: eigener Betrag',
        (false, false) => 'je zur Hälfte aus ${euro(s.haushalt.kapitalertraege)}',
      };
    }
    if (u.kapitalertraegeEigene != null) {
      return 'von Hand eingetragen – Einnahmen: ${euro(u.kapitalertraegeAusEinnahmen)}';
    }
    return u.kapitalertraegeAnteilig
        ? 'aus den Einnahmen „$kategorieKapitalertraege“ – nur der Teil, der '
            '${u.steuerjahr} anfällt'
        : 'aus den Einnahmen „$kategorieKapitalertraege“';
  }

  List<Personenzeile> get kapitalertraege => [
        _jeErklaerung(
          'Kapitalerträge im Jahr',
          (e) => e.kapitalertraege,
          hinweis: _hinweisKapital,
        ),
        _jeErklaerung(
          'Sparer-Pauschbetrag',
          (e) => e.sparerPauschbetrag,
          hinweis: _jeForm(
            zusammen: '${_kurz(_p('P_SparerPB'))} je Person',
            zwei: '${_kurz(_p('P_SparerPB'))} je Person, nicht übertragbar',
            eine: _kurz(_p('P_SparerPB')),
          ),
        ),
        _jeErklaerung('Steuerpflichtige Kapitalerträge', (e) => e.steuerpflichtigeKapitalertraege),
        _jeErklaerung(
          'Abgeltungsteuer fällig (${prozent(_p('P_Abgelt'))})',
          (e) => e.abgeltungsteuer,
          hinweis: 'ohne Soli und Kirchensteuer',
        ),
        _jeErklaerung(
          'Bereits einbehaltene Kapitalertragsteuer',
          (e) => e.einbehalteneKapitalertragsteuer,
          hinweis: 'laut Jahressteuerbescheinigung der Bank',
        ),
        _jeErklaerung(
          'Ergebnis Kapitalerträge',
          (e) => e.ergebnisKapital,
          text: euroMitVorzeichen,
          hinweis: 'einbehalten abzüglich Abgeltungsteuer',
          summe: true,
        ),
      ];

  List<Personenzeile> get vorsorgeaufwand => [
        _betraege(
          'Altersvorsorgebeiträge (RV AN + AG, Rürup)',
          (p) => p.altersvorsorge,
          hinweis: 'abziehbar bis ${_kurz(_p('P_AVHoechst'))} je Person',
        ),
        _betraege('davon abziehbar (abzüglich AG-Anteil)', (p) => p.altersvorsorgeAbziehbar),
        _betraege(
          'Basis-Kranken- und Pflegeversicherung',
          (p) => p.basisKvPv,
          hinweis: 'Lohn (KV ohne 4 % Krankengeld), Rente, privat',
        ),
        _betraege(
          'Sonstige Vorsorge (AV, Haftpflicht, BU, Unfall)',
          (p) => p.sonstigeVorsorge,
          hinweis: 'wirkt nur, wenn Basis unter ${_kurz(_p('P_SonstVors'))} liegt',
        ),
        _betraege(
          'Kranken-, Pflege- und sonstige Vorsorge abziehbar',
          (p) => p.vorsorgeAbziehbar,
          hinweis: u.pflegebeitragAngenommen
              ? 'Pflegebeitrag für Kinderlose angenommen – Angabe unter '
                  '„Einstellungen › Personen“'
              : '',
          summe: true,
        ),
      ];

  /// Wie viel der gezahlten Kirchensteuer aus Vorauszahlungen kommt, und was
  /// davon noch offen ist.
  String get _hinweisKirchensteuer {
    final (:gezahlt, :geplant) = _kirchensteuerAusRaten(s);
    final gesamt = summeAufCent([gezahlt, geplant]);
    if (gesamt == 0) return '';
    final offen =
        geplant == 0 ? '' : ', ${euro(geplant)} noch nicht gezahlt – eine Annahme der App';
    return 'davon ${euro(gesamt)} aus Vorauszahlungen$offen';
  }

  List<Personenzeile> get weitereSonderausgaben => [
        _betraege(
          'Gezahlte Kirchensteuer',
          (p) => p.kirchensteuerGezahlt,
          hinweis: _hinweisKirchensteuer,
        ),
        _betraege('Spenden und Mitgliedsbeiträge', (p) => p.spenden),
        _betraege(
          'Kinderbetreuung',
          (p) => p.kinderbetreuung,
          hinweis: '${prozent(_p('P_KBQuote'))}, höchstens ${_kurz(_p('P_KBMax'))} je Kind',
        ),
        _betraege(
          'Schulgeld',
          (p) => p.schulgeld,
          hinweis: '${prozent(_p('P_SchulQuote'))}, höchstens ${_kurz(_p('P_SchulMax'))} je Kind',
        ),
        _betraege(
          'Übrige Sonderausgaben',
          (p) => p.uebrigeSonderausgaben,
          hinweis: 'mindestens der Pauschbetrag von ${_kurz(_p('P_SAPausch'))}',
        ),
        _betraege(
          'Sonderausgaben gesamt',
          (p) => p.sonderausgaben,
          hinweis: 'einschließlich Vorsorgeaufwand',
          summe: true,
        ),
      ];

  List<Personenzeile> get belastungen => [
        _betraege(
          'Aufwendungen (nach Erstattung)',
          (p) => p.aussergewoehnlicheBelastungen,
          hinweis: 'aus den Belegen',
        ),
        _jeErklaerung(
          'Zumutbare Belastung',
          (e) => e.zumutbareBelastung,
          hinweis: _zwei
              ? 'je Person, nach eigenen Einkünften und Kindern'
              : 'nach Einkünften, Familienstand, Kindern',
        ),
        _jeErklaerung(
          'Abziehbare außergewöhnliche Belastungen',
          (e) => e.abziehbareBelastungen,
          summe: true,
        ),
      ];
}

// ---- Hinweisbänder ----

/// Wohin der Knopf eines Bandes führt.
enum Hinweisziel {
  haushalt('Haushalt ändern'),
  lohnPerson1('Lohn eintragen …'),
  lohnPerson2('Lohn eintragen …'),

  /// Betrifft es beide, führt der Knopf in den Bereich statt in einen Dialog.
  lohnBeide('Lohn eintragen …'),
  belege('Zu den Belegen'),

  /// Die Belege aller Personen zur Kirchensteuer.
  kirchensteuerbelege('Zu den Belegen');

  const Hinweisziel(this.knopf);
  final String knopf;
}

/// Ein Band über den Bereichen.
typedef Steuerhinweis = ({StatusTyp typ, String text, Hinweisziel? ziel});

/// Alle Bänder eines Steuerjahres in ihrer Reihenfolge, das Hauptband zuerst.
/// Sie hängen nur an den Angaben, nicht am Stand der Erklärungen – der steht in
/// der Karte darüber.
List<Steuerhinweis> steuerhinweise(Steueruebersicht u) {
  final jahr = u.steuerjahr;
  final form = u.schaetzung.form;
  String name(Belegperson person) => u.personenname(person);
  List<Belegperson> wer((bool, bool) betroffen) => [
        if (betroffen.$1) Belegperson.person1,
        if (betroffen.$2) Belegperson.person2,
      ];
  Hinweisziel lohnziel(List<Belegperson> personen) => switch (personen) {
        [Belegperson.person1] => Hinweisziel.lohnPerson1,
        [Belegperson.person2] => Hinweisziel.lohnPerson2,
        _ => Hinweisziel.lohnBeide,
      };

  final ohneLohn = wer(u.lohnFehlt);
  final vorlaeufig = wer(u.lohnVorlaeufig);
  final verfallend = u.schaetzung.verfallend;
  final raten = u.schaetzung.raten;
  final geplant = u.schaetzung.vorauszahlungenGeplant;

  return [
    (
      typ: StatusTyp.info,
      text: !u.hatEinkuenfte
          ? 'Noch keine Angaben für $jahr – Arbeitslohn und Renten in ihren Bereichen eintragen.'
          : switch (form) {
              Steuerform.zusammen || Steuerform.allein => 'Maßgeblich ist dein Steuerbescheid.',
              Steuerform.unverheiratet =>
                'Bei getrennten Erklärungen rechnet die App jede Person für sich. Gemeinsame '
                    'Belege teilt sie je zur Hälfte – das ist eine Annahme; beim Finanzamt '
                    'zählt, wer die Kosten schuldet und getragen hat.',
              Steuerform.einzeln =>
                'Bei getrennten Erklärungen rechnet die App jede Person für sich. Gemeinsame '
                    'Belege teilt sie je zur Hälfte; ohne gemeinsamen Antrag beim Finanzamt '
                    'zählt, wer die Kosten getragen hat.',
            },
      ziel: null,
    ),
    if (u.formAngenommen)
      (
        typ: StatusTyp.info,
        text: form.zweiErklaerungen
            ? 'Die App nimmt an: nicht verheiratet, jede Person eine eigene Erklärung.'
            : 'Die App nimmt an: eine Person, eine Erklärung.',
        ziel: Hinweisziel.haushalt,
      ),
    if (u.zusammenOhnePerson2)
      (
        typ: StatusTyp.info,
        text: 'Gerechnet wird wie bei Verheirateten. Lebst du allein, ändere das unter Haushalt.',
        ziel: Hinweisziel.haushalt,
      ),
    if (ohneLohn.isNotEmpty)
      (
        typ: StatusTyp.info,
        text: [
          'Für ${aufzaehlung([for (final p in ohneLohn) name(p)])} fehlt der Arbeitslohn $jahr.',
          if (verfallend != null && ohneLohn.contains(verfallend.person))
            // Vorauszahlungen teilt die App nach der Restschuld, nicht je zur Hälfte.
            'Bis dahin zählt ${verfallend.vorauszahlungen == 0 ? 'die Hälfte' : 'der Anteil'} '
                'von ${name(verfallend.person)} an den gemeinsamen Beträgen nicht mit.',
        ].join(' '),
        ziel: lohnziel(ohneLohn),
      ),
    if (vorlaeufig.isNotEmpty)
      (
        typ: StatusTyp.neutral,
        text: 'Der Arbeitslohn von ${aufzaehlung([for (final p in vorlaeufig) name(p)])} ist '
            'noch vorläufig. Trag die Werte der Lohnsteuerbescheinigung $jahr ein, sobald sie '
            'da ist.',
        ziel: lohnziel(vorlaeufig),
      ),
    // Fehlt der Lohn, kommt die Hälfte mit ihm von selbst zurück.
    if (verfallend != null && !ohneLohn.contains(verfallend.person))
      _verfallenderTeil(verfallend, name, raten.offeneEigene(verfallend.person)),
    if (u.schaetzung.person2Uebergangen)
      (
        typ: StatusTyp.info,
        text: 'Für ${u.namen.$2} gibt es Angaben, die bei einer Person nicht zählen.',
        ziel: Hinweisziel.haushalt,
      ),
    if (raten.offenNachJahresende case final offene when offene.isNotEmpty)
      (
        typ: StatusTyp.warnung,
        text: offene.length == 1
            ? '1 Rate für $jahr${_betragInKlammern(offene)} ist nicht als bezahlt eingetragen '
                'und zählt nicht mit. Hast du sie gezahlt, trag den Tag ein.'
            : '${offene.length} Raten für $jahr${_betragInKlammern(offene)} sind nicht als '
                'bezahlt eingetragen und zählen nicht mit. Hast du sie gezahlt, trag den Tag '
                'ein.',
        ziel: null,
      ),
    for (final person in Belegperson.values)
      if (raten.unpassend.where((r) => r.person == person).length case final anzahl
          when anzahl > 0)
        (
          typ: StatusTyp.warnung,
          text: _unpassendeRaten(
            anzahl,
            jahr,
            von: person == Belegperson.gemeinsam ? null : name(person),
          ),
          ziel: Hinweisziel.haushalt,
        ),
    if (geplant != 0)
      (
        typ: StatusTyp.neutral,
        text: 'Noch nicht gezahlte Raten sind in der Schätzung als geplant enthalten '
            '(${euro(geplant)}). Angerechnet wird am Ende nur, was du wirklich gezahlt hast.',
        ziel: null,
      ),
    if (_kirchensteuerDoppelt(u.schaetzung))
      (
        typ: StatusTyp.info,
        text: 'Es gibt auch einen Beleg „Kirchensteuer (zusätzlich gezahlt)“. Prüf, ob er '
            'dieselbe Zahlung meint.',
        ziel: Hinweisziel.kirchensteuerbelege,
      ),
  ];
}

/// „ (550,00 €)“: die Summe der [raten]. Leer, wenn der Betrag einer von ihnen
/// beschädigt ist – die Summe der übrigen wäre falsch.
String _betragInKlammern(List<Vorauszahlung> raten) =>
    raten.every((r) => gueltigeBetraege(r.betraege))
        ? ' (${euro(summeAufCent([for (final r in raten) r.summe]))})'
        : '';

/// Raten, zu denen die Form des Haushalts nicht passt; ohne [von] gemeinsame.
String _unpassendeRaten(int anzahl, int jahr, {required String? von}) {
  final wessen = von == null ? '' : ' von $von';
  final art = von == null ? 'gemeinsame ' : '';
  return anzahl == 1
      ? 'Für $jahr ist eine ${art}Vorauszahlung$wessen eingetragen, zu der die Angaben unter '
          'Haushalt nicht passen. Sie zählt nicht mit.'
      : 'Für $jahr sind $anzahl ${art}Vorauszahlungen$wessen eingetragen, zu denen die Angaben '
          'unter Haushalt nicht passen. Sie zählen nicht mit.';
}

/// Ob Kirchensteuer sowohl aus Vorauszahlungen als auch aus einem Beleg zählt.
bool _kirchensteuerDoppelt(Steuerschaetzung s) {
  final (:gezahlt, :geplant) = _kirchensteuerAusRaten(s);
  return summeAufCent([gezahlt, geplant]) != 0 &&
      s.belege.belege.any((b) => b.bereich == Steuerbereich.kirchensteuer && b.absetzbar > 0);
}

/// Das Band zu offenen Raten vergangener Steuerjahre, die gerade nicht gewählt
/// sind; `jahr` ist das älteste davon. `null`, wenn es keine gibt. Auch Raten,
/// die nicht zum Haushalt passen, zählen: Gezahlt sind sie trotzdem nicht.
({int jahr, String text})? offeneRatenAndererJahre(
  List<Vorauszahlungslage> lagen, {
  required int angezeigt,
  required DateTime stichtag,
}) {
  final offene = [
    for (final Vorauszahlungslage(:rate) in lagen)
      if (rate.steuerjahr < stichtag.year && rate.steuerjahr != angezeigt && rate.offenMitBetrag)
        rate,
  ];
  if (offene.isEmpty) return null;
  final jahre = {for (final r in offene) r.steuerjahr}.toList()..sort();
  final fuer = 'Für ${aufzaehlung([for (final jahr in jahre) '$jahr'])}';
  final betrag = _betragInKlammern(offene);
  return (
    jahr: jahre.first,
    text: offene.length == 1
        ? '$fuer ist noch 1 Rate$betrag nicht als bezahlt eingetragen. Sie zählt dort nicht mit.'
        : '$fuer sind noch ${offene.length} Raten$betrag nicht als bezahlt eingetragen. Sie '
            'zählen dort nicht mit.',
  );
}

/// Was wegfällt, weil die Erklärung einer Person nicht zählt. Mit
/// [offeneEigene] liegt es an ihren eigenen Raten, die nicht als bezahlt
/// eingetragen sind.
Steuerhinweis _verfallenderTeil(
  VerfallendeBetraege v,
  String Function(Belegperson person) name,
  int offeneEigene,
) {
  final person = name(v.person);
  final andere =
      name(v.person == Belegperson.person1 ? Belegperson.person2 : Belegperson.person1);
  final kapital = 'die Hälfte der Kapitalerträge (${euro(v.kapitalertraege)}, einbehalten '
      '${euro(v.kapitalertragsteuer)})';
  final mitKapital = v.kapitalertraege != 0 || v.kapitalertragsteuer != 0;
  final anteil = 'der Anteil an den gemeinsamen Vorauszahlungen (${euro(v.vorauszahlungen)})';
  final anfang = '${nichtsEigenes(person, offeneRaten: offeneEigene)}.';
  final auchRaten = 'Auch $anteil zählt nicht mit.';
  if (v.belege == 0 && !mitKapital) {
    return (
      typ: StatusTyp.warnung,
      text: '$anfang Darum zählt $anteil nicht mit.',
      // Ist die eigene Rate bezahlt, zählt der Anteil von selbst wieder.
      ziel: offeneEigene == 0 ? Hinweisziel.haushalt : null,
    );
  }
  if (v.belege == 0) {
    return (
      typ: StatusTyp.warnung,
      text: [
        anfang,
        'Darum zählt $kapital nicht mit.',
        if (v.vorauszahlungen != 0) auchRaten,
      ].join(' '),
      ziel: Hinweisziel.haushalt,
    );
  }
  return (
    typ: StatusTyp.warnung,
    text: [
      anfang,
      'Darum zählt die Hälfte der gemeinsamen Belege (${euro(v.belege)}) nicht mit.',
      'Hat $andere sie allein bezahlt, ordne die Belege $andere zu.',
      if (mitKapital)
        'Auch $kapital fehlt; eigene Beträge trägst du unter „Haushalt ändern“ ein.',
      if (v.vorauszahlungen != 0) auchRaten,
    ].join(' '),
    ziel: Hinweisziel.belege,
  );
}

// ---- Belege ----

/// Die Notiz, mit der die App einen Beleg aus der Nebenkostenabrechnung
/// festhält, siehe `belegnotiz35a`.
final _erzeugteNotiz = RegExp(
  r'^aus der Nebenkostenabrechnung( \d{2}\.\d{2}\.\d{4} – \d{2}\.\d{2}\.\d{4})?$',
);

/// Die kleine zweite Zeile eines Belegs: seine Notiz, davor die Herkunft, wenn
/// er festgehalten ist oder zu einer [quelle] gehört, die es noch gibt. Was die
/// App beim Festhalten selbst als Notiz eingetragen hat, sagt dasselbe und steht
/// nicht doppelt da. Der Zusatz zur Nebenkostenabrechnung steht hinter der
/// Herkunft und vor der eigenen Notiz.
String belegzeile(Steuerbeleg b, {Belegquelle? quelle}) {
  final festgehalten = !b.automatisch && b.herkunft == belegherkunftNebenkosten;
  final herkunft = festgehalten
      ? 'aus der Nebenkostenabrechnung festgehalten'
      : switch (quelle) {
          Buchungsquelle() => 'aus dem Haushaltsbuch',
          Zahlungsquelle() => 'aus einer Vertragszahlung',
          null => null,
        };
  if (herkunft == null) {
    return b.anzeigezusatz.isEmpty ? b.notiz : '${b.notiz} · ${b.anzeigezusatz}';
  }
  final notiz = b.notiz.trim();
  return [
    herkunft,
    if (b.anzeigezusatz.isNotEmpty) b.anzeigezusatz,
    if (notiz.isNotEmpty && !(festgehalten && _erzeugteNotiz.hasMatch(notiz))) notiz,
  ].join(' · ');
}

/// Modul Steuer nach den Figma-Screens „Steuer · …“: Schätzung der
/// Einkommensteuer je Anlage und die Belegsammlung des Steuerjahres.
class SteuerScreen extends ConsumerStatefulWidget {
  const SteuerScreen({super.key, this.onNebenkostenOeffnen});

  /// Öffnet die Abrechnung eines automatischen Belegs; ohne fehlt der Knopf dazu.
  final ValueChanged<Nebenkostenziel>? onNebenkostenOeffnen;

  @override
  ConsumerState<SteuerScreen> createState() => _SteuerScreenState();
}

class _SteuerScreenState extends ConsumerState<SteuerScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();
  _Bereich _bereich = _Bereich.uebersicht;

  /// Filter der Belege; `null` zeigt alle Personen.
  Belegperson? _person;
  bool _ohneNachweis = false;

  @override
  void dispose() {
    _suche.dispose();
    _suchfokus.dispose();
    super.dispose();
  }

  /// Das Suchfeld steht bei den Belegen; Flutter holt den Fokus nach, sobald
  /// das Feld dort aufgebaut ist.
  void _zurSuche() {
    setState(() => _bereich = _Bereich.belege);
    _suchfokus.requestFocus();
    _suche.selection = TextSelection(baseOffset: 0, extentOffset: _suche.text.length);
  }

  void _melden(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _jahrWaehlen(int jahr) {
    if (jahr < _minJahr || jahr > _maxJahr) return;
    ref.read(steuerRepositoryProvider).setzeSteuerjahr(jahr);
  }

  /// Öffnet einen Beleg, ohne [bisher] einen neuen. [quelle] ist die Buchung
  /// oder Zahlung, zu der er gehört.
  Future<void> _belegBearbeiten(
    Steueruebersicht u, {
    Steuerbeleg? bisher,
    Belegquelle? quelle,
  }) async {
    if (bisher != null && bisher.automatisch) {
      final zuNebenkosten = widget.onNebenkostenOeffnen;
      final id = bisher.abrechnungId;
      final abrechnung =
          id == null ? null : ref.read(nebenkostenuebersichtProvider).value?.mit(id);
      // Der Knopf führt zur Abrechnung genau dieses Belegs; eine frühere Meldung
      // davor führte zu einer anderen.
      final melder = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
      melder.showSnackBar(SnackBar(
        // Auch mit dem Knopf verschwindet sie von selbst.
        persist: false,
        content: const Text(
          'Dieser Beleg stammt aus der Nebenkostenabrechnung und wird dort geändert.',
        ),
        action: zuNebenkosten == null
            ? null
            : SnackBarAction(
                label: 'Zur Abrechnung',
                onPressed: () => zuNebenkosten((
                  nebenkosten: true,
                  objektId: abrechnung?.wohnung?.id,
                  abrechnungId: abrechnung?.id,
                  zaehlerId: null,
                )),
              ),
      ));
      return;
    }
    final stichtag = ref.read(stichtagProvider);
    final jahr = await showDialog<int>(
      context: context,
      builder: (_) => BelegDialog(
        bisher: bisher,
        quelle: quelle,
        namen: u.namen,
        zweiErklaerungen: u.zweiErklaerungen,
        mitPerson2: !u.ohnePerson2,
        abrechnungVorhanden: bisher != null &&
            (ref
                    .read(paragraf35aStaendeProvider)
                    .value
                    ?.any((n) => n.belege.any((b) => b.id == bisher.id)) ??
                false),
        vorgabeDatum: stichtag.year == u.steuerjahr ? stichtag : datum(u.steuerjahr, 12, 31),
      ),
    );
    // Ein Beleg mit Datum in einem anderen Jahr verschwindet aus dieser Liste.
    if (jahr == null || jahr == u.steuerjahr || !mounted) return;
    _melden('Der Beleg zählt für das Steuerjahr $jahr.');
  }

  void _lohnBearbeiten(
    Steueruebersicht u, {
    required bool erste,
    bool aufSteuerklasse = false,
  }) =>
      showDialog<void>(
        context: context,
        builder: (_) => LohnDialog(
          steuerjahr: u.steuerjahr,
          person: erste ? steuerPerson1 : steuerPerson2,
          name: erste ? u.namen.$1 : u.namen.$2,
          bisher: erste ? u.lohn.$1 : u.lohn.$2,
          steuerperson: erste ? u.steuerpersonen.$1 : u.steuerpersonen.$2,
          vorjahr: erste ? u.lohnVorjahr.$1 : u.lohnVorjahr.$2,
          steuerklasseVorjahr:
              erste ? u.steuerklassenVorjahr.$1 : u.steuerklassenVorjahr.$2,
          aufSteuerklasse: aufSteuerklasse,
        ),
      );

  void _hinweisFolgen(Steueruebersicht u, Hinweisziel ziel) {
    switch (ziel) {
      case Hinweisziel.haushalt:
        _haushaltBearbeiten(u);
      case Hinweisziel.lohnPerson1:
        _lohnBearbeiten(u, erste: true);
      case Hinweisziel.lohnPerson2:
        _lohnBearbeiten(u, erste: false);
      case Hinweisziel.lohnBeide:
        setState(() => _bereich = _Bereich.arbeitslohn);
      case Hinweisziel.belege:
        _belegeZeigen(person: Belegperson.gemeinsam);
      case Hinweisziel.kirchensteuerbelege:
        // Der Beleg kann jeder Person gehören; gefunden wird er an der Kategorie.
        _belegeZeigen(suche: 'Kirchensteuer');
    }
  }

  /// Wechselt zu den Belegen und setzt alle Filter neu: Ein alter verdeckte
  /// sonst die Belege, um die es geht.
  void _belegeZeigen({Belegperson? person, String suche = ''}) => setState(() {
        _bereich = _Bereich.belege;
        _person = person;
        _ohneNachweis = false;
        _suche.text = suche;
      });

  void _rentenBearbeiten(Steueruebersicht u, {required bool erste}) => showDialog<void>(
        context: context,
        builder: (_) => RentenDialog(
          person: erste ? steuerPerson1 : steuerPerson2,
          name: erste ? u.namen.$1 : u.namen.$2,
          regelaltersrente: erste ? u.regelaltersrente.$1 : u.regelaltersrente.$2,
          kalenderStart: ref.read(stichtagProvider),
          bisher: erste ? u.renten.$1 : u.renten.$2,
        ),
      );

  /// Öffnet eine Rentenanpassung der Person; ohne [bisher] eine neue.
  void _anpassungBearbeiten(
    Steueruebersicht u, {
    required bool erste,
    RentenanpassungZeile? bisher,
  }) {
    final name = erste ? u.namen.$1 : u.namen.$2;
    final angaben = (erste ? u.schaetzung.person1 : u.schaetzung.person2).angaben;
    final verlauf = angaben.rentenverlauf;
    if (bisher == null && verlauf.ausgangswerte.summe == 0 && verlauf.anpassungen.isEmpty) {
      return _melden('Für $name sind noch keine Renten erfasst – zuerst „$name ändern“ wählen.');
    }
    // Die Renten steigen in aller Regel zum 1. Juli.
    final juli = datum(u.steuerjahr, 7, 1);
    final beginn = angaben.rentenbeginn;
    final frei = (beginn == null || monatsnummer(juli) > monatsnummer(beginn)) &&
        !verlauf.anpassungen.any((a) => monatsnummer(a.gueltigAb) == monatsnummer(juli));
    showDialog<void>(
      context: context,
      builder: (_) => RentenanpassungDialog(
        person: erste ? steuerPerson1 : steuerPerson2,
        name: name,
        verlauf: verlauf,
        rentenbeginn: beginn,
        kalenderStart: ref.read(stichtagProvider),
        vorgabeAb: frei ? juli : null,
        bisher: bisher,
      ),
    );
  }

  /// Karte „Rentenanpassungen“: je Anpassung die Monatsrenten ab ihrem Monat
  /// und was sich gegenüber den Beträgen davor ändert, die neueste zuerst.
  Widget _rentenanpassungen(Steueruebersicht u) {
    final anpassungen = [...u.rentenanpassungen]..sort((a, b) {
        final nachMonat = b.gueltigAb.compareTo(a.gueltigAb);
        return nachMonat != 0 ? nachMonat : a.person.compareTo(b.person);
      });
    bool erste(RentenanpassungZeile z) => z.person == steuerPerson1;
    Rentenverlauf verlauf(RentenanpassungZeile z) =>
        (erste(z) ? u.schaetzung.person1 : u.schaetzung.person2).angaben.rentenverlauf;

    return Wertetabelle(
      kopfUmbrechend: true,
      titel: 'Rentenanpassungen',
      zusammenfassung: 'neue Monatsrenten ab einem Monat',
      positionTitel: 'Gültig ab',
      leerText: 'Noch keine Rentenanpassung – es gelten die Monatsrenten ab Rentenbeginn.',
      aktionen: [
        ('Anpassung ${u.namen.$1}', () => _anpassungBearbeiten(u, erste: true)),
        if (!u.ohnePerson2)
          ('Anpassung ${u.namen.$2}', () => _anpassungBearbeiten(u, erste: false)),
      ],
      spalten: const [
        Wertespalte('Gesetzliche Rente', breite: 132),
        Wertespalte('Betriebsrente', breite: 116),
        Wertespalte('Private Rente', breite: 116),
      ],
      zeilen: [
        for (final z in anpassungen)
          Wertezeile(
            'ab ${datumText(z.gueltigAb)} · ${erste(z) ? u.namen.$1 : u.namen.$2}',
            [euro(z.gesetzlicheRente), euro(z.betriebsrente), euro(z.privateRente)],
            hinweis: _aenderung(
              verlauf(z).vor(z.gueltigAb),
              Rentenbetraege(
                gesetzlich: z.gesetzlicheRente,
                betrieb: z.betriebsrente,
                privat: z.privateRente,
              ),
            ),
          ),
      ],
      onTap: (i) => _anpassungBearbeiten(u, erste: erste(anpassungen[i]), bisher: anpassungen[i]),
    );
  }

  void _haushaltBearbeiten(Steueruebersicht u) => showDialog<void>(
        context: context,
        builder: (_) => HaushaltDialog(
          steuerjahr: u.steuerjahr,
          stand: u.jahresstand,
          namen: u.namen,
          person2Benutzt: u.person2Benutzt,
          // Lädt der Stand noch, prüft ihn der Dialog vor jedem Schreiben.
          sperre: formsperre(
            ref.read(erklaerungsjahrProvider(u.steuerjahr)).value?.lagen ?? const [],
          ),
          steuerpersonen: u.steuerpersonen,
          kapitalertraegeEigene: u.kapitalertraegeEigene,
          kapitalertraegeAusEinnahmen: u.kapitalertraegeAusEinnahmen,
          kapitalertragsteuer: u.schaetzung.haushalt.einbehalteneKapitalertragsteuer,
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Ohne lesbares Planjahr fehlt oft schon das Steuerjahr, und die Übersicht
    // lädt ohne Ende. Woran es liegt, sagt der Stand der Nebenkosten.
    final paragraf35a = ref.watch(paragraf35aStaendeProvider);
    if (paragraf35a.error case final PlanjahrUnlesbar fehler) {
      return _fehlerseite(Planjahrfehler(fehler: fehler));
    }

    final uebersicht = ref.watch(steueruebersichtProvider);
    // Ohne lesbare Einstellungen fehlt schon das Steuerjahr; auch dann lädt sie
    // ohne Ende.
    final einstellungen = ref.watch(einstellungenProvider);
    final fehler = uebersicht.error ?? (uebersicht.hasValue ? null : einstellungen.error);
    if (fehler != null) {
      return _fehlerseite(Center(
        child: Text('Die Steuerschätzung konnte nicht berechnet werden: $fehler'),
      ));
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());

    // Die Dialoge lesen die Erklärungen des Jahres und die Nebenkosten beim Öffnen. Ein
    // Anbieter, dem niemand zuhört, nennte dann zuerst einen alten Stand.
    ref.watch(erklaerungsjahrProvider(uebersicht.requireValue.steuerjahr));

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _inhalt(uebersicht.requireValue),
      ),
    );
  }

  Widget _jahreswahl(int jahr) => Zeitraumwahl(
        text: '$jahr',
        onZurueck: () => _jahrWaehlen(jahr - 1),
        onWeiter: () => _jahrWaehlen(jahr + 1),
      );

  /// Lässt sich nichts rechnen, bleibt der Kopf stehen: Über die Jahreswahl geht
  /// es zu einem anderen Steuerjahr. Erfassen lässt sich nichts; auch Strg+N tut
  /// dann nichts. Ohne lesbares Planjahr ist das Steuerjahr nur bekannt, wenn es
  /// von Hand gewählt ist.
  Widget _fehlerseite(Widget fehler) {
    final jahr = ref.watch(steuerjahrProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            child: Modulkopf(
              titel: jahr == null ? 'Steuer' : 'Steuer $jahr',
              untertitel: _untertitel,
              aktionen: [
                if (jahr != null) _jahreswahl(jahr),
                const FilledButton(onPressed: null, child: Text('Beleg erfassen')),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          fehler,
        ],
      ),
    );
  }

  /// Der Zusatz der ersten Kennzahl. Sie zeigt immer die laufende Schätzung –
  /// auch wenn die Karte darunter schon Bescheide nennt.
  String _schaetzungszusatz(Steueruebersicht u) {
    if (!u.hatEinkuenfte) return 'noch ohne Lohn und Renten';
    if (u.schaetzung.vorlaeufig) return 'mit vorläufigem Lohn';
    final lagen = ref.watch(erklaerungsjahrProvider(u.steuerjahr)).value?.lagen ?? const [];
    // Wo es keine Erklärung gibt, kommt auch kein Bescheid.
    final erwartet =
        lagen.where((l) => l.erwartet && l.stand != Erklaerungsstand.keineErklaerung);
    if (erwartet.isNotEmpty &&
        erwartet.every((l) =>
            l.stand == Erklaerungsstand.bescheid && l.standquelle == Standquelle.erklaerung)) {
      return 'Schätzung – Bescheid siehe unten';
    }
    return u.zweiErklaerungen ? 'Summe beider Erklärungen' : 'grobe Schätzung';
  }

  List<Widget> _inhalt(Steueruebersicht u) {
    final s = u.schaetzung;
    final jahr = u.steuerjahr;
    final zeilen = _Zeilen(u);
    final fehlend = s.belege.fehlendeBelege;
    // Solange die Raten laden, fehlt nur ihr Band.
    final andereJahre = offeneRatenAndererJahre(
      ref.watch(vorauszahlungslagenProvider).value ?? const [],
      angezeigt: jahr,
      stichtag: ref.watch(stichtagProvider),
    );
    const abstand = SizedBox(height: Mass.abstand24);

    Widget tabelle(
      String titel,
      String zusammenfassung,
      List<Personenzeile> inhalt, {
      List<(String, VoidCallback)> aktionen = const [],
      bool mitBetraegen = true,
    }) =>
        Personentabelle(
          titel: titel,
          zusammenfassung: mitBetraegen ? '$zusammenfassung${zeilen.zaehltNicht}' : zusammenfassung,
          namen: u.namen,
          zeilen: inhalt,
          aktionen: aktionen,
          summentitel: u.zweiErklaerungen ? 'Summe' : 'Haushalt',
          ohnePerson2: u.ohnePerson2,
          // In Zusammenfassung und Knöpfen stehen Namen, und die können lang sein.
          kopfUmbrechend: aktionen.isNotEmpty,
        );

    final haushaltAendern = [('Haushalt ändern', () => _haushaltBearbeiten(u))];
    List<(String, VoidCallback)> jePerson(void Function(bool erste) oeffnen) => [
          ('${u.namen.$1} ändern', () => oeffnen(true)),
          if (!u.ohnePerson2) ('${u.namen.$2} ändern', () => oeffnen(false)),
        ];

    return [
      Modulkuerzel(
        onNeu: () => _belegBearbeiten(u),
        onSuchen: _zurSuche,
        child: Modulkopf(
          titel: 'Steuer $jahr',
          untertitel: _untertitel,
          aktionen: [
            _jahreswahl(jahr),
            FilledButton(
              onPressed: () => _belegBearbeiten(u),
              child: const Text('Beleg erfassen'),
            ),
          ],
        ),
      ),
      abstand,
      // Bei schmalem Fenster brechen Titel und Zusatz um; alle vier Karten bleiben
      // gleich hoch.
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (bezeichnung, wert, zusatz)) in [
              (
                s.erstattung < 0 ? 'Voraussichtliche Nachzahlung' : 'Voraussichtliche Erstattung',
                euroMitVorzeichen(s.erstattung),
                _schaetzungszusatz(u),
              ),
              (
                'Zu versteuerndes Einkommen',
                euro(s.zuVersteuerndesEinkommen),
                'Durchschnittssteuersatz '
                    '${prozent(s.durchschnittssteuersatz, nachkommastellen: 1)}',
              ),
              ('Steuer gesamt', euro(s.steuerGesamt), gezahltZusatz(s)),
              (
                'Belege $jahr',
                '${u.belege.length}',
                u.belege.isEmpty
                    ? 'noch keine Belege'
                    : fehlend == 0
                        ? 'alle mit Nachweis'
                        : '${_anzahlBelege(fehlend)} ohne Nachweis',
              ),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: Mass.abstand16),
              Expanded(
                child: KpiKarte(
                  bezeichnung: bezeichnung,
                  wert: wert,
                  zusatz: zusatz,
                  umbrechen: true,
                ),
              ),
            ],
          ],
        ),
      ),
      abstand,
      Erklaerungskarte(
        steuerjahr: jahr,
        namen: u.namen,
        onJahr: _jahrWaehlen,
        onSteuerklasse: (person) => _lohnBearbeiten(
          u,
          erste: person == Belegperson.person1,
          aufSteuerklasse: true,
        ),
      ),
      abstand,
      Vorauszahlungskarte(steuerjahr: jahr, namen: u.namen),
      abstand,
      for (final (i, hinweis) in steuerhinweise(u).indexed) ...[
        if (i > 0) const SizedBox(height: Mass.abstand8),
        Hinweisband(
          typ: hinweis.typ,
          text: hinweis.text,
          zusatz: i == 0 ? parameterZusatz(jahr, u.parameter) : null,
          aktion: hinweis.ziel?.knopf,
          onAktion: switch (hinweis.ziel) {
            final ziel? => () => _hinweisFolgen(u, ziel),
            null => null,
          },
        ),
      ],
      if (andereJahre case (jahr: final aeltestes, :final text)) ...[
        const SizedBox(height: Mass.abstand8),
        Hinweisband(
          typ: StatusTyp.warnung,
          text: text,
          aktion: 'Zu $aeltestes',
          onAktion: () => _jahrWaehlen(aeltestes),
        ),
      ],
      abstand,
      Wrap(
        spacing: Mass.abstand8,
        runSpacing: Mass.abstand8,
        children: [
          for (final bereich in _Bereich.values)
            AuswahlChip(
              text: bereich.bezeichnung,
              ausgewaehlt: bereich == _bereich,
              onTap: () => setState(() => _bereich = bereich),
            ),
        ],
      ),
      abstand,
      ...switch (_bereich) {
        _Bereich.uebersicht => [
            tabelle(
              'Steuerberechnung',
              zeilen.veranlagung,
              zeilen.steuerberechnung,
              aktionen: haushaltAendern,
            ),
            abstand,
            tabelle(
              'Persönliche Angaben',
              zeilen.zusammenfassungAngaben,
              zeilen.persoenlicheAngaben,
              mitBetraegen: false,
            ),
            abstand,
            _Listenkarte(
              titel: 'Nicht berücksichtigt',
              untertitel: 'Bei Bedarf mit Steuerberatung oder ELSTER prüfen.',
              punkte: _nichtBeruecksichtigt(s.form),
            ),
          ],
        _Bereich.arbeitslohn => [
            tabelle(
              'Arbeitslohn – Anlage N',
              zeilen.zusammenfassungLohn,
              zeilen.arbeitslohn,
              aktionen: jePerson((erste) => _lohnBearbeiten(u, erste: erste)),
            ),
            abstand,
            tabelle(
              'Werbungskosten',
              'Wege zur Arbeit, Homeoffice und Belege',
              zeilen.werbungskosten,
            ),
          ],
        _Bereich.renten => [
            tabelle(
              'Renten – Anlage R',
              'Monatsrenten aus dem Rentenbescheid',
              zeilen.renten,
              aktionen: jePerson((erste) => _rentenBearbeiten(u, erste: erste)),
            ),
            abstand,
            _rentenanpassungen(u),
            abstand,
            tabelle(
              'Kapitalerträge – Anlage KAP',
              zeilen.zusammenfassungKapital,
              zeilen.kapitalertraege,
              aktionen: haushaltAendern,
            ),
          ],
        _Bereich.abzuege => [
            tabelle(
              'Sonderausgaben – Anlage Vorsorgeaufwand',
              'aus Lohnsteuerbescheinigung, Renten und Belegen',
              zeilen.vorsorgeaufwand,
            ),
            abstand,
            tabelle(
              'Weitere Sonderausgaben',
              'Anlage Sonderausgaben und Anlage Kind',
              zeilen.weitereSonderausgaben,
            ),
            abstand,
            tabelle(
              'Außergewöhnliche Belastungen',
              'Krankheit, Pflege, Behinderung',
              zeilen.belastungen,
            ),
          ],
        _Bereich.belege => _belege(u),
      },
    ];
  }

  List<Widget> _belege(Steueruebersicht u) {
    final suche = _suche.text.trim().toLowerCase();
    // Lädt die Verbindung zu Buchungen und Zahlungen oder ist sie nicht lesbar,
    // steht die Liste ohne diese Herkunft da.
    final verbindung = ref.watch(belegquellenProvider);
    final quellen = verbindung.isLoading ? null : verbindung.value;
    Belegquelle? quelle(Steuerbeleg b) => quellen?.quelleZuBeleg[b.id];
    // Bei einer Person fehlt Person 2 im Filter – außer es gibt noch Belege von
    // ihr, sonst wären sie nur unter „Alle“ zu finden.
    final personen = [
      for (final p in Belegperson.values)
        if (p != Belegperson.person2 || !u.ohnePerson2 || u.schaetzung.belege.hatBeleg(p)) p,
    ];
    final person = personen.contains(_person) ? _person : null;
    final sichtbar = [
      for (final b in u.belege)
        if ((person == null || b.person == person) &&
            (!_ohneNachweis || !b.belegVorhanden) &&
            (suche.isEmpty ||
                '${b.beschreibung} ${b.kategorie} ${b.notiz} ${belegzeile(b, quelle: quelle(b))}'
                    .toLowerCase()
                    .contains(suche)))
          b,
    ];
    final gefiltert = person != null || _ohneNachweis || suche.isNotEmpty;

    return [
      Wrap(
        spacing: Mass.abstand8,
        runSpacing: Mass.abstand8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AuswahlChip(
            text: 'Alle',
            ausgewaehlt: person == null,
            onTap: () => setState(() => _person = null),
          ),
          for (final p in personen)
            AuswahlChip(
              text: u.personenname(p),
              ausgewaehlt: p == person,
              onTap: () => setState(() => _person = p),
            ),
          const SizedBox(width: Mass.abstand8),
          AuswahlChip(
            text: 'Ohne Nachweis',
            ausgewaehlt: _ohneNachweis,
            onTap: () => setState(() => _ohneNachweis = !_ohneNachweis),
          ),
          const SizedBox(width: Mass.abstand8),
          Suchfeld(
            controller: _suche,
            focusNode: _suchfokus,
            hinweis: 'Beleg oder Kategorie suchen',
            onChanged: (_) => setState(() {}),
            // Schmaler als sonst, damit die Knöpfe daneben in der Zeile bleiben.
            breite: 280,
          ),
          _ausgabe(u, quellen, laedt: verbindung.isLoading),
        ],
      ),
      if (gefiltert && u.belege.isNotEmpty) ...[
        const SizedBox(height: Mass.abstand8),
        Text(
          '„Als CSV speichern“ und „Kopieren“ nehmen '
          '${switch (u.belege.length) {
            1 => 'den einen Beleg',
            final n => 'alle ${ganzzahlText(n)} Belege',
          }} für ${u.steuerjahr}.',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: AppFarben.textSekundaer),
        ),
      ],
      const SizedBox(height: Mass.abstand24),
      _Belegtabelle(
        uebersicht: u,
        belege: sichtbar,
        quelle: quelle,
        onTap: (beleg) => _belegBearbeiten(u, bisher: beleg, quelle: quelle(beleg)),
      ),
      const SizedBox(height: Mass.abstand24),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Kennzahlkarte(
              titel: 'Summen ${u.steuerjahr} je Bereich',
              zeilen: [
                for (final summe in u.schaetzung.belege.summen)
                  (
                    '${bereichText(summe.bereich)} · ${_anzahlBelege(summe.anzahl)}',
                    euro(summe.absetzbar),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Mass.abstand16),
          Expanded(
            child: _Listenkarte(titel: 'Tipps', punkte: _tipps(u.schaetzung.form)),
          ),
        ],
      ),
    ];
  }

  /// „Als CSV speichern“ und „Kopieren“ für alle Belege des Jahres, was auch
  /// immer gefiltert ist. Solange die Verbindung zu Buchungen und Zahlungen
  /// lädt, wäre die Herkunft falsch; ist sie nicht lesbar, bleibt sie leer.
  Widget _ausgabe(Steueruebersicht u, Belegquellen? quellen, {required bool laedt}) {
    final jahr = u.steuerjahr;
    final leer = u.belege.isEmpty;
    final gesperrt = leer
        ? 'Für $jahr gibt es noch keine Belege.'
        : laedt
            ? 'Steuerbelege werden geladen …'
            : null;
    final einer = u.belege.length == 1;
    final belege = einer
        ? 'Der eine Beleg für $jahr'
        : 'Alle ${ganzzahlText(u.belege.length)} Belege für $jahr';
    final filter = einer ? '' : ', auch wenn ein Filter gesetzt ist';
    return Listenausgabe(
      tabelle: gesperrt == null ? () => belegtabelle(u, quellen) : null,
      dateiname: belegdateiname(jahr),
      dialogtitel: 'Steuerbelege speichern',
      was: (eine: 'Beleg', mehrere: 'Belege'),
      csvTooltip: gesperrt ?? '$belege$filter. Die Datei ist nicht verschlüsselt.',
      kopierenTooltip: gesperrt ?? '$belege in die Zwischenablage$filter.',
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Belegzeile“.
class _Belegtabelle extends StatelessWidget {
  const _Belegtabelle({
    required this.uebersicht,
    required this.belege,
    required this.quelle,
    required this.onTap,
  });

  final Steueruebersicht uebersicht;

  /// Die Belege nach Filter und Suche.
  final List<Steuerbeleg> belege;

  /// Die Buchung oder Zahlung, zu der ein Beleg gehört.
  final Belegquelle? Function(Steuerbeleg beleg) quelle;
  final ValueChanged<Steuerbeleg> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final jahr = uebersicht.steuerjahr;
    final gesamt = uebersicht.belege.length;
    final anzahl = belege.length == gesamt
        ? _anzahlBelege(gesamt)
        : '${belege.length} von $gesamt Belegen';
    final absetzbar = belege.fold<double>(0, (summe, b) => summe + b.absetzbar);

    return Datentabelle(
      rollend: false,
      mindestbreite: 1100,
      leerText: gesamt == 0
          ? 'Noch keine Belege für $jahr – mit „Beleg erfassen“ beginnen.'
          : 'Kein Beleg passt zu Filter und Suche.',
      kopf: Tabellenkopf(
        'Belege $jahr',
        '$anzahl · absetzbar ${euro(absetzbar)}',
      ),
      spalten: const [
        Tabellenspalte('Datum', breite: 84),
        Tabellenspalte('Beschreibung'),
        Tabellenspalte('Steuerkategorie', breite: 250),
        Tabellenspalte('Person', breite: 88),
        Tabellenspalte('Betrag', breite: 124, rechts: true),
        Tabellenspalte('Absetzbar', breite: 104, rechts: true),
        Tabellenspalte('Beleg', breite: 100),
      ],
      zeilen: belege.length,
      onTap: (i) => onTap(belege[i]),
      zellen: (context, i) {
        final b = belege[i];
        return [
          _Zweizeilen(
            datumText(b.datum),
            b.steuerjahr == b.datum.year ? '' : 'zählt für ${b.steuerjahr}',
            stil: normal,
          ),
          _Zweizeilen(
            b.beschreibung,
            belegzeile(b, quelle: quelle(b)),
            stil: betont,
            untenGanz: true,
          ),
          _Zweizeilen(
            b.kategorie,
            b.bereich == null ? '⚠ Kategorie prüfen' : b.anlage,
            stil: normal,
          ),
          _Zweizeilen(
            uebersicht.personenname(b.person),
            uebersicht.zweiErklaerungen && b.person == Belegperson.gemeinsam
                ? 'je zur Hälfte'
                : '',
            stil: normal,
          ),
          _Zweizeilen(
            euro(b.betrag),
            b.erstattung > 0 ? '${euro(b.erstattung)} erstattet' : '',
            stil: normal,
            rechts: true,
          ),
          Text(euro(b.absetzbar), style: betont),
          b.belegVorhanden
              ? const StatusChip(typ: StatusTyp.positiv, text: 'Vorhanden')
              : const StatusChip(typ: StatusTyp.warnung, text: 'Fehlt'),
        ];
      },
    );
  }
}

/// Zelle mit einer Hauptzeile und, falls vorhanden, einer kleinen zweiten. Eine
/// gekürzte Hauptzeile steht ganz im Tooltip.
class _Zweizeilen extends StatelessWidget {
  const _Zweizeilen(
    this.oben,
    this.unten, {
    required this.stil,
    this.rechts = false,
    this.untenGanz = false,
  });

  final String oben;
  final String unten;
  final TextStyle? stil;
  final bool rechts;

  /// Zeigt die zweite Zeile unter dem Mauszeiger ganz, auch wenn sie gekürzt ist.
  final bool untenGanz;

  @override
  Widget build(BuildContext context) {
    final klein =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final zweite = Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: klein);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: rechts ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Titelhinweis(
          titel: oben,
          stil: stil,
          child: Text(oben, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
        ),
        if (unten.isNotEmpty)
          untenGanz
              ? Tooltip(
                  message: unten,
                  excludeFromSemantics: true,
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: zweite,
                )
              : zweite,
      ],
    );
  }
}

/// Karte mit Titel und einer Liste von Hinweisen (Figma: „Karte · Nicht
/// berücksichtigt“ und „Karte · Tipps“).
class _Listenkarte extends StatelessWidget {
  const _Listenkarte({required this.titel, this.untertitel, required this.punkte});

  final String titel;
  final String? untertitel;
  final List<String> punkte;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titel, style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
            if (untertitel != null) ...[
              const SizedBox(height: Mass.abstand4),
              Text(
                untertitel!,
                style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
              ),
            ],
            const SizedBox(height: Mass.abstand8),
            for (final punkt in punkte)
              Padding(
                padding: const EdgeInsets.only(top: Mass.abstand4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•', style: sekundaer),
                    const SizedBox(width: Mass.abstand8),
                    Expanded(child: Text(punkt, style: sekundaer)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
