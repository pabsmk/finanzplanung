import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/jahresabschluss_repository.dart';
import '../../domain/jahresabschluss/jahresabschluss.dart';
import '../design/tokens.dart';
import '../shell/modul.dart';
import '../widgets/datentabelle.dart';
import '../widgets/fortschrittsbalken.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/tabellenkopf.dart';
import 'checkliste.dart';
import 'jahre_diagramme.dart';
import 'jahresabschluss_anbieter.dart';
import 'jahresabschluss_dialoge.dart';

const _untertitel =
    'Plan und Ist des Planjahres, Vermögen zum Jahresende, Checkliste und Entwicklung über die Jahre';

const _strich = '–';

enum _Bereich {
  abschluss('Abschluss'),
  checkliste('Checkliste'),
  mehrjahre('Mehrjahresübersicht');

  const _Bereich(this.bezeichnung);
  final String bezeichnung;
}

String _anteil(double anteil, {int stellen = 1}) => prozent(anteil, nachkommastellen: stellen);

/// Guthaben mit Plus, Nachzahlung mit Minus; ohne Wert der Ersatztext.
String _ergebnis(double? betrag, String ohne) => betrag == null ? ohne : euroMitVorzeichen(betrag);

/// Modul Jahresabschluss nach den Figma-Screens „Jahresabschluss · …“: Plan und
/// Ist des Planjahres, Checkliste zum Jahreswechsel und Mehrjahresübersicht.
class JahresabschlussScreen extends ConsumerStatefulWidget {
  const JahresabschlussScreen({super.key, required this.onModulOeffnen});

  /// Wechselt in das Modul, in dem eine Aufgabe der Checkliste erledigt wird.
  final ValueChanged<Modul> onModulOeffnen;

  @override
  ConsumerState<JahresabschlussScreen> createState() => _JahresabschlussScreenState();
}

class _JahresabschlussScreenState extends ConsumerState<JahresabschlussScreen> {
  _Bereich _bereich = _Bereich.abschluss;

