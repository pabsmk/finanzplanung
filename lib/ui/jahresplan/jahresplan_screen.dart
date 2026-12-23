import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresplan/einmalige_posten.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../../domain/jahresplan/prognose.dart';
import '../../domain/konten/kontensumme.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellung_dialoge.dart' show aufzaehlung;
import '../haushaltsbuch/konten_anbieter.dart';
import '../shell/app_shell.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/ohne_tastenwiederholung.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import 'abrechnung_dialog.dart';
import 'jahresplan_anbieter.dart';
import 'posten_bezahlt_dialog.dart';
import 'prognose_anbieter.dart';

const _monate = [
  'Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
];

/// Eine Zeile der Plan- oder Ist-Tabelle.
class _Zeile {
  const _Zeile(
    this.position,
    this.wert,
    this.jahr, {
    this.summe = false,
    this.warnenWenn = _nie,
    this.erklaerung,
  });

  final String position;

  /// Monatswert; `null` bleibt leer.
  final double? Function(JahresplanMonat monat) wert;
  final double? jahr;

  /// Zwischenergebnis, fett gesetzt.
  final bool summe;

  /// Werte, die auffallen sollen, erscheinen in der Warnfarbe.
  final bool Function(double wert) warnenWenn;

  /// Tooltip am Positionsnamen; `null`: kein Tooltip.
  final String? erklaerung;

  static bool _nie(double _) => false;
}

bool _negativ(double wert) => wert < 0;
bool _positiv(double wert) => wert > 0;

/// Negativ erst, wenn der angezeigte, auf ganze Euro gerundete Wert unter 0
/// liegt – ein „–“ steht nie in Rot.
bool _negativGerundet(double wert) => wert.roundToDouble() < 0;

/// Der Wert eines Anbieters zu den Konten; `null` bei einem Fehler. Beim
/// Neuladen bleibt der alte Wert stehen, bis der neue da ist – der Screen
/// zeigt nur an und schreibt nichts.
T? _wert<T>(AsyncValue<T> wert) => wert.hasError ? null : wert.value;

/// Modul Jahresplan nach dem gleichnamigen Figma-Screen: Kennzahlen, Plan
/// und Ist je Monat sowie die einmaligen Posten. Solange das Planjahr
/// offen ist, zeigt er auf Wunsch die Vorschau auf das Jahr danach.
class JahresplanScreen extends ConsumerStatefulWidget {
  const JahresplanScreen({super.key});

  @override
  ConsumerState<JahresplanScreen> createState() => _JahresplanScreenState();
}

class _JahresplanScreenState extends ConsumerState<JahresplanScreen> {
  /// Das Planjahr, für das die Vorschau gewählt wurde. Rückt das Planjahr
  /// weiter oder zurück, passt es nicht mehr, und der Screen zeigt von selbst
  /// wieder das Planjahr – nie ein Jahr, das es als Ansicht nicht mehr gibt.
  int? _vorschauVon;

  /// Einmalige Posten, die vor dem gezeigten Jahr fällig waren, sind sichtbar.
  bool _fruehereZeigen = false;

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(jahresplanProvider);
    final jahreswahl = ref.watch(vorschauMoeglichProvider) == true;
    final abrechnungen = ref.watch(abrechnungenProvider).value ?? const [];

    Widget laedt() => const Center(child: CircularProgressIndicator());
    Widget fehler(Object fehler, StackTrace _) =>
        Center(child: Text('Der Jahresplan konnte nicht berechnet werden: $fehler'));

