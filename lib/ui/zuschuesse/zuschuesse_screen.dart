import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/seed/wohngeldtabellen.dart' show wohngeldtabellenStand;
import '../../domain/zuschuesse/wohngeld.dart';
import '../../domain/zuschuesse/wohngeldstand.dart';
import '../../domain/zuschuesse/zuschuesse.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellungen_anbieter.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/personentabelle.dart';
import '../widgets/planjahrfehler.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/wertetabelle.dart';
import 'zuschuesse_anbieter.dart';
import 'zuschuesse_dialoge.dart';

const _fussnote = 'Orientierung – verbindlich entscheidet die zuständige Stelle. Wohngeld, '
    'Kinderzuschlag und Grundsicherung schließen sich teils gegenseitig aus. Offizielle '
    'Rechner: Wohngeldrechner des Bundesbauministeriums, KiZ-Lotse der Familienkasse.';

enum _Bereich {
  check('Check'),
  wohngeld('Wohngeld'),
  einkommen('Einkommen');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

/// Kurzer Name einer Leistung für die Oberfläche.
String leistungText(Leistung leistung) => switch (leistung) {
      Leistung.bildungTeilhabe => 'Bildung & Teilhabe',
      Leistung.entlastungsbetrag => 'Entlastungsbetrag Alleinerziehende',
      Leistung.heizungstausch => 'Heizungstausch (KfW, BAFA)',
      Leistung.sanierung => 'Steuerbonus Sanierung (§ 35c EStG)',
      Leistung.sozialtarife => 'Sozialtarife',
      _ => leistung.bezeichnung,
    };

/// Status einer Leistung in Worten; „entfällt“, wo sie den Haushalt nicht betrifft.
String zuschussstatusText(Zuschusszeile zeile) =>
    zeile.status == Zuschussstatus.entfaellt && zeile.text == '–' ? 'entfällt' : zeile.text;

/// Farbe des Status; `null` für Leistungen, die entfallen.
StatusTyp? _statusTyp(Zuschussstatus status) => switch (status) {
      Zuschussstatus.anspruch || Zuschussstatus.bezogen => StatusTyp.positiv,
      Zuschussstatus.moeglich => StatusTyp.info,
      Zuschussstatus.nein || Zuschussstatus.automatisch => StatusTyp.neutral,
      Zuschussstatus.entfaellt => null,
    };

String _jaNein(bool wert) => wert ? 'Ja' : 'Nein';

/// Ein Abzug mit Minuszeichen; 0 bleibt ohne.
String _abzug(double betrag) => euro(betrag == 0 ? 0 : -betrag);

/// „1 Kind“, „2 Kinder“.
String _anzahl(int anzahl, String einzahl, String mehrzahl) =>
    '$anzahl ${anzahl == 1 ? einzahl : mehrzahl}';

/// „A“, „A und B“, „A, B und C“.
String _aufzaehlung(List<String> teile) => teile.length < 2
    ? teile.join()
    : '${teile.sublist(0, teile.length - 1).join(', ')} und ${teile.last}';

/// Baut die Texte und Zeilen des Moduls aus der Prüfung.
class _Zeilen {
  const _Zeilen(this.u);

  final Zuschussuebersicht u;

  Zuschusspruefung get p => u.pruefung;

  double _p(String schluessel) => p.parameter.wert(schluessel);

