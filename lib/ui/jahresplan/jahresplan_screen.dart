import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/jahresplan/jahresplan.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import 'abrechnung_dialog.dart';
import 'jahresplan_anbieter.dart';

const _monate = ['Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

/// Eine Zeile der Plan- oder Ist-Tabelle.
class _Zeile {
  const _Zeile(
    this.position,
    this.wert,
    this.jahr, {
    this.summe = false,
    this.warnenWenn = _nie,
  });

  final String position;

  /// Monatswert; `null` bleibt leer.
  final double? Function(JahresplanMonat monat) wert;
  final double? jahr;

  /// Zwischenergebnis, fett gesetzt.
  final bool summe;

  /// Werte, die auffallen sollen, erscheinen in der Warnfarbe.
  final bool Function(double wert) warnenWenn;

  static bool _nie(double _) => false;
}

bool _negativ(double wert) => wert < 0;
bool _positiv(double wert) => wert > 0;

/// Modul Jahresplan nach dem gleichnamigen Figma-Screen: Kennzahlen, Plan
/// und Ist je Monat sowie die einmaligen Abrechnungen.
class JahresplanScreen extends ConsumerWidget {
  const JahresplanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(jahresplanProvider);
    final abrechnungen = ref.watch(abrechnungenProvider).value;
    return plan.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (fehler, _) =>
          Center(child: Text('Der Jahresplan konnte nicht berechnet werden: $fehler')),
      data: (plan) => _inhalt(context, plan, abrechnungen ?? const []),
    );
  }

  Widget _inhalt(BuildContext context, Jahresplan plan, List<AbrechnungZeile> abrechnungen) {
    void abrechnungOeffnen([AbrechnungZeile? a]) =>
        showDialog<void>(context: context, builder: (_) => AbrechnungDialog(bisher: a));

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
            child: Modulkopf(
              titel: 'Jahresplan ${plan.jahr}',
              untertitel: 'Monatlicher Cashflow nach Plan, verglichen mit dem Haushaltsbuch · '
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
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                ('Einnahmen im Jahr', euro(einnahmen), 'Plan ${plan.jahr}'),
                ('Ausgaben im Jahr', euro(ausgaben), 'laufend, Verträge, Kredite'),
                ('Saldo im Jahr', euro(saldo), 'Sparquote ${prozent(plan.sparquote, nachkommastellen: 1)}'),
                ('Kontostand am 31.12.', euro(plan.kontostandJahresende), 'nach Plan'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          _Monatstabelle(
            titel: 'Plan',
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
              // Mehr ausgegeben als geplant fällt auf – wie die rote Markierung in der Mappe.
              _Zeile('Abweichung Ausgaben', (m) => m.abweichungAusgaben, plan.abweichungAusgaben,
                  warnenWenn: _positiv),
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          _Abrechnungstabelle(
            abrechnungen: abrechnungen,
            onNeu: abrechnungOeffnen,
            onTap: abrechnungOeffnen,
          ),
        ],
      ),
    );
  }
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
        return [
          Text(
            zeile.position,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (zeile.summe ? text.labelLarge : text.bodyMedium)
                ?.copyWith(color: AppFarben.textPrimaer),
          ),
          for (final monat in plan.monate) zahl(zeile.wert(monat), zeile),
          zahl(zeile.jahr, zeile, fett: true),
        ];
      },
    );
  }
}

/// Einmalige Abrechnungen nach dem Figma-Baustein „Tabelle/Abrechnungszeile“.
class _Abrechnungstabelle extends StatelessWidget {
  const _Abrechnungstabelle({
    required this.abrechnungen,
    required this.onNeu,
    required this.onTap,
  });

  final List<AbrechnungZeile> abrechnungen;
  final VoidCallback onNeu;
  final ValueChanged<AbrechnungZeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 48,
      leerText: 'Noch keine Abrechnungen erfasst.',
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
      zeilen: abrechnungen.length,
      onTap: (i) => onTap(abrechnungen[i]),
      zellen: (context, i) {
        final a = abrechnungen[i];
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