    return plan.when(
      loading: laedt,
      error: fehler,
      data: (plan) {
        if (!jahreswahl || _vorschauVon != plan.jahr) {
          return _inhalt(plan, jahreswahl: jahreswahl, abrechnungen: abrechnungen);
        }
        return ref.watch(folgejahrplanProvider).when(
              loading: laedt,
              error: fehler,
              data: (vorschau) => _inhalt(plan,
                  vorschau: vorschau, jahreswahl: true, abrechnungen: abrechnungen),
            );
      },
    );
  }

  Widget _inhalt(
    Jahresplan planjahr, {
    Jahresplan? vorschau,
    required bool jahreswahl,
    required List<AbrechnungZeile> abrechnungen,
  }) {
    void abrechnungOeffnen([AbrechnungZeile? a]) =>
        showDialog<void>(context: context, builder: (_) => AbrechnungDialog(bisher: a));

    final plan = vorschau ?? planjahr;
    final einnahmen = plan.summe((m) => m.einnahmen);
    final ausgaben = plan.summe((m) => m.ausgabenGesamt);
    final saldo = plan.summe((m) => m.saldo);
    final aufEigeneKonten = plan.monate.any((m) => m.aufEigeneKonten != 0);
    final mitAnfangsstand = ref.watch(kontoMitAnfangsstandProvider);

    // Was die Konten zum Planjahr sagen, kommt fertig aus den Anbietern; die
    // Vorschau rechnet nur mit dem Plan.
    final imPlanjahr = vorschau == null;
    final vergleich = imPlanjahr ? _wert(ref.watch(anfangssaldoVergleichProvider)) : null;
    final prognose = imPlanjahr ? _wert(ref.watch(kontostandprognoseProvider)) : null;
    final ueberleitung = imPlanjahr ? _wert(ref.watch(ueberleitungProvider)) : null;
    final summen = imPlanjahr ? _wert(ref.watch(kontenjahrProvider)) : null;
    // Lädt eine Quelle der Summe neu, steht ihr alter Betrag noch im Band;
    // ins Feld des Dialogs kommt er erst wieder, wenn der neue da ist.
    final summeVeraltet = imPlanjahr && kontenLadenNeu(ref);
    final anfangssaldoband = switch (vergleich) {
      final AnfangssaldoWeichtAb v => Hinweisband(
          typ: StatusTyp.info,
          text: _abweichungstext(planjahr, v),
          aktion: 'Summe übernehmen …',
          onAktion: summeVeraltet
              ? null
              : () => showDialog<void>(
                    context: context,
                    builder: (_) => AnfangssaldoDialog(
                      planjahr: planjahr.jahr,
                      bisher: planjahr.anfangssaldo,
                      vorbelegung: v.summe,
                    ),
                  ),
        ),
      FehlendeAnfangsstaende(:final konten) => Hinweisband(
          typ: StatusTyp.info,
          text: 'Für Prognose und Vergleich mit dem Anfangssaldo fehlt noch der Anfangsstand '
              'bei: ${aufzaehlung([for (final k in konten) k.name])}.',
          aktion: 'Konten öffnen',
          onAktion: _kontenOeffnen,
        ),
      _ => null,
    };
    final ueberleitungsband = switch (ueberleitung) {
      final u? when u.zeigen => Hinweisband(
          typ: StatusTyp.info,
          text: _ueberleitungstext(planjahr.jahr, u),
          // Nur die Startdifferenz lässt sich in den Konten nachsehen.
          aktion: u.startdifferenzCent == null ? null : 'Konten öffnen',
          onAktion: u.startdifferenzCent == null ? null : _kontenOeffnen,
        ),
      _ => null,
    };
    final prognosetext = switch (summen) {
      final k? when k.jahr == planjahr.jahr =>
        prognoseerklaerung(
          planjahr.jahr,
          ref.watch(stichtagProvider),
          k.summen,
          nachtrag: _wert<Prognosenachtrag?>(ref.watch(prognosenachtragProvider)),
        ),
      _ => null,
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: abrechnungOeffnen,
            child: vorschau == null
                ? Modulkopf(
                    titel: 'Jahresplan ${plan.jahr}',
                    untertitel:
                        'Monatlicher Cashflow nach Plan, verglichen mit dem Haushaltsbuch · '
                        'Anfangssaldo ${euro(plan.anfangssaldo)}',
                    aktionen: [
                      OutlinedButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) =>
                              AnfangssaldoDialog(planjahr: plan.jahr, bisher: plan.anfangssaldo),
                        ),
                        child: const Text('Anfangssaldo ändern'),
                      ),
                    ],
                  )
                // Die Vorschau beginnt mit dem Kontostand, den der Plan
                // ergibt – ändern lässt er sich nur dort.
                : Modulkopf(
                    titel: 'Jahresplan ${plan.jahr} · Vorschau',
                    untertitel: 'Mit den Beträgen, die dann gelten · Anfangssaldo '
                        '${euro(plan.anfangssaldo)} aus dem Plan ${planjahr.jahr}',
                  ),
          ),
          if (jahreswahl) ...[
            const SizedBox(height: Mass.abstand16),
            Wrap(
              spacing: Mass.abstand8,
              runSpacing: Mass.abstand8,
              children: [
                AuswahlChip(
                  text: '${planjahr.jahr} · Planjahr',
                  ausgewaehlt: vorschau == null,
                  onTap: () => setState(() => _vorschauVon = null),
                ),
                AuswahlChip(
                  text: '${planjahr.jahr + 1} · Vorschau',
                  ausgewaehlt: vorschau != null,
                  onTap: () => setState(() => _vorschauVon = planjahr.jahr),
                ),
              ],
            ),
          ],
          if (vorschau != null) ...[
            const SizedBox(height: Mass.abstand16),
            Hinweisband(
              typ: StatusTyp.info,
              text: _vorschauhinweis(planjahr: planjahr.jahr, abrechnungen: abrechnungen),
            ),
          ],
          if (anfangssaldoband != null) ...[
            const SizedBox(height: Mass.abstand16),
            anfangssaldoband,
          ],
          const SizedBox(height: Mass.abstand24),
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                (
                  'Einnahmen im Jahr',
                  euro(einnahmen),
                  vorschau == null ? 'Plan ${plan.jahr}' : 'Vorschau ${plan.jahr}',
                ),
                ('Ausgaben im Jahr', euro(ausgaben), 'laufend, Verträge, Kredite'),
                (
                  'Saldo im Jahr',
                  euro(saldo),
                  'Sparquote ${prozent(plan.sparquote, nachkommastellen: 1)}',
                ),
                (
                  'Kontostand am 31.12.',
                  euro(plan.kontostandJahresende),
                  vorschau == null ? 'nach Plan' : 'Vorschau',
                ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: switch (prognose) {
                    final p? when i == 3 =>
                      _KarteMitPrognose(bezeichnung: bezeichnung, wert: wert, prognose: p.last),
                    _ => KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz),
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          _Monatstabelle(
            titel: vorschau == null ? 'Plan' : 'Vorschau',
            hinweis: 'Monatswerte in Euro, gerundet',
            plan: plan,
            zeilen: [
              _Zeile('Einnahmen', (m) => m.einnahmen, einnahmen),
              _Zeile('Laufende Ausgaben', (m) => m.laufendeAusgaben,
                  plan.summe((m) => m.laufendeAusgaben)),
              _Zeile('Verträge', (m) => m.vertraege, plan.summe((m) => m.vertraege)),
              _Zeile('Kreditraten', (m) => m.kreditraten, plan.summe((m) => m.kreditraten)),
              _Zeile('Ausgaben gesamt', (m) => m.ausgabenGesamt, ausgaben, summe: true),
              _Zeile(
                'Einmalige Posten',
                (m) => m.abrechnungen,
                plan.summe((m) => m.abrechnungen),
                erklaerung: 'Guthaben mit Plus, Nachzahlungen mit Minus – im Monat ihrer '
                    'Fälligkeit, bezahlte im Monat der Zahlung mit dem tatsächlichen Betrag.',
              ),
              _Zeile('Saldo (frei verfügbar)', (m) => m.saldo, saldo,
                  summe: true, warnenWenn: _negativ),
              if (aufEigeneKonten)
                _Zeile(
                  'Auf eigene Konten',
                  (m) => m.aufEigeneKonten,
                  plan.summe((m) => m.aufEigeneKonten),
                  erklaerung: 'Geplante Ausgaben mit Zielkonto (z. B. Sparrate aufs Tagesgeld). '
                      'Sie zählen im Saldo und in der Sparquote als Ausgabe, bleiben aber auf '
                      'deinen Konten: Der Kontostand sinkt um sie nicht.',
                ),
              _Zeile(
                'Kontostand',
                (m) => m.kontostand,
                plan.kontostandJahresende,
                summe: true,
                warnenWenn: _negativ,
                // Ohne Konten bleibt die Zeile, wie sie immer war.
                erklaerung: aufEigeneKonten || mitAnfangsstand
                    ? 'Summe deiner Konten laut Plan: Anfangssaldo plus Saldo plus Ausgaben auf '
                        'eigene Konten.'
                    : null,
              ),
            ],
          ),
          // Ist-Werte des Folgejahrs zeigen Haushaltsbuch und Budget.
          if (vorschau == null) ...[
            const SizedBox(height: Mass.abstand24),
            _Monatstabelle(
              titel: 'Ist',
              hinweis: 'Haushaltsbuch und Zahlungen auf Verträge und Kredite',
              plan: plan,
              zeilen: [
                _Zeile('Ist-Einnahmen', (m) => m.istEinnahmen, plan.summe((m) => m.istEinnahmen)),
                _Zeile('Ist-Ausgaben', (m) => m.istAusgaben, plan.summe((m) => m.istAusgaben)),
                _Zeile('Ist-Saldo', (m) => m.istSaldo, plan.summe((m) => m.istSaldo),
                    summe: true, warnenWenn: _negativ),
                // Weniger eingenommen als geplant fällt auf.
                _Zeile(
                  'Abweichung Einnahmen',
                  (m) => m.abweichungEinnahmen,
                  plan.abweichungEinnahmen,
                  warnenWenn: _negativGerundet,
                  erklaerung: 'Ist-Einnahmen minus geplante Einnahmen, nur in Monaten mit '
                      'Buchungen (ohne Umbuchungen). Weniger als geplant steht in Rot. '
                      'Jährliche Beträge sind im Plan auf alle Monate verteilt. Ein Guthaben '
                      'vom Versorger zählt im Ist als Einnahme, im Plan unter „Einmalige '
                      'Posten“. '
                      'Der laufende Monat ist erst vollständig, wenn alle Eingänge gebucht '
                      'sind.',
                ),
                // Mehr ausgegeben als geplant fällt auf – wie die rote Markierung in der Mappe.
                _Zeile(
                  'Abweichung Ausgaben',
                  (m) => m.abweichungAusgaben,
                  plan.abweichungAusgaben,
                  warnenWenn: _positiv,
                  erklaerung: 'Ist-Ausgaben minus geplante Ausgaben gesamt, nur in Monaten mit '
                      'Buchungen (ohne Umbuchungen). Mehr als geplant steht in Rot. Eine '
                      'Nachzahlung zählt im Ist als Ausgabe, im Plan unter „Einmalige Posten“ – '
                      'hier steht sie deshalb als Mehrausgabe.',
                ),
                if (prognose != null)
                  _Zeile(
                    'Kontostand (Prognose)',
                    (m) => prognose[m.monat.month - 1],
                    prognose.last,
                    summe: true,
                    warnenWenn: _negativ,
                    erklaerung: prognosetext,
                  ),
              ],
            ),
            if (ueberleitungsband != null) ...[
              const SizedBox(height: Mass.abstand16),
              ueberleitungsband,
            ],
          ],
          const SizedBox(height: Mass.abstand24),
          _Abrechnungstabelle(
            jahr: plan.jahr,
            abrechnungen: abrechnungen,
            // Den Zustand rechnet allein der Anbieter; solange er lädt, bleibt
            // die Spalte „Status“ bei nicht abgehakten Posten leer.
            zustaende: _wert(ref.watch(postenzustaendeProvider)),
            offenAb: _wert<DateTime?>(ref.watch(einmaligOffenAbProvider)),
            fruehereZeigen: _fruehereZeigen,
            onFruehere: () => setState(() => _fruehereZeigen = !_fruehereZeigen),
            onNeu: abrechnungOeffnen,
            onTap: abrechnungOeffnen,
            onAbhaken: (a) => zeigePostenBezahlt(context, ref, a, bezeichnung: a.name),
            onZuruecknehmen: (a) => postenHakenZuruecknehmen(context, ref, a, bezeichnung: a.name),
          ),
        ],
      ),
    );
  }

  void _kontenOeffnen() => ref.read(ausgewaehltesModulProvider.notifier).oeffneKonten();
}

