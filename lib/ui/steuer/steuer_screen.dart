import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/steuer_repository.dart';
import '../../domain/rente/rentenverlauf.dart';
import '../../domain/steuer/steuerbelege.dart';
import '../../domain/steuer/steuerschaetzung.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/personentabelle.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/wertetabelle.dart';
import '../widgets/zeitraumwahl.dart';
import 'steuer_anbieter.dart';
import 'steuer_dialoge.dart';

const _untertitel = 'Grobe Schätzung aus Lohnsteuerbescheinigung, Renten und Belegen – '
    'ersetzt keine Steuerberatung.';

/// Frühestes und spätestes Jahr der Jahreswahl.
const _minJahr = 2000;
const _maxJahr = 2100;

const _nichtBeruecksichtigt = [
  'Altersentlastungsbetrag (ab 64 Jahren für Lohn und Nebeneinkünfte) und '
      'Versorgungsfreibetrag (Pensionen)',
  'Günstigerprüfung Kinderfreibetrag gegen Kindergeld, Riester-Günstigerprüfung (Anlage AV)',
  'Progressionsvorbehalt (z. B. Eltern-, Kranken-, Arbeitslosengeld), Selbstständigkeit, '
      'Vermietung',
  'Teilmonate bei Aktivrente im Jahr des Erreichens der Regelaltersgrenze',
  'Exakte Kirchensteuer bei glaubensverschiedener Ehe, Kirchgeld',
];