  /// Wo es die Leistung gibt und was für sie gilt.
  String voraussetzung(Leistung leistung) => switch (leistung) {
        Leistung.wohngeld => p.eigenheim
            ? 'Lastenzuschuss für selbst genutztes Eigentum – Wohngeldstelle der Gemeinde'
            : 'Wohngeldstelle der Gemeinde; nicht zusammen mit Grundsicherung oder Bürgergeld',
        Leistung.kindergeld => 'Familienkasse; bis 18 Jahre, in Ausbildung bis 25 Jahre',
        Leistung.kinderzuschlag => 'Familienkasse; Antrag für 6 Monate, keine Rückwirkung',
        Leistung.bildungTeilhabe => 'Schulbedarf, Mittagessen, Ausflüge, Nachhilfe, '
            'Kita-Gebühren – Kommune oder Jobcenter',
        Leistung.riester => '${euroGanz(_p('P_RiesterGrund'))} je Förderberechtigtem und '
            '${euroGanz(_p('P_RiesterKind'))} je Kind; Eigenbeitrag 4 % vom Vorjahresbrutto',
        Leistung.sparzulage => 'VL über den Arbeitgeber: '
            'Fonds ${prozent(_p('P_VLFonds'))} von ${euroGanz(p.fondsHoechstbetrag)}, '
            'Bausparen ${prozent(_p('P_VLBau'))} von ${euroGanz(_p('P_VLMax'))}; '
            'Antrag beim Finanzamt',
        Leistung.wohnungsbaupraemie =>
          '${prozent(_p('P_WoPSatz'))} auf bis zu ${euroGanz(_p('P_WoPMax'))} '
              'eigene Bauspareinzahlung je Person; Antrag über die Bausparkasse',
        Leistung.entlastungsbetrag =>
          'Freibetrag, kein Zuschuss – mindert das zu versteuernde Einkommen',
        Leistung.grundsicherung =>
          'Sozialamt; geht dem Wohngeld vor, Vermögen wird angerechnet',
        Leistung.grundrentenzuschlag =>
          'prüft die Rentenversicherung von sich aus (ab 33 Beitragsjahren)',
        Leistung.rundfunkbeitrag =>
          'Beitragsservice; nicht bei reinem Wohngeld (dort gegebenenfalls Härtefall)',
        Leistung.heizungstausch =>
          'Förderprogramme für Eigentümer; Konditionen ändern sich häufig',
        Leistung.sanierung =>
          '20 % der Kosten über 3 Jahre, höchstens 40.000 €; nicht zusammen mit KfW-Förderung',
        Leistung.sozialtarife =>
          'Sozialticket, Stromspar-Check, Kultur – oft mit Wohngeld- oder KiZ-Bescheid',
      };

  /// Leistungen, die im Monat zusätzlich möglich sind.
  List<Zuschusszeile> get zusaetzliche => [
        for (final z in p.zeilen)
          if (z.zusaetzlich > 0) z,
      ];

  /// Betrag der Sparzulage im Jahr, wenn sie möglich ist, sonst `null`. Sie ist
  /// keine laufende Einnahme und fehlt deshalb unter [zusaetzliche].
  double? get sparzulageImJahr {
    final zeile = p.zeile(Leistung.sparzulage);
    return zeile.status == Zuschussstatus.moeglich ? zeile.jahr : null;
  }

  /// Status des Kinderzuschlags für die Kennzahl.
  String get kinderzuschlagStatus {
    final zeile = p.zeile(Leistung.kinderzuschlag);
    return zeile.status == Zuschussstatus.entfaellt ? 'kein Kind mit Kindergeld' : zeile.text;
  }

  /// Der Hinweis unter den Kennzahlen: was fehlt oder was die Prüfung ergibt.
  (StatusTyp, String) get hinweis {
    if (!p.hatEinkommen) {
      return (
        StatusTyp.warnung,
        'Noch kein Einkommen erfasst – Lohn und Renten im Modul Steuer eintragen.',
      );
    }
    if (p.wohngeld.status == Wohngeldstatus.ohneWohnkosten) {
      return (
        StatusTyp.info,
        'Für das Wohngeld fehlen die Wohnkosten – im Bereich Wohngeld unter '
            '„Wohnung ändern“ eintragen.',
      );
    }
    final moeglich = zusaetzliche;
    final sparzulage = switch (sparzulageImJahr) {
      final betrag? => (
          name: leistungText(Leistung.sparzulage),
          betrag: 'höchstens ${euro(betrag)} im Jahr, meist erst nach der Sperrfrist ausgezahlt.',
        ),
      null => null,
    };
    if (moeglich.isEmpty) {
      return (
        StatusTyp.info,
        sparzulage == null
            ? 'Derzeit ist keine weitere Leistung möglich.'
            : 'Zusätzlich möglich: ${sparzulage.name}, ${sparzulage.betrag}',
      );
    }
    return (
      p.wohngeld.betrag > 0 ? StatusTyp.positiv : StatusTyp.info,
      'Zusätzlich möglich: ${_aufzaehlung([for (final z in moeglich) leistungText(z.leistung)])}'
          ' – zusammen ${euro(p.zusaetzlichMoeglich)} im Monat.'
          '${sparzulage == null ? '' : ' Dazu ${sparzulage.name}: ${sparzulage.betrag}'}',
    );
  }