/// Der Satz des Bands, wenn der Anfangssaldo von [planjahr] von der Summe der
/// Konten am Jahresbeginn abweicht, samt den Konten, die erst später beginnen.
String _abweichungstext(Jahresplan planjahr, AnfangssaldoWeichtAb v) {
  final jahr = planjahr.jahr;
  return [
    'Der Anfangssaldo $jahr (${euro(planjahr.anfangssaldo)}) weicht von der Summe deiner '
        'Konten am 01.01.$jahr ab: ${euro(v.summe)} (${summenherkunft(v)}).',
    for (final k in v.beginnenSpaeter) beginntErstText(k),
  ].join(' ');
}

/// Was das Überleitungsband sagt, jede Aussage in einer eigenen Zeile: der
/// Rest bis zum Ende des maßgeblichen Monats, hinzugekommene und geschlossene
/// Konten, zuletzt die Startdifferenz zum 31.12. des Vorjahres von
/// [planjahr]. Ein Rest von 0 bleibt ungenannt.
String _ueberleitungstext(int planjahr, Ueberleitung u) => [
      if ((u.restmonat, u.rest) case (final monat?, final rest?) when u.restCent != 0)
        'Bis Ende ${_monatsname(monat)} weicht die Summe deiner Konten um '
            '${euroMitVorzeichen(rest)} von dem ab, was das Haushaltsbuch erwarten lässt. '
            'Das sind meist Umbuchungen auf oder von Konten, die die App nicht führt (etwa '
            'ein Depot), Umbuchungen ohne Gegenbuchung oder Sparbuchungen ohne Gegenkonto im '
            'Haushaltsbuch. Der Plan kennt diese Bewegungen nicht.',
      for (final k in u.begonnen)
        '${k.name} zählt ab ${datumText(k.am)} mit (${euro(k.anfangsstandCent / 100)}); '
            'die Prognose springt dort.',
      for (final k in u.geschlossenMitStand)
        '${k.name} ist seit ${datumText(k.geschlossenAm)} geschlossen, sein rechnerischer '
            'Stand ist aber ${euro(k.rechnerischCent / 100)}.',
      if (u.startdifferenz case final differenz?)
        'Am ${datumText(DateTime.utc(planjahr - 1, 12, 31))} weichen deine Konten rechnerisch '
            'um ${euro(differenz.abs())} vom Stand laut Bank ab'
            '${_inKlammern([for (final k in u.startdifferenzKonten) k.name])}. Diese '
            'Differenz trägt die Prognose das ganze Jahr mit.',
    ].join('\n');

