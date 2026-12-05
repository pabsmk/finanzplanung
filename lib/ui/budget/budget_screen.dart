import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../domain/budget/budget.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellung_dialoge.dart';
import '../widgets/datentabelle.dart';
import '../widgets/fortschrittsbalken.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/zeitraumwahl.dart';
import 'budget_anbieter.dart';

const _monate = ['Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

/// Farbe und Text des Status-Chips einer Budgetzeile.
(StatusTyp, String) _status(Budgetstatus status) => switch (status) {
      Budgetstatus.keinBudget => (StatusTyp.neutral, 'Kein Budget'),
      Budgetstatus.imRahmen => (StatusTyp.positiv, 'Im Rahmen'),
      Budgetstatus.knapp => (StatusTyp.warnung, 'Knapp'),
      Budgetstatus.ueberschritten => (StatusTyp.kritisch, 'Überschritten'),
    };

/// Modul Budget nach dem gleichnamigen Figma-Screen: Monatsbudget je
/// Kategorie gegen die Ist-Ausgaben, dazu die Ist-Ausgaben des Jahres.
class BudgetScreen extends ConsumerStatefulWidget {
  const BudgetScreen({super.key});

  @override
  ConsumerState<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends ConsumerState<BudgetScreen> {
  /// Erster Tag des ausgewerteten Monats.
  late DateTime _monat = monatsanfang(ref.read(stichtagProvider));

  Future<void> _aendern(Budgetzeile zeile) async {
    final neu = await showDialog<double>(
      context: context,
      builder: (_) => ZahlDialog(
        titel: 'Budget für ${zeile.kategorie}',
        erklaerung: 'Laut Plan fallen im Monat ${euro(zeile.plan)} an. 0 bedeutet: kein Budget.',
        bezeichnung: 'Monatsbudget',
        bisher: zeile.budget,
        min: 0,
        max: 1000000,
        einheit: '€',
        ganzzahl: false,
      ),
    );
    if (neu == null) return;
    await ref.read(budgetRepositoryProvider).setze(zeile.kategorie, neu);
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(budgetvergleichProvider(_monat)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Das Budget konnte nicht berechnet werden: $fehler')),
          data: (vergleich) => _inhalt(vergleich, ref.watch(istJahresmatrixProvider).value),
        );
  }

  Widget _inhalt(Budgetvergleich vergleich, IstJahresmatrix? matrix) {
    final summe = vergleich.summe;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Modulkopf(
            titel: 'Budget',
            untertitel: 'Monatsbudget je Kategorie im Vergleich mit Haushaltsbuch und Zahlungen',
          ),
          const SizedBox(height: Mass.abstand24),
          Row(
            children: [
              for (final (i, (bezeichnung, wert, zusatz)) in [
                ('Budget', euro(summe.budget), monatLang(_monat)),
                (
                  'Ist-Ausgaben',
                  euro(summe.ist),
                  vergleich.hatBudget
                      ? '${prozent(summe.ausgeschoepft)} des Budgets'
                      : 'kein Budget festgelegt',
                ),
                ('Rest', euro(summe.rest), summe.rest < 0 ? 'überzogen' : 'noch verfügbar'),
                (
                  'Über Budget',
                  '${vergleich.ueberBudget}',
                  'von ${vergleich.zeilen.length} Kategorien',
                ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Mass.abstand16),
                Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
              ],
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          Align(
            alignment: Alignment.centerLeft,
            child: Zeitraumwahl(
              text: monatLang(_monat),
              onZurueck: () => setState(() => _monat = edate(_monat, -1)),
              onWeiter: () => setState(() => _monat = edate(_monat, 1)),
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          _Vergleichstabelle(vergleich: vergleich, onTap: _aendern),
          if (matrix != null) ...[
            const SizedBox(height: Mass.abstand24),
            _Jahrestabelle(
              matrix: matrix,
              budgets: {for (final z in vergleich.zeilen) z.kategorie: z.budget},
            ),
          ],
        ],
      ),
    );
  }
}

/// Soll/Ist-Tabelle nach dem Figma-Baustein „Tabelle/Budgetzeile“.
class _Vergleichstabelle extends StatelessWidget {
  const _Vergleichstabelle({required this.vergleich, required this.onTap});

  final Budgetvergleich vergleich;
  final ValueChanged<Budgetzeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = vergleich.zeilen;

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 48,
      mindestbreite: 1000,
      spalten: const [
        Tabellenspalte('Kategorie'),
        Tabellenspalte('Plan (Ø)', breite: 110, rechts: true),
        Tabellenspalte('Budget', breite: 110, rechts: true),
        Tabellenspalte('Ist', breite: 110, rechts: true),
        Tabellenspalte('Rest', breite: 110, rechts: true),
        Tabellenspalte('Ausgeschöpft', breite: 190),
        Tabellenspalte('Status', breite: 130),
        Tabellenspalte('', breite: 20),
      ],
      // Unter den Kategorien steht die Summenzeile.
      zeilen: zeilen.length + 1,
      onTap: (i) {
        if (i < zeilen.length) onTap(zeilen[i]);
      },
      zellen: (context, i) {
        final istSumme = i == zeilen.length;
        final z = istSumme ? vergleich.summe : zeilen[i];
        final status = istSumme
            ? (vergleich.hatBudget ? vergleich.summenstatus : Budgetstatus.keinBudget)
            : z.status;
        final (typ, statustext) = _status(status);
        final ohneBudget = z.budget == 0;
        final zahl = istSumme ? betont : primaer;
        return [
          Text(z.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
          Text(euro(z.plan), style: istSumme ? betont : sekundaer),
          Text(ohneBudget ? '–' : euro(z.budget), style: betont),
          Text(euro(z.ist), style: zahl),
          Text(
            ohneBudget ? '–' : euro(z.rest),
            style: zahl?.copyWith(
              color: !ohneBudget && z.rest < 0 ? AppFarben.statusKritisch : AppFarben.textPrimaer,
            ),
          ),
          if (ohneBudget)
            const SizedBox.shrink()
          else
            Row(
              children: [
                Expanded(child: Fortschrittsbalken(anteil: z.ausgeschoepft, farbe: typ.farbe)),
                const SizedBox(width: Mass.abstand8),
                SizedBox(
                  width: 44,
                  child: Text(
                    prozent(z.ausgeschoepft),
                    textAlign: TextAlign.right,
                    style: sekundaer,
                  ),
                ),
              ],
            ),
          StatusChip(typ: typ, text: statustext),
          if (istSumme)
            const SizedBox.shrink()
          else
            const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}

/// Ist-Ausgaben je Kategorie und Monat; Monate über dem Budget in Rot.
class _Jahrestabelle extends StatelessWidget {
  const _Jahrestabelle({required this.matrix, required this.budgets});

  final IstJahresmatrix matrix;

  /// Monatsbudget je Kategorie; 0 oder fehlend: keines.
  final Map<String, double> budgets;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final zeilen = [...matrix.zeilen, matrix.summe];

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
              child: Text(
                'Ist-Ausgaben je Kategorie und Monat ${matrix.jahr}',
                style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
              ),
            ),
            Text(
              'Euro, gerundet · Ø über Monate mit Buchungen',
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
        ),
      ),
      spalten: [
        const Tabellenspalte('Kategorie'),
        for (final monat in _monate) Tabellenspalte(monat, breite: 54, rechts: true),
        const Tabellenspalte('Summe', breite: 80, rechts: true),
        const Tabellenspalte('Ø', breite: 60, rechts: true),
      ],
      zeilen: zeilen.length,
      zellen: (context, i) {
        final z = zeilen[i];
        final istSumme = i == zeilen.length - 1;
        final budget = budgets[z.kategorie] ?? 0;
        final normal = (istSumme ? text.labelLarge : text.bodyMedium)
            ?.copyWith(color: AppFarben.textPrimaer);
        final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
        return [
          Text(z.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
          for (final wert in z.monate)
            Text(
              betragGanz(wert),
              style: !istSumme && budget > 0 && wert > budget
                  ? normal?.copyWith(color: AppFarben.statusKritisch)
                  : normal,
            ),
          Text(betragGanz(z.summe), style: betont),
          Text(betragGanz(z.durchschnitt), style: betont),
        ];
      },
    );
  }
}