  Wertezeile _beide(
    String position,
    String Function(Wohngeld wohngeld) wert, {
    String hinweis = '',
    bool summe = false,
  }) =>
      Wertezeile(position, [wert(p.wohngeld), wert(p.szenario)], hinweis: hinweis, summe: summe);

  List<Wertezeile> get wohngeld => [
        _beide(
          'Haushaltsmitglieder',
          (w) => '${w.haushaltsmitglieder}',
          hinweis: 'heute: ${_anzahl(p.eingaben.erwachsene, 'Erwachsener', 'Erwachsene')} und '
              '${_anzahl(p.kinder, 'Kind', 'Kinder')}',
        ),
        _beide(
          'Mietenstufe',
          (w) => w.mietenstufe,
          hinweis: 'des Wohnorts – gilt auch für das Szenario',
        ),
        _beide('Wohnsituation', (w) => w.wohnform, hinweis: 'Eigenheim: Lastenzuschuss'),
        _beide(
          'Miete bzw. Belastung',
          (w) => euro(w.miete),
          hinweis: 'Bruttokaltmiete · Eigenheim: Belastung',
        ),
        _beide(
          'Monatliches Gesamteinkommen (Y)',
          (w) => euro(w.einkommen),
          hinweis: p.szenarioAusRenten
              ? 'Szenario: nur die Renten, ${prozent(_p('P_WoGAbzug'))} Abzug'
              : 'Szenario: eigene Annahme',
        ),
        _beide(
          'Höchstbetrag (Anlage 1 WoGG)',
          (w) => euro(w.hoechstbetrag),
          hinweis: 'nach Haushaltsgröße und Mietenstufe',
        ),
        _beide(
          '+ Klimakomponente',
          (w) => euro(w.klimakomponente),
          hinweis: '§ 12 Abs. 7 WoGG',
        ),
        _beide(
          '+ Entlastung Heizkosten',
          (w) => euro(w.heizkosten),
          hinweis: '§ 12 Abs. 6 WoGG – wird immer addiert',
        ),
        _beide(
          'Zu berücksichtigende Miete (M)',
          (w) => euro(w.m),
          hinweis: 'Miete bis Höchstbetrag und Klima, plus Heizkosten',
        ),
        _beide(
          'Angesetztes Einkommen (Y)',
          (w) => euro(w.y),
          hinweis: 'mindestens der Wert nach Anlage 3 WoGG',
        ),
        _beide(
          'Wohngeld pro Monat',
          (w) => euro(w.betrag),
          hinweis: '${zahlKurz(_p('P_WoGFaktor'))} × (M − (a + b·M + c·Y) · Y), '
              'ab ${euroGanz(_p('P_WoGMin'))}',
          summe: true,
        ),
        _beide(
          'Einkommensgrenze',
          (w) => euro(w.einkommensgrenze),
          hinweis: 'bis dahin gibt es mindestens ${euroGanz(_p('P_WoGMin'))} Wohngeld',
        ),
        _beide(
          'Status',
          (w) => w.status.bezeichnung,
          hinweis: 'Antrag bei der Wohngeldstelle – gilt ab Antragsmonat',
          summe: true,
        ),
      ];

  List<(String, String)> get haushalt => [
        ('Erwachsene im Haushalt', '${p.eingaben.erwachsene}'),
        ('Kinder mit Kindergeld', '${p.kinder} · aus der Steuer'),
        ('Haushaltsmitglieder', '${p.haushaltsmitglieder}'),
        ('Alleinerziehend', _jaNein(p.eingaben.alleinerziehend)),
        ('Schwerbehinderte Haushaltsmitglieder', '${p.eingaben.schwerbehinderte}'),
        ('Gezahlter Unterhalt im Jahr', euro(p.eingaben.unterhalt)),
        ('Freibetrag Grundrentenzeiten im Jahr', euro(p.eingaben.freibetragGrundrente)),
        ('Sonstige Einkünfte ${u.namen.$1} im Jahr', euro(p.eingaben.sonstigeEinkuenfte1)),
        ('Sonstige Einkünfte ${u.namen.$2} im Jahr', euro(p.eingaben.sonstigeEinkuenfte2)),
      ];