/// „ (A und B)“ mit führendem Leerzeichen; leer ohne [namen].
String _inKlammern(List<String> namen) => namen.isEmpty ? '' : ' (${aufzaehlung(namen)})';

/// Die Erklärung der Zeile „Kontostand (Prognose)“ im [planjahr] am
/// [stichtag]; [summen] sind die zwölf rechnerischen Summen der Konten an den
/// Monatsenden. `null`, wenn kein vorbeigegangener Monat eine Summe hat.
///
/// Sie nennt den ersten und den letzten vorbeigegangenen Monat mit Summe: In
/// diesen Monaten nimmt die Prognose die Summe der Konten, danach schreibt sie
/// mit dem Plan fort – ist der letzte schon der Dezember, gibt es nichts
/// fortzuschreiben. Beginnt die Summe erst nach dem Januar, weil das erste
/// Konto erst im Planjahr zählt, steht in den Monaten davor der Plan vom
/// Anfangssaldo aus; das sagt ein Satzteil vorneweg. Die Monate mit Summe
/// hängen zusammen: Ein Konto, das einmal zählt, zählt weiter.
///
/// Mit [nachtrag] nennt sie dahinter die überfälligen einmaligen Posten, die
/// im laufenden Monat dazukommen.
@visibleForTesting
String? prognoseerklaerung(
  int planjahr,
  DateTime stichtag,
  List<double?> summen, {
  Prognosenachtrag? nachtrag,
}) {
  final text = _summenerklaerung(planjahr, stichtag, summen);
  if (text == null || nachtrag == null) return text;
  final monat = _monatsname(nachtrag.monat);
  final betrag = euroMitVorzeichen(nachtrag.summe);
  return nachtrag.anzahl == 1
      ? '$text Im $monat zählt außerdem ein überfälliger einmaliger Posten mit ($betrag).'
      : '$text Im $monat zählen außerdem ${nachtrag.anzahl} überfällige einmalige Posten mit '
          '($betrag).';
}

