import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import 'abrechnung_dialog.dart';
import 'jahresplan_anbieter.dart';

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

/// Modul Jahresplan nach dem gleichnamigen Figma-Screen: Kennzahlen, Plan
/// und Ist je Monat sowie die einmaligen Abrechnungen. Solange das Planjahr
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

  /// Abrechnungen, die vor dem gezeigten Jahr fällig waren, sind sichtbar.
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
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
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
              _Zeile('Abrechnungen', (m) => m.abrechnungen, plan.summe((m) => m.abrechnungen)),
              _Zeile('Saldo (frei verfügbar)', (m) => m.saldo, saldo,
                  summe: true, warnenWenn: _negativ),
              _Zeile('Kontostand', (m) => m.kontostand, plan.kontostandJahresende,
                  summe: true, warnenWenn: _negativ),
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
                      'vom Versorger zählt im Ist als Einnahme, im Plan unter „Abrechnungen“. '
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
                      'Buchungen (ohne Umbuchungen). Mehr als geplant steht in Rot.',
                ),
              ],
            ),
          ],
          const SizedBox(height: Mass.abstand24),
          _Abrechnungstabelle(
            jahr: plan.jahr,
            abrechnungen: abrechnungen,
            fruehereZeigen: _fruehereZeigen,
            onFruehere: () => setState(() => _fruehereZeigen = !_fruehereZeigen),
            onNeu: abrechnungOeffnen,
            onTap: abrechnungOeffnen,
          ),
        ],
      ),
    );
  }
}

/// Satz über der Vorschau auf das Jahr nach [planjahr]; dazu der Hinweis,
/// wenn dort noch keine Abrechnung im Plan steht – vor der Übernahme aus dem
/// Vorjahr fehlen sie sonst unbemerkt.
String _vorschauhinweis({required int planjahr, required List<AbrechnungZeile> abrechnungen}) {
  final jahr = planjahr + 1;
  final keine = !abrechnungen.any((a) => a.beruecksichtigen && a.faelligAm?.year == jahr);
  return 'Vorschau auf $jahr – beginnt mit dem geplanten Kontostand zum '
      '${datumText(DateTime.utc(planjahr, 12, 31))} und rechnet mit den Beträgen, die dann '
      'gelten – auch mit schon erfassten Betragsänderungen; Abrechnungen zählen im Monat '
      'ihrer Fälligkeit. Ist-Werte für $jahr zeigen Haushaltsbuch und Budget.'
      '${keine ? ' Für $jahr steht noch keine Abrechnung im Plan.' : ''}';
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

/// Einmalige Abrechnungen nach dem Figma-Baustein „Tabelle/Abrechnungszeile“.
/// Abrechnungen, die vor dem gezeigten Jahr fällig waren, blendet sie aus,
/// bis du sie zurückholst – die Liste wächst mit jedem Jahr. Ohne Fälligkeit
/// bleibt eine Abrechnung immer sichtbar.
class _Abrechnungstabelle extends StatelessWidget {
  const _Abrechnungstabelle({
    required this.jahr,
    required this.abrechnungen,
    required this.fruehereZeigen,
    required this.onFruehere,
    required this.onNeu,
    required this.onTap,
  });

  /// Das gezeigte Jahr; früher ist, was vor seinem 01.01. fällig war.
  final int jahr;
  final List<AbrechnungZeile> abrechnungen;
  final bool fruehereZeigen;
  final VoidCallback onFruehere;
  final VoidCallback onNeu;
  final ValueChanged<AbrechnungZeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final grenze = DateTime.utc(jahr);
    bool frueher(AbrechnungZeile a) => a.faelligAm?.isBefore(grenze) ?? false;
    final anzahlFruehere = abrechnungen.where(frueher).length;
    final zeilen =
        fruehereZeigen ? abrechnungen : [for (final a in abrechnungen) if (!frueher(a)) a];

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 48,
      leerText: abrechnungen.isEmpty
          ? 'Noch keine Abrechnungen erfasst.'
          : 'Keine Abrechnungen ab $jahr – frühere sind ausgeblendet.',
      kopf: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Einmalige Abrechnungen',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                  const SizedBox(height: Mass.abstand4),
                  Text(
                    'Guthaben und Nachzahlungen zählen im Monat ihrer Fälligkeit im Plan.',
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Mass.abstand16),
            if (anzahlFruehere > 0) ...[
              TextButton(
                onPressed: onFruehere,
                child: Text(
                  fruehereZeigen ? 'Frühere ausblenden' : 'Frühere anzeigen ($anzahlFruehere)',
                ),
              ),
              const SizedBox(width: Mass.abstand8),
            ],
            OutlinedButton.icon(
              onPressed: onNeu,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Neue Abrechnung'),
            ),
          ],
        ),
      ),
      spalten: const [
        Tabellenspalte('Abrechnung'),
        Tabellenspalte('Fällig am', breite: 100),
        Tabellenspalte('Betrag', breite: 120, rechts: true),
        Tabellenspalte('Quelle', breite: 300),
        Tabellenspalte('Im Plan', breite: 110),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i]),
      zellen: (context, i) {
        final a = zeilen[i];
        final faelligAm = a.faelligAm;
        return [
          Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
          Text(
            faelligAm == null ? '–' : datumText(faelligAm),
            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          Text(euroMitVorzeichen(a.betrag), style: betont),
          Text(
            a.quelle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
          ),
          StatusChip(
            typ: a.beruecksichtigen ? StatusTyp.positiv : StatusTyp.neutral,
            text: a.beruecksichtigen ? 'Ja' : 'Nein',
          ),
        ];
      },
    );
  }
}