  List<(String, String)> get wohnung {
    final herkunft = p.kapitaldienstAusKrediten ? 'aus den Krediten' : 'von Hand';
    return [
      ('Mietenstufe des Wohnorts', p.wohngeld.mietenstufe),
      ('Wohnsituation', p.eingaben.wohnform),
      ('Bruttokaltmiete im Monat', euro(p.eingaben.bruttokaltmiete)),
      ('Heiz- und Warmwasserkosten im Monat', euro(p.eingaben.heizkosten)),
      ('Wohnfläche Eigenheim', '${zahlKurz(p.eingaben.wohnflaeche)} m²'),
      ('Zinsen Baufinanzierung im Monat', '${euro(p.zinsen)} · $herkunft'),
      ('Tilgung Baufinanzierung im Monat', '${euro(p.tilgung)} · $herkunft'),
      ('Grundsteuer im Jahr', euro(p.eingaben.grundsteuer)),
      ('Verwaltungskosten im Monat', euro(p.eingaben.verwaltungskosten)),
      ('Kalte Nebenkosten im Monat', euro(p.eingaben.kalteNebenkosten)),
      ('Pauschale Instandhaltung im Monat', euro(p.pauschale)),
      ('Belastung im Monat (Lastenzuschuss)', euro(p.belastung)),
    ];
  }

  /// Beträge beider Personen und ihre Summe.
  Personenzeile _betraege(
    String position,
    double Function(Wohngeldeinkommen person) wert, {
    String hinweis = '',
    bool summe = false,
    bool abzug = false,
  }) {
    String text(double betrag) => abzug ? _abzug(betrag) : euro(betrag);
    return Personenzeile(
      position,
      person1: text(wert(p.person1)),
      person2: text(wert(p.person2)),
      haushalt: text(p.summe(wert)),
      hinweis: hinweis,
      summe: summe,
    );
  }

  /// Angaben je Person ohne Summe.
  Personenzeile _jePerson(
    String position,
    String Function(Wohngeldeinkommen person) wert, {
    String hinweis = '',
  }) =>
      Personenzeile(position, person1: wert(p.person1), person2: wert(p.person2), hinweis: hinweis);

  List<Personenzeile> get einkommen => [
        _betraege(
          'Bruttoarbeitslohn',
          (e) => e.bruttolohn,
          hinweis: 'einschließlich steuerfreier Aktivrente',
        ),
        _betraege(
          '– Werbungskosten',
          (e) => e.werbungskosten,
          hinweis: 'mindestens der Arbeitnehmer-Pauschbetrag',
          abzug: true,
        ),
        _betraege(
          'Renten brutto',
          (e) => e.renten,
          hinweis: 'volle Rente, nicht nur der Besteuerungsanteil',
        ),
        _betraege(
          '– Werbungskosten Rente',
          (e) => e.werbungskostenRente,
          hinweis: 'Pauschbetrag',
          abzug: true,
        ),
        _betraege(
          'Sonstige Einkünfte',
          (e) => e.sonstige,
          hinweis: 'z. B. erhaltener Unterhalt, Elterngeld',
        ),
        _betraege('Summe', (e) => e.summe, summe: true),
        _jePerson(
          'Steuern vom Einkommen',
          (e) => _jaNein(e.zahltSteuern),
          hinweis: 'je „Ja“ ${prozent(_p('P_WoGAbzug'))} Abzug (§ 16 WoGG)',
        ),
        _jePerson('Kranken- und Pflegeversicherung', (e) => _jaNein(e.zahltKrankenversicherung)),
        _jePerson(
          'Rentenversicherung',
          (e) => _jaNein(e.zahltRentenversicherung),
          hinweis: 'Rentner in der Regel „Nein“',
        ),
        _jePerson('Pauschalabzug', (e) => prozent(e.pauschalabzug)),
        _betraege(
          'Jahreseinkommen',
          (e) => e.jahreseinkommen,
          hinweis: 'Summe abzüglich Pauschalabzug',
        ),
        Personenzeile(
          '– Freibeträge und gezahlter Unterhalt',
          haushalt: _abzug(p.freibetraege),
          hinweis: '§§ 17, 17a, 18 WoGG',
        ),
        Personenzeile(
          'Monatliches Gesamteinkommen (Y)',
          haushalt: euro(p.gesamteinkommen),
          hinweis: 'ein Zwölftel des Jahreseinkommens',
          summe: true,
        ),
      ];

