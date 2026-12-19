import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../domain/budget/budget.dart';
import '../../domain/verlauf/verlauf.dart';
import '../design/tokens.dart';
import '../haushaltsbuch/gegenbuchung_anbieter.dart';
import '../haushaltsbuch/gegenbuchungstexte.dart';
import '../haushaltsbuch/uebertraege_dialog.dart';
import '../widgets/datentabelle.dart';
import '../widgets/fortschrittsbalken.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import '../widgets/zeitraumwahl.dart';
import '../widgets/zweizeilig.dart';
import 'budget_anbieter.dart';
import 'budget_dialog.dart';
import 'budgettexte.dart';

const _monate = ['Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

/// Farbe und Text des Status-Chips einer Budgetzeile.
(StatusTyp, String) _status(Budgetstatus status) => switch (status) {
      Budgetstatus.keinBudget => (StatusTyp.neutral, 'Kein Budget'),
      Budgetstatus.imRahmen => (StatusTyp.positiv, 'Im Rahmen'),
      Budgetstatus.knapp => (StatusTyp.warnung, 'Knapp'),
      Budgetstatus.ueberschritten => (StatusTyp.kritisch, 'Überschritten'),
    };

/// Erklärt unter der Tabelle „Budget und Ist“, was das Ist zählt und warum der
/// Jahresabschluss höhere Ausgaben zeigen kann.
const _istSatz = 'Das Ist zählt Ausgaben aus dem Haushaltsbuch (Erstattungen mindern sie, '
    'Umbuchungen zählen nicht) und Zahlungen auf Verträge und Kredite – ohne Sondertilgungen '
    'und ohne Zahlungen auf Verträge, die es nicht mehr gibt. Die Ausgaben im '
    'Jahresabschluss zählen alle Zahlungen und können darum höher sein.';

/// Modul Budget nach dem gleichnamigen Figma-Screen: Monatsbudget je
/// Kategorie gegen die Ist-Ausgaben, dazu die Ist-Ausgaben des Jahres. Der
/// Chip „Ganzes Jahr“ zeigt Budget und Ist seit Januar je Kategorie.
class BudgetScreen extends ConsumerStatefulWidget {
  const BudgetScreen({super.key});

  @override
  ConsumerState<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends ConsumerState<BudgetScreen> {
  /// Erster Tag des ausgewerteten Monats.
  late DateTime _monat = monatsanfang(ref.read(stichtagProvider));

  /// Die Ansicht „Ganzes Jahr“ ist gewählt.
  bool _ganzesJahr = false;

  /// Das zuletzt gewählte Jahr. Gezeigt wird es begrenzt auf die wählbaren
  /// Jahre; ändern sich Daten oder Planjahr, rückt die Anzeige an die Grenze,
  /// und steigt die Grenze wieder, zeigt sie wieder dieses Jahr.
  int _jahr = 0;

  static const _kopf = Modulkopf(
    titel: 'Budget',
    untertitel: 'Monatsbudget je Kategorie im Vergleich mit Haushaltsbuch und Zahlungen',
  );

  static const _laden = Center(child: CircularProgressIndicator());

  static Widget _fehlertext(Object fehler) =>
      Center(child: Text('Das Budget konnte nicht berechnet werden: $fehler'));

  Future<void> _aendern(Budgetzeile zeile) => _dialog(zeile.kategorie, _monat, zeile.plan);

  Future<void> _dialog(String kategorie, DateTime monat, double plan) => showDialog<void>(
        context: context,
        builder: (_) => BudgetDialog(kategorie: kategorie, monat: monat, plan: plan),
      );

  /// Wechselt in die Ansicht „Ganzes Jahr“ mit dem Planjahr; ohne Planjahr
  /// gibt es sie nicht.
  void _zumJahr() {
    final planjahr = ref.read(planjahrProvider);
    if (planjahr == null) return;
    setState(() {
      _ganzesJahr = true;
      _jahr = planjahr;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ganzesJahr) return _jahresansicht();
    return ref.watch(budgetvergleichProvider(_monat)).when(
          loading: () => _laden,
          error: (fehler, _) => _fehlertext(fehler),
          data: (vergleich) {
            final verlaeufe = ref.watch(budgetverlaeufeProvider).value;
            final planjahr = ref.watch(planjahrProvider);
            // Ohne Planjahr gibt es keine Matrix, und der Anbieter je Jahr
            // wird gar nicht erst gefragt.
            final matrix =
                planjahr == null ? null : ref.watch(istJahresmatrixProvider(planjahr)).value;
            return _monatsansicht(vergleich, verlaeufe, matrix);
          },
        );
  }

  Widget _monatsansicht(
    Budgetvergleich vergleich,
    Map<String, Verlauf<double>>? verlaeufe,
    IstJahresmatrix? matrix,
  ) {
    final summe = vergleich.summe;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _kopf,
          const SizedBox(height: Mass.abstand24),
          _Kennzahlen([
            ('Budget', euro(summe.budget), monatLang(_monat)),
            (
              'Ist-Ausgaben',
              euro(summe.ist),
              // Erstattungen können das Ist unter 0 drücken; dann 0 %.
              vergleich.hatBudget
                  ? '${prozent(max(0, summe.ausgeschoepft))} des Budgets'
                  : 'kein Budget festgelegt',
            ),
            ('Rest', euro(summe.rest), summe.rest < 0 ? 'überzogen' : 'noch verfügbar'),
            (
              'Über Budget',
              '${vergleich.ueberBudget}',
              'von ${vergleich.zeilen.length} Kategorien',
            ),
          ]),
          const SizedBox(height: Mass.abstand24),
          _Zeitzeile(
            wahl: Zeitraumwahl(
              text: monatLang(_monat),
              onZurueck: () => setState(() => _monat = edate(_monat, -1)),
              onWeiter: () => setState(() => _monat = edate(_monat, 1)),
            ),
            ganzesJahr: false,
            onChip: _zumJahr,
          ),
          const SizedBox(height: Mass.abstand24),
          ..._uebertraegeBand(),
          _Vergleichstabelle(
            vergleich: vergleich,
            monat: _monat,
            verlaeufe: verlaeufe ?? const {},
            onTap: _aendern,
          ),
          if (matrix != null && verlaeufe != null) ...[
            const SizedBox(height: Mass.abstand24),
            _Jahrestabelle(matrix: matrix, verlaeufe: verlaeufe),
          ],
        ],
      ),
    );
  }

  Widget _jahresansicht() {
    final stichtagsmonat = monatsanfang(ref.watch(stichtagProvider));
    final jahre = ref.watch(budgetjahreProvider);
    // Der Klick auf eine Zeile braucht den Plan des Stichtagsmonats.
    final vergleich = ref.watch(budgetvergleichProvider(stichtagsmonat));
    if (_warten([jahre, vergleich]) case final warten?) return warten;

    final (:von, :bis) = jahre.requireValue;
    // Begrenzt wird nur die Anzeige; das gewählte Jahr bleibt stehen.
    final gezeigt = _jahr.clamp(von, bis);
    final budgetjahr = ref.watch(budgetjahrProvider(gezeigt));
    if (_warten([budgetjahr]) case final warten?) return warten;

    final jahr = budgetjahr.requireValue;
    final verlaeufe = ref.watch(budgetverlaeufeProvider).value;
    final matrix = ref.watch(istJahresmatrixProvider(gezeigt)).value;
    // Das letzte wählbare Jahr ist das Planjahr.
    final hinweis =
        budgetjahrHinweis(jahr: gezeigt, planjahr: bis, ersteAenderung: jahr.ersteAenderung);
    final plaene = {for (final z in vergleich.requireValue.zeilen) z.kategorie: z.plan};

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _kopf,
          const SizedBox(height: Mass.abstand24),
          _Kennzahlen(budgetjahrKennzahlen(jahr)),
          const SizedBox(height: Mass.abstand24),
          _Zeitzeile(
            wahl: Zeitraumwahl(
              text: '$gezeigt',
              onZurueck: gezeigt > von ? () => setState(() => _jahr = gezeigt - 1) : null,
              onWeiter: gezeigt < bis ? () => setState(() => _jahr = gezeigt + 1) : null,
            ),
            ganzesJahr: true,
            onChip: () => setState(() => _ganzesJahr = false),
          ),
          const SizedBox(height: Mass.abstand24),
          ..._uebertraegeBand(),
          if (hinweis != null) ...[
            Hinweisband(typ: StatusTyp.info, text: hinweis),
            const SizedBox(height: Mass.abstand24),
          ],
          _Budgetjahrtabelle(
            jahr: jahr,
            onTap: (kategorie) => _dialog(kategorie, stichtagsmonat, plaene[kategorie] ?? 0),
          ),
          const SizedBox(height: Mass.abstand12),
          Text(
            _istSatz,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
          ),
          if (matrix != null && verlaeufe != null) ...[
            const SizedBox(height: Mass.abstand24),
            _Jahrestabelle(matrix: matrix, verlaeufe: verlaeufe),
          ],
        ],
      ),
    );
  }

  /// Das Band zu offenen Überträgen zwischen den Konten samt Abstand darunter;
  /// ohne offene Überträge, beim Laden und bei einem Fehler nichts.
  List<Widget> _uebertraegeBand() {
    final offen = ref.watch(offeneUebertraegeProvider).value?.eintraege ?? 0;
    if (offen < 1) return const [];
    return [
      Hinweisband(
        typ: StatusTyp.warnung,
        text: uebertraegeOffenBand(offen),
        aktion: 'Überträge prüfen',
        onAktion: () => zeigeUebertraegePruefen(context),
      ),
      const SizedBox(height: Mass.abstand24),
    ];
  }

  /// Ladekreis, solange eine der [quellen] lädt, und der Fehler, wenn eine
  /// fehlschlägt; `null`, wenn alle da sind.
  Widget? _warten(List<AsyncValue<Object?>> quellen) {
    for (final quelle in quellen) {
      if (quelle.hasError) return _fehlertext(quelle.error!);
    }
    for (final quelle in quellen) {
      if (!quelle.hasValue) return _laden;
    }
    return null;
  }
}