/// Die Erklärung ohne die überfälligen Posten.
String? _summenerklaerung(int planjahr, DateTime stichtag, List<double?> summen) {
  final ist = anzahlIstMonate(planjahr, stichtag);
  final mitSumme = [for (var i = 0; i < ist; i++) if (summen[i] != null) i + 1];
  if (mitSumme.isEmpty) return null;
  final (erster, letzter) = (mitSumme.first, mitSumme.last);
  String name(int monat) => _monatsname(DateTime.utc(planjahr, monat));
  const konten = 'die Summe deiner Konten (rechnerisch, Kreditkarte als Minus)';
  const fortgeschrieben =
      ', danach fortgeschrieben mit dem Plan: Saldo plus Ausgaben auf eigene Konten.';

  if (erster == 1) {
    return letzter == 12
        ? 'Je Monatsende $konten.'
        : 'Bis Ende ${name(letzter)} $konten$fortgeschrieben';
  }
  final summenteil = switch ((erster == letzter, letzter == 12)) {
    (false, false) => 'von ${name(erster)} bis ${name(letzter)} $konten$fortgeschrieben',
    (true, false) => 'Ende ${name(erster)} $konten$fortgeschrieben',
    (false, true) => 'ab ${name(erster)} je Monatsende $konten.',
    (true, true) => 'Ende ${name(erster)} $konten.',
  };
  return 'Bis Ende ${name(erster - 1)} wie der Plan, vom Anfangssaldo aus gerechnet; '
      '$summenteil';
}

/// Der Name des Monats von [monat] ohne Jahr, z. B. „Juni“.
String _monatsname(DateTime monat) => monatLang(monat).split(' ').first;