  Future<void> _abschliessen(Jahresabschluss abschluss) async {
    final ergebnis = await showDialog<Abschlussergebnis>(
      context: context,
      builder: (_) => JahrAbschliessenDialog(abschluss: abschluss),
    );
    if (ergebnis == null || !mounted) return;
    // Nach dem Wechsel stehen die Aufgaben „Nach dem Abschluss“ an.
    setState(() => _bereich = _Bereich.checkliste);
    final archiv = ergebnis.archivdatei;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(
        'Jahr ${ergebnis.jahr} abgeschlossen – das Planjahr ist jetzt ${ergebnis.neuesPlanjahr}.'
        '${archiv == null ? '' : ' Archivkopie: $archiv'}',
      ),
    ));
  }

  void _jahrBearbeiten([JahrZeile? bisher]) => showDialog<void>(
        context: context,
        builder: (_) => JahrDialog(bisher: bisher),
      );

  Future<void> _zuruecksetzen(int planjahr) async {
    final bestaetigt = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Checkliste zurücksetzen?'),
        content: Text(
          'Alle Haken werden entfernt. Die Liste gilt dann für den Jahreswechsel '
          '$planjahr/${planjahr + 1}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Zurücksetzen'),
          ),
        ],
      ),
    );
    if (bestaetigt != true) return;
    await ref.read(jahresabschlussRepositoryProvider).checklisteZuruecksetzen();
  }

  @override
  Widget build(BuildContext context) {
    final abschluss = ref.watch(jahresabschlussProvider);
    final mehrjahre = ref.watch(mehrjahresuebersichtProvider);
    final archiv = ref.watch(archivjahreProvider);
    final liste = ref.watch(checklistenstandProvider);

    for (final quelle in <AsyncValue<Object?>>[abschluss, mehrjahre, archiv]) {
      if (quelle.hasError) {
        return Center(
          child: Text('Der Jahresabschluss konnte nicht berechnet werden: ${quelle.error}'),
        );
      }
    }
    if (!abschluss.hasValue || !mehrjahre.hasValue || !archiv.hasValue || liste == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _inhalt(
          abschluss.requireValue,
          mehrjahre.requireValue,
          archiv.requireValue,
          liste,
        ),
      ),
    );
  }

  List<Widget> _inhalt(
    Jahresabschluss a,
    Mehrjahresuebersicht m,
    List<JahrZeile> archiv,
    Checklistenstand liste,
  ) {
    final saldo = a.zeile(PlanIstArt.saldo);
    final quelle = a.istVollstaendig ? 'das Ist' : 'der Plan';
    final vorjahr = archiv.where((z) => z.jahr < a.jahr).lastOrNull;
    final archiviert = archiv.any((z) => z.jahr == a.jahr);

    return [
      Modulkopf(
        titel: 'Jahresabschluss ${a.jahr}',
        untertitel: _untertitel,
        aktionen: [
          FilledButton(onPressed: () => _abschliessen(a), child: const Text('Jahr abschließen')),
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      Row(
        children: [
          for (final (i, (bezeichnung, wert, zusatz)) in [
            (
              'Monate mit Ist-Daten',
              '${a.istMonate} von $istMonateVollstaendig',
              'Ins Archiv geht $quelle',
            ),
            (
              'Saldo laut Plan',
              euro(saldo.plan),
              saldo.ist == null ? 'Noch keine Ist-Daten' : 'Ist bisher ${euro(saldo.ist!)}',
            ),
            (
              'Nettovermögen',
              euro(a.nettovermoegen),
              vorjahr == null
                  ? 'Vermögen abzüglich Schulden'
                  : '${euroMitVorzeichen(a.nettovermoegen - jahreswerteAus(vorjahr).nettovermoegen)} '
                      'gegenüber ${vorjahr.jahr}',
            ),
            (
              'Checkliste',
              prozent(liste.fortschritt),
              '${liste.anzahlErledigt} von ${liste.gesamt} Aufgaben erledigt',
            ),
          ].indexed) ...[
            if (i > 0) const SizedBox(width: Mass.abstand16),
            Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
          ],
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      if (archiviert)
        Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Für ${a.jahr} gibt es schon archivierte Werte – sie gelten in der '
              'Mehrjahresübersicht. „Jahr abschließen“ ersetzt sie.',
        )
      else if (a.istVollstaendig)
        const Hinweisband(
          typ: StatusTyp.positiv,
          text: 'Alle zwölf Monate haben Ist-Daten – ins Archiv geht das Ist.',
        )
      else
        Hinweisband(
          typ: StatusTyp.info,
          text: a.istMonate == 0
              ? 'Noch kein Monat hat Ist-Daten – ins Archiv geht deshalb der Plan.'
              : 'Erst ${a.istMonate} von $istMonateVollstaendig Monaten haben Ist-Daten – ins '
                  'Archiv geht deshalb der Plan.',
          zusatz: 'Ab zwölf Monaten zählt das Ist',
        ),
      const SizedBox(height: Mass.abstand24),
      Wrap(
        spacing: Mass.abstand8,
        children: [
          for (final bereich in _Bereich.values)
            AuswahlChip(
              text: bereich.bezeichnung,
              ausgewaehlt: bereich == _bereich,
              onTap: () => setState(() => _bereich = bereich),
            ),
        ],
      ),
      const SizedBox(height: Mass.abstand24),
      ...switch (_bereich) {
        _Bereich.abschluss => [
            _PlanIstTabelle(a),
            const SizedBox(height: Mass.abstand24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Vermögen und Schulden zum Jahresende',
                    zeilen: [
                      ('Gesamtvermögen', euro(a.gesamtvermoegen)),
                      ('davon liquide', euro(a.liquide)),
                      ('Schulden (Restschuld Kredite)', euro(a.schulden)),
                      ('Nettovermögen', euro(a.nettovermoegen)),
                    ],
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Weitere Jahreswerte',
                    zeilen: [
                      ('Zinskosten Kredite im Planjahr', euro(a.zinskosten)),
                      ('Tilgung Kredite im Planjahr', euro(a.tilgung)),
                      (
                        'Steuer: Erstattung (+) / Nachzahlung (–)',
                        _ergebnis(a.steuerErgebnis, 'offen – noch keine Angaben im Modul Steuer'),
                      ),
                      (
                        'Nebenkosten: Guthaben (+) / Nachzahlung (–)',
                        _ergebnis(a.nebenkostenErgebnis, 'keine Abrechnung erfasst'),
                      ),
                      (
                        'Versicherungsbeiträge',
                        a.versicherungsbeitraege == null
                            ? 'wird berechnet'
                            : euro(a.versicherungsbeitraege!),
                      ),
                      ('Auf Sparziele angespart', euro(a.sparzieleAngespart)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        _Bereich.checkliste => [
            _Checklistenkarte(
              stand: liste,
              onModulOeffnen: widget.onModulOeffnen,
              onUmschalten: (aufgabe, erledigt) => ref
                  .read(jahresabschlussRepositoryProvider)
                  .setzeErledigt(aufgabe.schluessel, erledigt),
              // Auch eine leere Liste eines früheren Jahres lässt sich neu beginnen.
              onZuruecksetzen: liste.anzahlErledigt == 0 && liste.jahr == a.jahr
                  ? null
                  : () => _zuruecksetzen(a.jahr),
            ),
          ],
        _Bereich.mehrjahre => [
            if (m.vergleichbar) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Diagrammkarte(
                      titel: 'Einnahmen, Ausgaben und Sparquote',
                      legende: const [
                        ('Einnahmen', EinnahmenAusgabenDiagramm.farbeEinnahmen),
                        ('Ausgaben', EinnahmenAusgabenDiagramm.farbeAusgaben),
                      ],
                      diagramm: EinnahmenAusgabenDiagramm(jahre: m.jahre),
                    ),
                  ),
                  const SizedBox(width: Mass.abstand16),
                  Expanded(
                    child: _Diagrammkarte(
                      titel: 'Vermögensentwicklung',
                      legende: const [
                        ('Gesamtvermögen', VermoegenDiagramm.farbeGesamt),
                        ('Nettovermögen', VermoegenDiagramm.farbeNetto),
                        ('Schulden', VermoegenDiagramm.farbeSchulden),
                      ],
                      diagramm: VermoegenDiagramm(jahre: m.jahre),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Mass.abstand24),
            ] else ...[
              const Hinweisband(
                typ: StatusTyp.info,
                text: 'Bisher gibt es nur ein Jahr. Mit dem ersten abgeschlossenen oder '
                    'nachgetragenen Jahr erscheinen Diagramme und Wachstumsraten.',
              ),
              const SizedBox(height: Mass.abstand24),
            ],
            _Jahrestabelle(
              uebersicht: m,
              archiv: archiv,
              onNachtragen: _jahrBearbeiten,
              onBearbeiten: _jahrBearbeiten,
              onLaufendesJahr: () => setState(() => _bereich = _Bereich.abschluss),
            ),
            const SizedBox(height: Mass.abstand24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Entwicklung ${m.zeitraum ?? ''}',
                    zeilen: [
                      ('Durchschnittliche Sparquote', _anteil(m.durchschnittSparquote)),
                      (
                        'Einkommenswachstum pro Jahr',
                        m.vergleichbar ? _anteil(m.einkommenswachstum, stellen: 2) : _strich,
                      ),
                      (
                        'Ausgabenwachstum pro Jahr',
                        m.vergleichbar ? _anteil(m.ausgabenwachstum, stellen: 2) : _strich,
                      ),
                      ('Inflation (Annahme)', _anteil(m.inflation, stellen: 2)),
                      (
                        'Reales Einkommenswachstum pro Jahr',
                        m.vergleichbar ? _anteil(m.realesEinkommenswachstum, stellen: 2) : _strich,
                      ),
                      (
                        'Wachsen die Ausgaben schneller als die Einnahmen?',
                        !m.vergleichbar
                            ? _strich
                            : m.ausgabenWachsenSchneller
                                ? 'Ja'
                                : 'Nein',
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Mass.abstand16),
                Expanded(
                  child: Kennzahlkarte(
                    titel: 'Vermögen und Summen ${m.zeitraum ?? ''}',
                    zeilen: [
                      (
                        'Zuwachs des Nettovermögens',
                        m.vergleichbar ? euroMitVorzeichen(m.nettoZuwachs) : _strich,
                      ),
                      (
                        'Wachstum des Nettovermögens pro Jahr',
                        m.vergleichbar ? _anteil(m.nettoWachstum, stellen: 2) : _strich,
                      ),
                      ('Bestes Jahr (höchster Saldo)', '${m.bestesJahr ?? _strich}'),
                      ('Summe Steuer: Erstattung (+) / Nachzahlung (–)', euro(m.summeSteuer)),
                      ('Summe Zinskosten Kredite', euro(m.summeZinskosten)),
                    ],
                  ),
                ),
              ],
            ),
          ],
      },
    ];
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Abschlusszeile“: Plan, Ist,
/// Abweichung und der Wert fürs Archiv.
class _PlanIstTabelle extends StatelessWidget {
  const _PlanIstTabelle(this.abschluss);

  final Jahresabschluss abschluss;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 44,
      mindestbreite: 1000,
      kopf: Tabellenkopf(
        'Plan und Ist ${abschluss.jahr}',
        'Abweichung = Ist minus Plan der Monate mit Ist-Daten',
      ),
      spalten: const [
        Tabellenspalte('Position'),
        Tabellenspalte('Plan', breite: 150, rechts: true),
        Tabellenspalte('Ist', breite: 150, rechts: true),
        Tabellenspalte('Abweichung', breite: 170, rechts: true),
        Tabellenspalte('Für Archiv', breite: 150, rechts: true),
      ],
      zeilen: abschluss.planIst.length,
      zellen: (context, i) {
        final z = abschluss.planIst[i];
        String wert(double? w) => w == null
            ? _strich
            : z.art.anteil
                ? _anteil(w)
                : euro(w);
        // Die Abweichung einer Quote sind Prozentpunkte.
        String abweichung(double? w) => w == null
            ? _strich
            : z.art.anteil
                ? '${w > 0 ? '+' : ''}${_anteil(w)}-Pkt.'
                : euroMitVorzeichen(w);
        return [
          Text(z.art.bezeichnung, style: primaer),
          Text(wert(z.plan), style: primaer),
          Text(wert(z.ist), style: primaer),
          Text(abweichung(z.abweichung), style: sekundaer),
          Text(wert(z.fuerArchiv), style: betont),
        ];
      },
    );
  }
}

/// Figma: „Karte · Checkliste“ – die Aufgaben vor und nach dem Abschluss.
class _Checklistenkarte extends StatelessWidget {
  const _Checklistenkarte({
    required this.stand,
    required this.onModulOeffnen,
    required this.onUmschalten,
    required this.onZuruecksetzen,
  });

  final Checklistenstand stand;
  final ValueChanged<Modul> onModulOeffnen;
  final void Function(Checklistenaufgabe aufgabe, bool erledigt) onUmschalten;
  final VoidCallback? onZuruecksetzen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Checkliste Jahreswechsel ${stand.jahr}/${stand.jahr + 1}',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                Text(
                  '${stand.anzahlErledigt} von ${stand.gesamt} erledigt',
                  style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                ),
                const SizedBox(width: Mass.abstand16),
                TextButton(onPressed: onZuruecksetzen, child: const Text('Zurücksetzen')),
              ],
            ),
            const SizedBox(height: Mass.abstand12),
            Fortschrittsbalken(anteil: stand.fortschritt, farbe: AppFarben.primaer),
            for (final (titel, nachAbschluss) in const [
              ('Vor dem Abschluss', false),
              ('Nach dem Abschluss', true),
            ]) ...[
              const SizedBox(height: Mass.abstand20),
              Text(titel, style: text.labelMedium?.copyWith(color: AppFarben.textSekundaer)),
              for (final aufgabe in checkliste.where((a) => a.nachAbschluss == nachAbschluss))
                _Aufgabenzeile(
                  aufgabe: aufgabe,
                  erledigt: stand.erledigt.contains(aufgabe.schluessel),
                  onUmschalten: (erledigt) => onUmschalten(aufgabe, erledigt),
                  onModulOeffnen: onModulOeffnen,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Figma-Baustein „Checkliste/Aufgabe“: Kästchen, Aufgabe mit Hinweis und
/// rechts das Modul, in dem sie erledigt wird.
class _Aufgabenzeile extends StatelessWidget {
  const _Aufgabenzeile({
    required this.aufgabe,
    required this.erledigt,
    required this.onUmschalten,
    required this.onModulOeffnen,
  });

  final Checklistenaufgabe aufgabe;
  final bool erledigt;
  final ValueChanged<bool> onUmschalten;
  final ValueChanged<Modul> onModulOeffnen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final modul = aufgabe.modul;
    return InkWell(
      onTap: () => onUmschalten(!erledigt),
      child: Container(
        height: 56,
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppFarben.rahmenStandard)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: erledigt,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: (wert) => onUmschalten(wert ?? false),
              ),
            ),
            const SizedBox(width: Mass.abstand12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    aufgabe.aufgabe,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(
                      color: erledigt ? AppFarben.textSekundaer : AppFarben.textPrimaer,
                      decoration: erledigt ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    aufgabe.hinweis,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                  ),
                ],
              ),
            ),
            if (modul != null)
              TextButton(
                onPressed: () => onModulOeffnen(modul),
                child: Text(modul.titel),
              ),
          ],
        ),
      ),
    );
  }
}