const _tipps = [
  'Belege digital ablegen (Foto oder PDF), 10 Jahre Aufbewahrung empfohlen',
  '§ 35a: nur Arbeits- und Fahrtkosten, nur unbar gezahlt',
  'Krankheitskosten nur mit Verordnung, abzüglich Erstattung',
  'Spenden über 300 € nur mit Zuwendungsbestätigung',
  'Gemeinsame Belege zählen bei beiden Personen je zur Hälfte',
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

/// Baut die Zeilen der Steuertabellen aus einer Schätzung.
class _Zeilen {
  const _Zeilen(this.u);

  final Steueruebersicht u;

  Steuerschaetzung get s => u.schaetzung;

  double _p(String schluessel) => s.parameter.wert(schluessel);

  /// Beträge beider Personen und ihre Summe.
  Personenzeile _betraege(
    String position,
    double Function(Personenergebnis person) wert, {
    String hinweis = '',
    bool summe = false,
  }) =>
      Personenzeile(
        position,
        person1: euro(wert(s.person1)),
        person2: euro(wert(s.person2)),
        haushalt: euro(s.summe(wert)),
        hinweis: hinweis,
        summe: summe,
      );

  /// Angaben je Person ohne Summe.
  Personenzeile _jePerson(
    String position,
    String Function(Personenergebnis person) wert, {
    String hinweis = '',
  }) =>
      Personenzeile(position, person1: wert(s.person1), person2: wert(s.person2), hinweis: hinweis);

  /// Ein Wert, der nur für den Haushalt gilt.
  Personenzeile _haushalt(String position, String wert, {String hinweis = '', bool summe = false}) =>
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
  /// Rechenweg, bei zwei betroffenen Personen mit Namen.
  String get _hinweisGesetzlicheRente {
    final wege = [
      for (final (name, person) in [(u.namen.$1, s.person1), (u.namen.$2, s.person2)])
        if (_rechenweg(person) case final weg?) (name, weg),
    ];
    return switch (wege) {
      [] => 'Monatsrente × Rentenmonate',
      [(_, final weg)] => weg,
      _ => [for (final (name, weg) in wege) '$name: $weg'].join(' · '),
    };
  }

  String get veranlagung => [
        s.haushalt.zusammenveranlagung ? 'Zusammenveranlagung' : 'Einzelveranlagung',
        switch (s.haushalt.kinder) {
          0 => 'kein Kind mit Kindergeld',
          1 => '1 Kind mit Kindergeld',
          final kinder => '$kinder Kinder mit Kindergeld',
        },
      ].join(' · ');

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
        _haushalt(
          'Abziehbare außergewöhnliche Belastungen',
          euro(s.abziehbareBelastungen),
          hinweis: 'über der zumutbaren Belastung',
        ),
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
          hinweis: s.haushalt.zusammenveranlagung
              ? 'Splittingtarif bei Zusammenveranlagung'
              : 'Grundtarif je Person',
        ),
        _haushalt(
          'Steuerermäßigung § 35a',
          euro(s.ermaessigung35a),
          hinweis: '${prozent(_p('P_HHQuote'))}, max. ${_kurz(_p('P_HHMax'))} Haushalt + '
              '${_kurz(_p('P_HWMax'))} Handwerker',
        ),
        _haushalt('Festzusetzende Einkommensteuer', euro(s.festzusetzendeSteuer)),
        _haushalt(
          'Solidaritätszuschlag',
          euro(s.solidaritaetszuschlag),
          hinweis: 'Freigrenze, darüber Milderungszone',
        ),
        _haushalt(
          'Kirchensteuer',
          euro(s.kirchensteuer),
          hinweis: 'vereinfacht nach Einkünfteanteil der Mitglieder',
        ),
        _haushalt('Steuer gesamt', euro(s.steuerGesamt), summe: true),
        _haushalt(
          'Bereits gezahlt (Lohnsteuer, Soli, Kirchensteuer)',
          euro(s.bereitsGezahlt),
          hinweis: 'laut Lohnsteuerbescheinigung',
        ),
        _haushalt('Ergebnis Einkommensteuer', euroMitVorzeichen(s.ergebnisEinkommensteuer)),
        _haushalt(
          'Ergebnis Kapitalerträge',
          euroMitVorzeichen(s.ergebnisKapital),
          hinweis: 'einbehalten abzüglich Abgeltungsteuer',
        ),
        _haushalt(
          'Voraussichtliche Erstattung (+) / Nachzahlung (–)',
          euroMitVorzeichen(s.erstattung),
          hinweis: 'grobe Schätzung',
          summe: true,
        ),
        _haushalt(
          'Durchschnittssteuersatz',
          prozent(s.durchschnittssteuersatz, nachkommastellen: 1),
          hinweis: 'Steuer / zu versteuerndes Einkommen',
        ),
      ];

  List<Personenzeile> get persoenlicheAngaben => [
        _jePerson('Status', (p) => p.angaben.status, hinweis: 'Einstellungen › Personen'),
        _jePerson(
          'Regelaltersgrenze im Steuerjahr erreicht',
          (p) => p.angaben.regelaltersrenteAb == null ? '–' : _jaNein(p.regelaltersgrenzeErreicht),
          hinweis: 'Voraussetzung für die Aktivrente',
        ),
        _jePerson(
          'Kirchenmitglied',
          (p) => _jaNein(p.angaben.kirchenmitglied),
          hinweis: 'Einstellungen › Personen',
        ),
        _haushalt(
          'Zusammenveranlagung (Ehe/Lebenspartner)',
          _jaNein(s.haushalt.zusammenveranlagung),
          hinweis: 'Splittingtarif, doppelte Pausch- und Freibeträge',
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
      ];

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

  List<Personenzeile> get kapitalertraege => [
        _haushalt(
          'Kapitalerträge im Jahr',
          euro(s.haushalt.kapitalertraege),
          hinweis: u.kapitalertraegeEigene != null
              ? 'von Hand eingetragen – Einnahmen: ${euro(u.kapitalertraegeAusEinnahmen)}'
              : u.kapitalertraegeAnteilig
                  ? 'aus den Einnahmen „$kategorieKapitalertraege“ – nur der Teil, der '
                      '${u.steuerjahr} anfällt'
                  : 'aus den Einnahmen „$kategorieKapitalertraege“',
        ),
        _haushalt(
          'Sparer-Pauschbetrag',
          euro(s.sparerPauschbetrag),
          hinweis: '${_kurz(_p('P_SparerPB'))} je Person',
        ),
        _haushalt('Steuerpflichtige Kapitalerträge', euro(s.steuerpflichtigeKapitalertraege)),
        _haushalt(
          'Abgeltungsteuer fällig (${prozent(_p('P_Abgelt'))})',
          euro(s.abgeltungsteuer),
          hinweis: 'ohne Soli und Kirchensteuer',
        ),
        _haushalt(
          'Bereits einbehaltene Kapitalertragsteuer',
          euro(s.haushalt.einbehalteneKapitalertragsteuer),
          hinweis: 'laut Jahressteuerbescheinigung der Bank',
        ),
        _haushalt(
          'Ergebnis Kapitalerträge',
          euroMitVorzeichen(s.ergebnisKapital),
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
          summe: true,
        ),
      ];

  List<Personenzeile> get weitereSonderausgaben => [
        _betraege('Gezahlte Kirchensteuer', (p) => p.kirchensteuerGezahlt),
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
        _haushalt(
          'Zumutbare Belastung',
          euro(s.zumutbareBelastung),
          hinweis: 'nach Einkünften, Familienstand, Kindern',
        ),
        _haushalt(
          'Abziehbare außergewöhnliche Belastungen',
          euro(s.abziehbareBelastungen),
          summe: true,
        ),
      ];
}

/// Modul Steuer nach den Figma-Screens „Steuer · …“: Schätzung der
/// Einkommensteuer je Anlage und die Belegsammlung des Steuerjahres.
class SteuerScreen extends ConsumerStatefulWidget {
  const SteuerScreen({super.key});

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