/// Die Kennzahl „Kontostand am 31.12.“ mit der [prognose] für den Dezember.
/// Der Zusatz „nach Plan · Prognose …“ steht nur, wenn er in eine Zeile der
/// Karte passt; in einem schmalen Fenster steht nur „Prognose …“ – gekürzt
/// sagte er nichts mehr.
class _KarteMitPrognose extends StatelessWidget {
  const _KarteMitPrognose({required this.bezeichnung, required this.wert, required this.prognose});

  final String bezeichnung;
  final String wert;
  final double prognose;

  @override
  Widget build(BuildContext context) {
    final kurz = 'Prognose ${euro(prognose)}';
    final lang = 'nach Plan · $kurz';
    return LayoutBuilder(builder: (context, grenzen) {
      // Schrift und Innenabstand wie im Zusatz der KpiKarte.
      final maler = TextPainter(
        text: TextSpan(text: lang, style: Theme.of(context).textTheme.bodySmall),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: grenzen.maxWidth - 2 * Mass.abstand20);
      final passt = !maler.didExceedMaxLines;
      maler.dispose();
      return KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: passt ? lang : kurz);
    });
  }
}

/// Satz über der Vorschau auf das Jahr nach [planjahr]; dazu der Hinweis,
/// wenn für dieses Jahr noch kein einmaliger Posten geplant ist – vor der
/// Übernahme aus dem Vorjahr fehlen sie sonst unbemerkt. Geplant heißt: in
/// diesem Jahr fällig und im Plan berücksichtigt. Ein Posten des alten
/// Jahres, der erst im neuen bezahlt wurde, steht zwar in der Vorschau,
/// ersetzt die Übernahme aber so wenig wie einer mit „Im Plan: Nein“.
String _vorschauhinweis({required int planjahr, required List<AbrechnungZeile> abrechnungen}) {
  final jahr = planjahr + 1;
  final keine = !abrechnungen.any((a) => a.beruecksichtigen && a.faelligAm?.year == jahr);
  return 'Vorschau auf $jahr – beginnt mit dem geplanten Kontostand zum '
      '${datumText(DateTime.utc(planjahr, 12, 31))} und rechnet mit den Beträgen, die dann '
      'gelten – auch mit schon erfassten Betragsänderungen; einmalige Posten zählen im Monat '
      'ihrer Fälligkeit, bezahlte im Monat der Zahlung. Ist-Werte für $jahr zeigen '
      'Haushaltsbuch und Budget.'
      '${keine ? ' Für $jahr ist noch kein einmaliger Posten geplant.' : ''}';
}

/// Tabelle mit einer Spalte je Monat nach dem Figma-Baustein
/// „Tabelle/Monatszeile“.
class _Monatstabelle extends StatelessWidget {
  const _Monatstabelle({
    required this.titel,
    required this.hinweis,
    required this.plan,
    required this.zeilen,
  });

  final String titel;
  final String hinweis;
  final Jahresplan plan;
  final List<_Zeile> zeilen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    Widget zahl(double? wert, _Zeile zeile, {bool fett = false}) {
      if (wert == null) return const SizedBox.shrink();
      final stil = (fett || zeile.summe) ? text.labelLarge : text.bodyMedium;
      return Text(
        betragGanz(wert),
        style: stil?.copyWith(
          color: zeile.warnenWenn(wert) ? AppFarben.statusKritisch : AppFarben.textPrimaer,
        ),
      );
    }

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 40,
      kopfhoehe: 40,
      spaltenabstand: Mass.abstand8,
      kopf: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
        child: Row(
          children: [
            Expanded(
              child: Text(titel, style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
            ),
            Text(hinweis, style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer)),
          ],
        ),
      ),
      spalten: [
        const Tabellenspalte('Position'),
        for (final monat in _monate) Tabellenspalte(monat, breite: 58, rechts: true),
        const Tabellenspalte('Jahr', breite: 88, rechts: true),
      ],
      zeilen: zeilen.length,
      zellen: (context, i) {
        final zeile = zeilen[i];
        final name = Text(
          zeile.position,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (zeile.summe ? text.labelLarge : text.bodyMedium)
              ?.copyWith(color: AppFarben.textPrimaer),
        );
        return [
          switch (zeile.erklaerung) {
            // Am Namen, nicht an den Zahlen; der lange Satz bricht schmal um.
            final erklaerung? => Tooltip(
                message: erklaerung,
                constraints: const BoxConstraints(maxWidth: 320),
                child: name,
              ),
            null => name,
          },
          for (final monat in plan.monate) zahl(zeile.wert(monat), zeile),
          zahl(zeile.jahr, zeile, fett: true),
        ];
      },
    );
  }
}