/// Karte mit Titel, Legende und einem Diagramm.
class _Diagrammkarte extends StatelessWidget {
  const _Diagrammkarte({required this.titel, required this.legende, required this.diagramm});

  final String titel;
  final List<(String, Color)> legende;
  final Widget diagramm;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // In einer schmalen Karte rückt die Legende unter den Titel.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Mass.abstand16,
              runSpacing: Mass.abstand8,
              children: [
                Text(
                  titel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                ),
                Wrap(
                  spacing: Mass.abstand16,
                  runSpacing: Mass.abstand4,
                  children: [
                    for (final (bezeichnung, farbe) in legende)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: farbe,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            bezeichnung,
                            style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: Mass.abstand16),
            SizedBox(height: 200, child: diagramm),
          ],
        ),
      ),
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Jahreszeile“: die archivierten
/// Jahre und das laufende Planjahr.
class _Jahrestabelle extends StatelessWidget {
  const _Jahrestabelle({
    required this.uebersicht,
    required this.archiv,
    required this.onNachtragen,
    required this.onBearbeiten,
    required this.onLaufendesJahr,
  });

  final Mehrjahresuebersicht uebersicht;
  final List<JahrZeile> archiv;
  final VoidCallback onNachtragen;
  final ValueChanged<JahrZeile> onBearbeiten;
  final VoidCallback onLaufendesJahr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final jahre = uebersicht.jahre;
    final mitLaufendem = jahre.any((j) => j.werte.laufend);