  Future<void> _belegBearbeiten(Steueruebersicht u, [Steuerbeleg? bisher]) async {
    if (bisher?.automatisch ?? false) {
      return _melden(
        'Dieser Beleg stammt aus der Nebenkostenabrechnung und wird dort geändert.',
      );
    }
    final stichtag = ref.read(stichtagProvider);
    final jahr = await showDialog<int>(
      context: context,
      builder: (_) => BelegDialog(
        bisher: bisher,
        namen: u.namen,
        vorgabeDatum: stichtag.year == u.steuerjahr ? stichtag : datum(u.steuerjahr, 12, 31),
      ),
    );
    // Ein Beleg mit Datum in einem anderen Jahr verschwindet aus dieser Liste.
    if (jahr == null || jahr == u.steuerjahr || !mounted) return;
    _melden('Der Beleg zählt für das Steuerjahr $jahr.');
  }

  void _lohnBearbeiten(Steueruebersicht u, {required bool erste}) => showDialog<void>(
        context: context,
        builder: (_) => LohnDialog(
          steuerjahr: u.steuerjahr,
          person: erste ? steuerPerson1 : steuerPerson2,
          name: erste ? u.namen.$1 : u.namen.$2,
          bisher: erste ? u.lohn.$1 : u.lohn.$2,
        ),
      );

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
      titel: 'Rentenanpassungen',
      zusammenfassung: 'neue Monatsrenten ab einem Monat',
      positionTitel: 'Gültig ab',
      leerText: 'Noch keine Rentenanpassung – es gelten die Monatsrenten ab Rentenbeginn.',
      aktionen: [
        ('Anpassung ${u.namen.$1}', () => _anpassungBearbeiten(u, erste: true)),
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
          zusammenveranlagung: u.schaetzung.haushalt.zusammenveranlagung,
          kinder: u.schaetzung.haushalt.kinder,
          kapitalertraegeEigene: u.kapitalertraegeEigene,
          kapitalertraegeAusEinnahmen: u.kapitalertraegeAusEinnahmen,
          kapitalertragsteuer: u.schaetzung.haushalt.einbehalteneKapitalertragsteuer,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final uebersicht = ref.watch(steueruebersichtProvider);
    if (uebersicht.hasError) {
      return Center(
        child: Text('Die Steuerschätzung konnte nicht berechnet werden: ${uebersicht.error}'),
      );
    }
    if (!uebersicht.hasValue) return const Center(child: CircularProgressIndicator());

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _inhalt(uebersicht.requireValue),
      ),
    );
  }

  List<Widget> _inhalt(Steueruebersicht u) {
    final s = u.schaetzung;
    final jahr = u.steuerjahr;
    final zeilen = _Zeilen(u);
    final fehlend = s.belege.fehlendeBelege;
    const abstand = SizedBox(height: Mass.abstand24);

    Widget tabelle(
      String titel,
      String zusammenfassung,
      List<Personenzeile> inhalt, {
      List<(String, VoidCallback)> aktionen = const [],
    }) =>
        Personentabelle(
          titel: titel,
          zusammenfassung: zusammenfassung,
          namen: u.namen,
          zeilen: inhalt,
          aktionen: aktionen,
        );

    final haushaltAendern = [('Haushalt ändern', () => _haushaltBearbeiten(u))];
    List<(String, VoidCallback)> jePerson(void Function(bool erste) oeffnen) => [
          ('${u.namen.$1} ändern', () => oeffnen(true)),
          ('${u.namen.$2} ändern', () => oeffnen(false)),
        ];

    return [
      Modulkuerzel(
        onNeu: () => _belegBearbeiten(u),
        onSuchen: _zurSuche,
        child: Modulkopf(
          titel: 'Steuer $jahr',
          untertitel: _untertitel,
          aktionen: [
            Zeitraumwahl(
              text: '$jahr',
              onZurueck: () => _jahrWaehlen(jahr - 1),
              onWeiter: () => _jahrWaehlen(jahr + 1),
            ),
            FilledButton(
              onPressed: () => _belegBearbeiten(u),
              child: const Text('Beleg erfassen'),
            ),
          ],
        ),
      ),
      abstand,
      Row(
        children: [
          for (final (i, (bezeichnung, wert, zusatz)) in [
            (
              s.erstattung < 0 ? 'Voraussichtliche Nachzahlung' : 'Voraussichtliche Erstattung',
              euroMitVorzeichen(s.erstattung),
              u.hatEinkuenfte ? 'grobe Schätzung' : 'noch ohne Lohn und Renten',
            ),
            (
              'Zu versteuerndes Einkommen',
              euro(s.zuVersteuerndesEinkommen),
              'Durchschnittssteuersatz '
                  '${prozent(s.durchschnittssteuersatz, nachkommastellen: 1)}',
            ),
            ('Steuer gesamt', euro(s.steuerGesamt), 'bereits gezahlt ${euro(s.bereitsGezahlt)}'),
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
            Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
          ],
        ],
      ),
      abstand,
      Hinweisband(
        typ: u.hatEinkuenfte && s.pflichtveranlagung ? StatusTyp.warnung : StatusTyp.info,
        text: !u.hatEinkuenfte
            ? 'Noch keine Angaben für $jahr – Arbeitslohn und Renten in ihren Bereichen eintragen.'
            : s.pflichtveranlagung
                ? 'Pflichtveranlagung: Die Steuererklärung $jahr ist bis zum '
                    '${datumText(s.abgabefrist)} abzugeben.'
                : 'Freiwillige Abgabe: Für die Steuererklärung $jahr ist bis zum '
                    '${datumText(s.abgabefrist)} Zeit.',
        zusatz: u.parameterStand == jahr
            ? 'Parameter Stand $jahr'
            : 'Parameter Stand ${u.parameterStand} – für $jahr prüfen',
      ),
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
              'Status und Kirchensteuer aus Einstellungen › Personen',
              zeilen.persoenlicheAngaben,
            ),
            abstand,
            const _Listenkarte(
              titel: 'Nicht berücksichtigt',
              untertitel: 'Bei Bedarf mit Steuerberatung oder ELSTER prüfen.',
              punkte: _nichtBeruecksichtigt,
            ),
          ],
        _Bereich.arbeitslohn => [
            tabelle(
              'Arbeitslohn – Anlage N',
              'Werte der Lohnsteuerbescheinigung',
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
              'gilt für den Haushalt',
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
    final sichtbar = [
      for (final b in u.belege)
        if ((_person == null || b.person == _person) &&
            (!_ohneNachweis || !b.belegVorhanden) &&
            (suche.isEmpty ||
                '${b.beschreibung} ${b.kategorie} ${b.notiz}'.toLowerCase().contains(suche)))
          b,
    ];

    return [
      Wrap(
        spacing: Mass.abstand8,
        runSpacing: Mass.abstand8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AuswahlChip(
            text: 'Alle',
            ausgewaehlt: _person == null,
            onTap: () => setState(() => _person = null),
          ),
          for (final person in Belegperson.values)
            AuswahlChip(
              text: u.personenname(person),
              ausgewaehlt: person == _person,
              onTap: () => setState(() => _person = person),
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
          ),
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      _Belegtabelle(
        uebersicht: u,
        belege: sichtbar,
        onTap: (beleg) => _belegBearbeiten(u, beleg),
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
          const Expanded(child: _Listenkarte(titel: 'Tipps', punkte: _tipps)),
        ],
      ),
    ];
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Belegzeile“.
class _Belegtabelle extends StatelessWidget {
  const _Belegtabelle({required this.uebersicht, required this.belege, required this.onTap});

  final Steueruebersicht uebersicht;

  /// Die Belege nach Filter und Suche.
  final List<Steuerbeleg> belege;
  final ValueChanged<Steuerbeleg> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final jahr = uebersicht.steuerjahr;
    final gesamt = uebersicht.belege.length;
    final absetzbar = belege.fold<double>(0, (summe, b) => summe + b.absetzbar);

    return Datentabelle(
      rollend: false,
      mindestbreite: 1100,
      leerText: gesamt == 0
          ? 'Noch keine Belege für $jahr – mit „Beleg erfassen“ beginnen.'
          : 'Kein Beleg passt zu Filter und Suche.',
      kopf: Tabellenkopf(
        'Belege $jahr',
        '${belege.length == gesamt ? _anzahlBelege(gesamt) : '${belege.length} von $gesamt Belegen'}'
            ' · absetzbar ${euro(absetzbar)}',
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
          Text(datumText(b.datum), style: normal),
          _Zweizeilen(b.beschreibung, b.notiz, stil: betont),
          _Zweizeilen(
            b.kategorie,
            b.bereich == null ? '⚠ Kategorie prüfen' : b.anlage,
            stil: normal,
          ),
          Text(
            uebersicht.personenname(b.person),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: normal,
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

/// Zelle mit einer Hauptzeile und, falls vorhanden, einer kleinen zweiten.
class _Zweizeilen extends StatelessWidget {
  const _Zweizeilen(this.oben, this.unten, {required this.stil, this.rechts = false});

  final String oben;
  final String unten;
  final TextStyle? stil;
  final bool rechts;

  @override
  Widget build(BuildContext context) {
    final klein =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: rechts ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(oben, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil),
        if (unten.isNotEmpty)
          Text(unten, maxLines: 1, overflow: TextOverflow.ellipsis, style: klein),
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