/// Einmalige Posten nach dem Figma-Baustein „Tabelle/Zeile einmaliger
/// Posten“: Plan, Ist, Abweichung und Status je Posten, rechts das Häkchen.
/// Posten, die vor dem gezeigten Jahr fällig waren, blendet sie aus, bis du
/// sie zurückholst – die Liste wächst mit jedem Jahr; der Knopf nennt dann,
/// wie viele davon überfällig sind. Ohne Fälligkeit bleibt ein Posten immer
/// sichtbar.
class _Abrechnungstabelle extends StatelessWidget {
  const _Abrechnungstabelle({
    required this.jahr,
    required this.abrechnungen,
    required this.zustaende,
    required this.offenAb,
    required this.fruehereZeigen,
    required this.onFruehere,
    required this.onNeu,
    required this.onTap,
    required this.onAbhaken,
    required this.onZuruecknehmen,
  });

  /// Das gezeigte Jahr; früher ist, was vor seinem 01.01. fällig war.
  final int jahr;
  final List<AbrechnungZeile> abrechnungen;

  /// Der Zustand je Nummer eines Postens; `null`, solange er lädt.
  final Map<int, Postenzustand>? zustaende;

  /// Der Tag, an dem die App das Abhaken zum ersten Mal kannte – für den
  /// Tooltip „Vergangen“; `null`, wenn er fehlt.
  final DateTime? offenAb;
  final bool fruehereZeigen;
  final VoidCallback onFruehere;
  final VoidCallback onNeu;
  final ValueChanged<AbrechnungZeile> onTap;
  final ValueChanged<AbrechnungZeile> onAbhaken;
  final ValueChanged<AbrechnungZeile> onZuruecknehmen;

  /// Nicht abgehakt, im Plan berücksichtigt und überfällig: Chip „Überfällig“.
  bool _ueberfaellig(AbrechnungZeile a) =>
      a.bezahltAm == null &&
      a.beruecksichtigen &&
      zustaende?[a.id] == Postenzustand.ueberfaellig;