    // Auch große Beträge bleiben in ihrer Spalte.
    Widget zahl(String wert, TextStyle? stil) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(wert, style: stil),
        );

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 44,
      mindestbreite: 1104,
      spaltenabstand: Mass.abstand12,
      kopf: Tabellenkopf(
        'Jahre',
        [
          if (archiv.isNotEmpty)
            archiv.length == 1 ? '1 archiviertes Jahr' : '${archiv.length} archivierte Jahre',
          if (mitLaufendem) archiv.isEmpty ? 'Nur das laufende Planjahr' : 'das laufende Planjahr',
        ].join(' und '),
        aktion: OutlinedButton(onPressed: onNachtragen, child: const Text('Jahr nachtragen')),
      ),
      spalten: const [
        Tabellenspalte('Jahr'),
        Tabellenspalte('Einnahmen', breite: 78, rechts: true),
        Tabellenspalte('Ausgaben', breite: 78, rechts: true),
        Tabellenspalte('Saldo', breite: 78, rechts: true),
        Tabellenspalte('Sparquote', breite: 64, rechts: true),
        Tabellenspalte('Vermögen', breite: 78, rechts: true),
        Tabellenspalte('Schulden', breite: 72, rechts: true),
        Tabellenspalte('Netto', breite: 78, rechts: true),
        Tabellenspalte('Δ Netto', breite: 78, rechts: true),
        Tabellenspalte('Steuer', breite: 68, rechts: true),
        Tabellenspalte('Nebenkosten', breite: 80, rechts: true),
        Tabellenspalte('Zinsen', breite: 60, rechts: true),
      ],
      zeilen: jahre.length,
      onTap: (i) {
        final j = jahre[i].werte;
        if (j.laufend) return onLaufendesJahr();
        onBearbeiten(archiv.firstWhere((z) => z.jahr == j.jahr));
      },
      zellen: (context, i) {
        final j = jahre[i].werte;
        final delta = jahre[i].deltaNettovermoegen;
        String ganz(double? betrag) => betrag == null ? _strich : euroGanz(betrag);
        return [
          // Jahr und Marke bleiben auch in einem schmalen Fenster in ihrer Spalte.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${j.jahr}', style: primaer),
                if (j.laufend) ...[
                  const SizedBox(width: Mass.abstand8),
                  const StatusChip(typ: StatusTyp.info, text: 'laufend'),
                ],
              ],
            ),
          ),
          zahl(euroGanz(j.einnahmen), primaer),
          zahl(euroGanz(j.ausgaben), primaer),
          zahl(euroGanz(j.saldo), betont),
          zahl(_anteil(j.sparquote), sekundaer),
          zahl(euroGanz(j.gesamtvermoegen), primaer),
          zahl(euroGanz(j.schulden), primaer),
          zahl(euroGanz(j.nettovermoegen), betont),
          zahl(
            delta == null ? _strich : '${delta > 0 ? '+' : ''}${euroGanz(delta)}',
            sekundaer,
          ),
          zahl(ganz(j.steuerErgebnis), primaer),
          zahl(ganz(j.nebenkostenErgebnis), primaer),
          zahl(euroGanz(j.zinskosten), primaer),
        ];
      },
    );
  }
}