  List<Wertezeile> get hilfsrechnung => [
        Wertezeile(
          'Unterkunftskosten kalt',
          [euro(p.unterkunftskosten)],
          hinweis: 'Miete; beim Eigenheim Zinsen, Grundsteuer und Nebenkosten',
        ),
        Wertezeile(
          'Erwerbseinkommen der Eltern, brutto',
          [euro(p.erwerbseinkommen)],
          hinweis: 'Bruttoarbeitslohn beider Personen, ein Zwölftel',
        ),
        Wertezeile(
          'Nettoeinkommen der Eltern',
          [euro(p.grundlagen.nettoeinkommen)],
          hinweis:
              'aktive Einnahmen zum Stichtag: Gehalt, Nebeneinkommen, Rente und Kapitalerträge',
        ),
        Wertezeile(
          'Elternbedarf',
          [euro(p.elternbedarf)],
          hinweis: 'Regelbedarf und Anteil an den Wohnkosten nach Köpfen',
        ),
        Wertezeile(
          'Kinderzuschlag geschätzt',
          [euro(p.kinderzuschlag)],
          hinweis: 'höchstens ${euroGanz(_p('P_KiZMax'))} je Kind; '
              '${prozent(_p('P_KiZAnr'))} des Einkommens über dem Bedarf zählen',
          summe: true,
        ),
        Wertezeile(
          'Mindesteinkommen erreicht',
          [_jaNein(p.mindesteinkommenErreicht)],
          hinweis: 'Paare ${euroGanz(_p('P_KiZMinPaar'))}, Alleinerziehende '
              '${euroGanz(_p('P_KiZMinAllein'))} brutto im Monat',
        ),
        Wertezeile(
          'Bedarf Grundsicherung im Alter',
          [euro(p.bedarfGrundsicherung)],
          hinweis: 'Regelbedarf, Unterkunft und Heizung',
        ),
        Wertezeile(
          'Renten netto Haushalt',
          [euro(p.grundlagen.rentenNetto)],
          hinweis: 'aus dem Modul Rente, vor Steuern',
        ),
      ];
}

/// Modul Zuschüsse nach den Figma-Screens „Zuschüsse · …“: Check-Liste der
/// Leistungen, Wohngeld für heute und ein Szenario, Einkommen nach WoGG.
class ZuschuesseScreen extends ConsumerStatefulWidget {
  const ZuschuesseScreen({super.key});

  @override
  ConsumerState<ZuschuesseScreen> createState() => _ZuschuesseScreenState();
}

class _ZuschuesseScreenState extends ConsumerState<ZuschuesseScreen> {
  _Bereich _bereich = _Bereich.check;

  void _haushaltBearbeiten(Zuschussuebersicht u) => showDialog<void>(
        context: context,
        builder: (_) => ZuschussHaushaltDialog(eingaben: u.pruefung.eingaben, namen: u.namen),
      );

  void _wohnungBearbeiten(Zuschussuebersicht u) => showDialog<void>(
        context: context,
        builder: (_) => ZuschussWohnungDialog(eingaben: u.pruefung.eingaben),
      );