  /// Chip der Spalte „Status“ samt Tooltip; `null` lässt die Zelle leer.
  ({StatusTyp typ, String text, String? tooltip})? _status(AbrechnungZeile a) {
    if (a.bezahltAm case final bezahltAm?) {
      final wieGeplant = postenHakenMitBetrag(a) ? '' : ' – Betrag wie geplant';
      return (
        typ: StatusTyp.positiv,
        text: 'Bezahlt',
        tooltip: 'Bezahlt am ${datumText(bezahltAm)}$wieGeplant',
      );
    }
    // „Im Plan: Nein“ steht schon daneben; ein Chip sagte nichts dazu.
    if (!a.beruecksichtigen) return null;
    return switch (zustaende?[a.id]) {
      Postenzustand.frueher => (
          typ: StatusTyp.neutral,
          text: 'Vergangen',
          tooltip: 'Fällig vor dem Update'
              '${offenAb == null ? '' : ' am ${datumText(offenAb!)}'} – gilt ohne Haken als '
              'erledigt',
        ),
      Postenzustand.ueberfaellig => (
          typ: StatusTyp.kritisch,
          text: 'Überfällig',
          tooltip: 'Fällig seit ${datumText(a.faelligAm!)} und noch nicht abgehakt',
        ),
      Postenzustand.offen => (typ: StatusTyp.info, text: 'Offen', tooltip: null),
      Postenzustand.bezahlt || null => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final grenze = DateTime.utc(jahr);
    bool frueher(AbrechnungZeile a) => a.faelligAm?.isBefore(grenze) ?? false;
    final fruehere = [for (final a in abrechnungen) if (frueher(a)) a];
    final anzahlUeberfaellig = fruehere.where(_ueberfaellig).length;
    final zeilen =
        fruehereZeigen ? abrechnungen : [for (final a in abrechnungen) if (!frueher(a)) a];

    Widget strich(TextStyle? stil) =>
        Text('–', style: stil?.copyWith(color: AppFarben.textTertiaer));

    // Datum, Beträge und Chips stehen immer ganz da: Reicht die Spalte bei
    // großer Schrift nicht, werden sie kleiner, statt umzubrechen oder mit
    // „…“ zu enden.
    Widget ganz(Widget inhalt, {bool rechts = false}) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: rechts ? Alignment.centerRight : Alignment.centerLeft,
          child: inhalt,
        );

    return Datentabelle(
      rollend: false,
      // Name und Quelle stehen untereinander; die Zeile wächst mit der
      // Schrift, damit beide hineinpassen.
      zeilenhoehe: math.max(48, MediaQuery.textScalerOf(context).scale(48)),
      leerText: abrechnungen.isEmpty
          ? 'Noch keine einmaligen Posten erfasst.'
          : 'Keine einmaligen Posten ab $jahr – frühere sind ausgeblendet.',
      kopf: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Einmalige Posten',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                  const SizedBox(height: Mass.abstand4),
                  Text(
                    'Guthaben und Nachzahlungen zählen im Plan im Monat ihrer Fälligkeit, '
                    'bezahlte im Monat der Zahlung mit dem tatsächlichen Betrag.',
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Mass.abstand16),
            if (fruehere.isNotEmpty) ...[
              TextButton(
                onPressed: onFruehere,
                child: Text(switch ((fruehereZeigen, anzahlUeberfaellig)) {
                  (true, _) => 'Frühere ausblenden',
                  (false, 0) => 'Frühere anzeigen (${fruehere.length})',
                  (false, final m) =>
                    'Frühere anzeigen (${fruehere.length}, davon $m überfällig)',
                }),
              ),
              const SizedBox(width: Mass.abstand8),
            ],
            OutlinedButton.icon(
              onPressed: onNeu,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Neuer einmaliger Posten'),
            ),
          ],
        ),
      ),
      spalten: const [
        Tabellenspalte('Einmaliger Posten'),
        Tabellenspalte('Fällig am', breite: 92),
        Tabellenspalte('Plan', breite: 100, rechts: true),
        Tabellenspalte('Ist', breite: 100, rechts: true),
        Tabellenspalte('Abweichung', breite: 100, rechts: true),
        Tabellenspalte('Status', breite: 110),
        Tabellenspalte('Im Plan', breite: 64),
        Tabellenspalte('', breite: 40),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i]),
      zellen: (context, i) {
        final a = zeilen[i];
        final faelligAm = a.faelligAm;
        // Nur ein abgehakter Posten hat ein Ist und eine Abweichung.
        final unterschied =
            postenunterschied(betrag: a.betrag, bezahltAm: a.bezahltAm, istBetrag: a.istBetrag);
        final status = _status(a);
        final chip = status == null ? null : StatusChip(typ: status.typ, text: status.text);
        final normal = text.bodyMedium;
        return [
          if (a.quelle.trim().isEmpty)
            Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont)
          else
            Zweizeilig(a.name, a.quelle),
          ganz(Text(
            faelligAm == null ? '–' : datumText(faelligAm),
            style: normal?.copyWith(color: AppFarben.textPrimaer),
          )),
          ganz(rechts: true, Text(euroMitVorzeichen(a.betrag), style: betont)),
          if (unterschied == null)
            strich(text.labelLarge)
          else
            ganz(
              rechts: true,
              Text(
                euroMitVorzeichen(wirksamerBetrag(
                  betrag: a.betrag,
                  bezahltAm: a.bezahltAm,
                  istBetrag: a.istBetrag,
                )),
                style: betont,
              ),
            ),
          if (unterschied == null || !postenHakenMitBetrag(a))
            strich(normal)
          else
            // Weniger Geld als geplant fällt auf.
            ganz(
              rechts: true,
              Text(
                euroMitVorzeichen(unterschied),
                style: normal?.copyWith(
                  color: unterschied < 0 ? AppFarben.statusKritisch : AppFarben.textPrimaer,
                ),
              ),
            ),
          switch ((chip, status?.tooltip)) {
            (final c?, final tooltip?) => ganz(Tooltip(message: tooltip, child: c)),
            (final c?, null) => ganz(c),
            (null, _) => const SizedBox.shrink(),
          },
          ganz(StatusChip(
            typ: a.beruecksichtigen ? StatusTyp.positiv : StatusTyp.neutral,
            text: a.beruecksichtigen ? 'Ja' : 'Nein',
          )),
          if (a.bezahltAm == null)
            OhneTastenwiederholung(
              child: IconButton(
                tooltip: 'Abhaken',
                iconSize: 20,
                color: AppFarben.textSekundaer,
                icon: const Icon(Icons.check_circle_outline),
                onPressed: () => onAbhaken(a),
              ),
            )
          else
            OhneTastenwiederholung(
              child: IconButton(
                tooltip: 'Zurücknehmen',
                iconSize: 20,
                color: AppFarben.textSekundaer,
                icon: const Icon(Icons.undo),
                onPressed: () => onZuruecknehmen(a),
              ),
            ),
        ];
      },
    );
  }
}