/// Kennzahlkarten gleich breit nebeneinander.
class _Kennzahlen extends StatelessWidget {
  const _Kennzahlen(this.karten);

  /// Bezeichnung, Wert und Zusatz je Karte.
  final List<(String, String, String)> karten;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, (bezeichnung, wert, zusatz)) in karten.indexed) ...[
          if (i > 0) const SizedBox(width: Mass.abstand16),
          Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
        ],
      ],
    );
  }
}

/// Monats- bzw. Jahreswahl und daneben der Chip „Ganzes Jahr“.
class _Zeitzeile extends StatelessWidget {
  const _Zeitzeile({required this.wahl, required this.ganzesJahr, required this.onChip});

  final Zeitraumwahl wahl;
  final bool ganzesJahr;
  final VoidCallback onChip;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: Mass.abstand8,
      runSpacing: Mass.abstand8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        wahl,
        AuswahlChip(text: 'Ganzes Jahr', ausgewaehlt: ganzesJahr, onTap: onChip),
      ],
    );
  }
}

/// Soll/Ist-Tabelle nach dem Figma-Baustein „Tabelle/Budgetzeile“.
class _Vergleichstabelle extends StatelessWidget {
  const _Vergleichstabelle({
    required this.vergleich,
    required this.monat,
    required this.verlaeufe,
    required this.onTap,
  });