  void _szenarioBearbeiten(Zuschussuebersicht u) => showDialog<void>(
        context: context,
        builder: (_) => WohngeldSzenarioDialog(
          eingaben: u.pruefung.eingaben,
          einkommenAusRenten: u.pruefung.szenarioEinkommenAusRenten,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final uebersicht = ref.watch(zuschussuebersichtProvider);
    if (uebersicht.error case final PlanjahrUnlesbar fehler) return _planjahrseite(fehler);
    if (uebersicht.hasError) {
      return Center(
        child: Text('Die Zuschüsse konnten nicht geprüft werden: ${uebersicht.error}'),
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

  /// Ohne lesbares Planjahr bleibt nur der Kopf stehen.
  Widget _planjahrseite(PlanjahrUnlesbar fehler) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _kopf(ref.watch(stichtagProvider)),
          const SizedBox(height: Mass.abstand24),
          Planjahrfehler(fehler: fehler),
        ],
      ),
    );
  }

  Widget _kopf(DateTime stichtag) => Modulkopf(
        titel: 'Zuschüsse',
        untertitel: 'Wohngeld, Kinderzuschlag und weitere Leistungen – was für den Haushalt '
            'möglich ist. Stand ${datumText(stichtag)}.',
      );

  List<Widget> _inhalt(Zuschussuebersicht u) {
    final p = u.pruefung;
    final zeilen = _Zeilen(u);
    final (hinweisTyp, hinweisText) = zeilen.hinweis;
    final zusaetzliche = zeilen.zusaetzliche.length;
    const abstand = SizedBox(height: Mass.abstand24);

    return [
      _kopf(u.stichtag),
      abstand,
      // Bricht in einer Karte etwas um, bleiben alle gleich hoch.
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (bezeichnung, wert, zusatz)) in [
              (
                'Zusätzlich möglich im Monat',
                euro(p.zusaetzlichMoeglich),
                zusaetzliche > 0
                    ? '${euro(p.zusaetzlichMoeglich * 12)} im Jahr · '
                        '${_anzahl(zusaetzliche, 'Leistung', 'Leistungen')}'
                    : zeilen.sparzulageImJahr == null
                        ? 'derzeit keine weitere Leistung'
                        : 'Sparzulage nur als Jahresbetrag',
              ),
              (
                p.eigenheim ? 'Lastenzuschuss im Monat' : 'Wohngeld im Monat',
                euro(p.wohngeld.betrag),
                p.wohngeld.status.bezeichnung,
              ),
              (
                'Gesamteinkommen nach WoGG',
                euro(p.gesamteinkommen),
                p.wohngeld.status == Wohngeldstatus.ohneWohnkosten
                    ? 'pro Monat, Haushalt'
                    : 'Wohngeld bis ${euro(p.wohngeld.einkommensgrenze)} im Monat',
              ),
              ('Kinderzuschlag im Monat', euro(p.kinderzuschlag), zeilen.kinderzuschlagStatus),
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
      Hinweisband(
        typ: hinweisTyp,
        text: hinweisText,
        // Der Stand der Wohngeldtabellen nur, wenn die Parameter selbst passen.
        zusatz: parameterZusatz(u.jahr, u.parameter) +
            (u.parameter.ohneStand == 0 ? ' · Wohngeld $wohngeldtabellenStand' : ''),
      ),
      abstand,
      if (_bereich != _Bereich.einkommen && !wohngeldtabellenGelten(u.jahr)) ...[
        Hinweisband(
          typ: StatusTyp.info,
          text: 'Die Wohngeldtabellen der App haben den Stand $wohngeldtabellenStand. Für '
              '${u.jahr} rechnet sie damit weiter – das Wohngeld ist hier nur eine grobe '
              'Orientierung. Genau rechnet der Wohngeldrechner des Bundesbauministeriums.',
        ),
        abstand,
      ],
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
        _Bereich.check => [
            _Checktabelle(zeilen: zeilen),
            const SizedBox(height: Mass.abstand16),
            Text(
              _fussnote,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
        _Bereich.wohngeld => [
            Wertetabelle(
              titel: 'Wohngeld nach § 19 WoGG',
              zusammenfassung: 'heute und nach eigenen Annahmen',
              hinweisbreite: 330,
              // „Monatliches Gesamteinkommen (Y)“ steht damit immer ganz da.
              mindestbreite: 1040,
              spalten: const [
                Wertespalte('Aktuell', breite: 180),
                Wertespalte('Szenario', breite: 180),
              ],
              zeilen: zeilen.wohngeld,
              aktionen: [('Szenario ändern', () => _szenarioBearbeiten(u))],
            ),
            abstand,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Haushalt',
                    zeilen: zeilen.haushalt,
                    umbrechen: true,
                    aktion: TextButton(
                      onPressed: () => _haushaltBearbeiten(u),
                      child: const Text('Haushalt ändern'),
                    ),
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Wohnung',
                    zeilen: zeilen.wohnung,
                    umbrechen: true,
                    aktion: TextButton(
                      onPressed: () => _wohnungBearbeiten(u),
                      child: const Text('Wohnung ändern'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        _Bereich.einkommen => [
            if (u.person2NurImHaushalt) ...[
              Hinweisband(
                typ: StatusTyp.info,
                text: 'Für ${u.namen.$2} sind Lohn oder Renten erfasst. Wohngeld und '
                    'Kinderzuschlag rechnen sie mit, weil dort der Haushalt zählt. Riester, '
                    'Sparzulage und Wohnungsbauprämie rechnen nur mit ${u.namen.$1}.',
              ),
              abstand,
            ],
            Personentabelle(
              titel: 'Einkommen nach Wohngeldgesetz',
              zusammenfassung: 'pro Jahr · aus der Steuerschätzung ${u.jahr}',
              namen: u.namen,
              zeilen: zeilen.einkommen,
              aktionen: [('Haushalt ändern', () => _haushaltBearbeiten(u))],
            ),
            abstand,
            Wertetabelle(
              titel: 'Kinderzuschlag & Grundsicherung',
              zusammenfassung: 'grobe Hilfsrechnung · pro Monat',
              hinweisbreite: 440,
              spalten: const [Wertespalte('Wert', breite: 150)],
              zeilen: zeilen.hilfsrechnung,
            ),
          ],
      },
    ];
  }
}

/// Figma: „Tabelle · Zuschüsse & Leistungen – Check“ – je Leistung Status,
/// Betrag und was davon zusätzlich möglich ist.
class _Checktabelle extends StatelessWidget {
  const _Checktabelle({required this.zeilen});

  final _Zeilen zeilen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final klein = text.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final pruefung = zeilen.p;
    final leistungen = pruefung.zeilen;

    String betrag(Zuschusszeile z, double? wert) =>
        wert == null || z.status == Zuschussstatus.entfaellt ? '–' : euro(wert);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 60,
      mindestbreite: 1000,
      hervorgehoben: (i) => i == leistungen.length,
      kopf: Tabellenkopf(
        'Zuschüsse & Leistungen – Check',
        '${_anzahl(leistungen.length, 'Leistung', 'Leistungen')} · '
            '${zeilen.zusaetzliche.length} zusätzlich möglich',
      ),
      spalten: const [
        Tabellenspalte('Leistung'),
        Tabellenspalte('Status', breite: 270),
        Tabellenspalte('pro Monat', breite: 100, rechts: true),
        Tabellenspalte('pro Jahr', breite: 110, rechts: true),
        Tabellenspalte('Zusätzlich im Monat', breite: 130, rechts: true),
      ],
      // Unter den Leistungen steht die Summe.
      zeilen: leistungen.length + 1,
      zellen: (context, i) {
        if (i == leistungen.length) {
          return [
            Text('Zusätzlich möglich pro Monat', style: betont),
            const SizedBox(),
            const SizedBox(),
            const SizedBox(),
            Text(euro(pruefung.zusaetzlichMoeglich), style: betont),
          ];
        }
        final z = leistungen[i];
        final typ = _statusTyp(z.status);
        return [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                leistungText(z.leistung),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: betont,
              ),
              Text(
                zeilen.voraussetzung(z.leistung),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: klein,
              ),
            ],
          ),
          if (typ == null)
            Text(zuschussstatusText(z), style: sekundaer)
          else
            StatusChip(typ: typ, text: zuschussstatusText(z)),
          Text(betrag(z, z.monat), style: normal),
          Text(betrag(z, z.jahr), style: normal),
          Text(z.zusaetzlich > 0 ? euro(z.zusaetzlich) : '–', style: betont),
        ];
      },
    );
  }
}