  final Budgetvergleich vergleich;

  /// Der Monat, den [vergleich] auswertet.
  final DateTime monat;

  /// Budgetverlauf je Kategorie, für die zweite Zeile der Spalte „Budget“.
  final Map<String, Verlauf<double>> verlaeufe;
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
      // Die Spalte „Budget“ kann zweizeilig sein; die Kategorie behält Platz.
      mindestbreite: 1100,
      spalten: const [
        Tabellenspalte('Kategorie'),
        Tabellenspalte('Plan (Ø)', breite: 110, rechts: true),
        Tabellenspalte('Budget', breite: 132, rechts: true),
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
        final budget = ohneBudget ? '–' : euro(z.budget);
        final zusatz = istSumme ? null : budgetZusatz(verlaeufe[z.kategorie], monat);
        return [
          Text(z.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
          Text(euro(z.plan), style: istSumme ? betont : sekundaer),
          if (zusatz == null)
            Text(budget, style: betont)
          else
            Zweizeilig(budget, zusatz, rechts: true, ganz: true),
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
                    // Erstattungen können das Ist unter 0 drücken; dann 0 %.
                    prozent(max(0, z.ausgeschoepft)),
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

/// Tabelle „Budget und Ist“ eines Jahres: je Kategorie Budget und Ist seit Januar,
/// das Budget im ganzen Jahr und was davon bleibt.
class _Budgetjahrtabelle extends StatelessWidget {
  const _Budgetjahrtabelle({required this.jahr, required this.onTap});

  final Budgetjahr jahr;

  /// Antippen einer Kategorienzeile mit ihrem Namen.
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = jahr.zeilen;

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 48,
      kopfhoehe: 44,
      mindestbreite: 800,
      kopf: Tabellenkopf(
        'Budget und Ist ${jahr.jahr}',
        '${budgetZeitraum(jahr)} · Rest bezogen auf das ganze Jahr',
      ),
      spalten: const [
        Tabellenspalte('Kategorie'),
        Tabellenspalte('Budget seit Januar', breite: 130, rechts: true),
        Tabellenspalte('Ist seit Januar', breite: 130, rechts: true),
        Tabellenspalte('Budget im Jahr', breite: 130, rechts: true),
        Tabellenspalte('Rest fürs Jahr', breite: 130, rechts: true),
        Tabellenspalte('', breite: 20),
      ],
      // Unter den Kategorien steht die Summenzeile.
      zeilen: zeilen.length + 1,
      onTap: (i) {
        if (i < zeilen.length) onTap(zeilen[i].kategorie);
      },
      zellen: (context, i) {
        final istSumme = i == zeilen.length;
        final z = istSumme ? jahr.summe : zeilen[i];
        // Ohne Budget im Jahr gibt es auch keinen Rest; vor Jahresbeginn
        // gibt es noch nichts seit Januar.
        final ohneBudget = z.budgetImJahr == 0;
        final rot = !ohneBudget && round(z.rest, 2) < 0;
        return [
          Text(z.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
          Text(
            !jahr.begonnen || z.budgetSeitJanuar == 0 ? '–' : euro(z.budgetSeitJanuar),
            style: betont,
          ),
          Text(jahr.begonnen ? euro(z.istSeitJanuar) : '–', style: istSumme ? betont : primaer),
          Text(
            ohneBudget ? '–' : euro(z.budgetImJahr),
            style: istSumme ? betont : sekundaer,
          ),
          Text(
            ohneBudget ? '–' : euro(z.rest),
            style: (istSumme ? betont : primaer)
                ?.copyWith(color: rot ? AppFarben.statusKritisch : AppFarben.textPrimaer),
          ),
          if (istSumme)
            const SizedBox.shrink()
          else
            const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}

/// Ist-Ausgaben je Kategorie und Monat; Monate über dem Budget ihres eigenen
/// Monats in Rot.
class _Jahrestabelle extends StatelessWidget {
  const _Jahrestabelle({required this.matrix, required this.verlaeufe});

  final IstJahresmatrix matrix;

  /// Budgetverlauf je Kategorie; fehlt er oder ist das Budget eines Monats 0,
  /// hat die Kategorie in dem Monat keines.
  final Map<String, Verlauf<double>> verlaeufe;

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
        final verlauf = istSumme ? null : verlaeufe[z.kategorie];
        final normal = (istSumme ? text.labelLarge : text.bodyMedium)
            ?.copyWith(color: AppFarben.textPrimaer);
        final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
        return [
          Text(z.kategorie, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
          for (final (m, wert) in z.monate.indexed)
            Text(
              betragGanz(wert),
              style: _ueberBudget(wert, verlauf?.imMonat(datum(matrix.jahr, m + 1, 1)) ?? 0)
                  ? normal?.copyWith(color: AppFarben.statusKritisch)
                  : normal,
            ),
          Text(betragGanz(z.summe), style: betont),
          Text(betragGanz(z.durchschnitt), style: betont),
        ];
      },
    );
  }

  /// Ungerundet verglichen; ohne Budget im Monat ist nichts darüber.
  static bool _ueberBudget(double wert, double budget) => budget > 0 && wert > budget;
}
