import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../domain/kredite/tilgungsplan.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import 'kredit_status.dart';
import 'kredite_anbieter.dart';
import 'restschuld_diagramm.dart';

/// Detailansicht eines Kredits nach dem Figma-Screen „Kredit · Detail“:
/// Kennzahlen, Verlauf der Restschuld, Zahlungsstand und Tilgungsplan.
class KreditDetail extends ConsumerWidget {
  const KreditDetail({
    super.key,
    required this.kredit,
    required this.onZurueck,
    required this.onBearbeiten,
    required this.onZahlung,
  });

  final KreditMitStand kredit;
  final VoidCallback onZurueck;
  final VoidCallback onBearbeiten;
  final VoidCallback onZahlung;

  /// Höhe der Karten mit Diagramm und Zahlungsstand: Titel, fünf Kennzahlen
  /// und der Innenabstand der Karte.
  static const double _hoeheVerlauf = 268;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(tilgungsplanProvider(kredit.zeile.id));
    if (plan == null) return const Center(child: CircularProgressIndicator());

    final text = Theme.of(context).textTheme;
    final z = kredit.zeile;
    final stand = kredit.stand;
    final planjahr = ref.watch(planjahrProvider);
    final stichtag = ref.watch(stichtagProvider);
    final offen = plan.zeilen.where((r) => r.faelligkeit.isAfter(stichtag)).length;
    final faellig = plan.zeilen.length - offen;
    final letzteRate = plan.letzteRate;

    final kopf = <Widget>[
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          // Der Pfeil steht bündig über dem Titel.
          style: TextButton.styleFrom(
            padding: const EdgeInsets.only(right: Mass.abstand12),
            minimumSize: const Size(0, 36),
          ),
          onPressed: onZurueck,
          icon: const Icon(Icons.chevron_left, size: 20),
          label: const Text('Kredite'),
        ),
      ),
      const SizedBox(height: Mass.abstand8),
      Modulkuerzel(
        onNeu: onZahlung,
        child: Modulkopf(
          titel: z.name,
          untertitel: [
            if (z.bank.isNotEmpty) z.bank,
            euro(z.kreditsumme),
            '${zahlKurz(z.zinssatz * 100)} %',
            '${z.laufzeitMonate} Monate',
            'erste Rate ${datumText(z.ersteRate)}',
          ].join(' · '),
          aktionen: [
            OutlinedButton(onPressed: onBearbeiten, child: const Text('Bearbeiten')),
            FilledButton.icon(
              onPressed: onZahlung,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Zahlung erfassen'),
            ),
          ],
        ),
      ),
      const SizedBox(height: Mass.abstand16),
      Row(
        children: [
          for (final (i, (bezeichnung, wert, zusatz)) in [
            (
              'Restschuld heute',
              euro(plan.restschuldHeute),
              '${prozent(z.kreditsumme == 0 ? 0 : 1 - plan.restschuldHeute / z.kreditsumme)} getilgt',
            ),
            (
              'Voraussichtlich letzte Rate',
              letzteRate == null ? 'offen' : datumText(letzteRate),
              letzteRate == null
                  ? 'Rate deckt die Zinsen kaum'
                  : (offen == 1 ? 'noch 1 Rate' : 'noch $offen Raten'),
            ),
            ('Zinsen gesamt', euro(plan.zinsenGesamt), 'gezahlt und noch anfallend'),
            ('Zinsersparnis', euro(plan.zinsersparnis), 'gegenüber dem Vertrag'),
          ].indexed) ...[
            if (i > 0) const SizedBox(width: Mass.abstand16),
            Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
          ],
        ],
      ),
      const SizedBox(height: Mass.abstand16),
      SizedBox(
        height: _hoeheVerlauf,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(Mass.abstand20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Restschuld',
                              style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                            ),
                          ),
                          const _Legende('Ist / Prognose', AppFarben.diagrammEinnahmen),
                          const SizedBox(width: Mass.abstand16),
                          const _Legende('Ursprungsplan', AppFarben.textTertiaer),
                        ],
                      ),
                      const SizedBox(height: Mass.abstand16),
                      Expanded(
                        child: RestschuldDiagramm(
                          kreditsumme: z.kreditsumme,
                          ersteRate: z.ersteRate,
                          plan: plan,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: Mass.abstand16),
            SizedBox(
              width: 360,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(Mass.abstand20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Zahlungsstand',
                        style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                      ),
                      const SizedBox(height: Mass.abstand4),
                      Kennzahlzeile(bezeichnung: 'Monatsrate', wert: euro(stand.monatsrate)),
                      Kennzahlzeile(
                        bezeichnung: 'Raten fällig / offen',
                        wert: '${stand.bezahlteRaten} / ${stand.offeneRaten}',
                      ),
                      Kennzahlzeile(
                        bezeichnung: 'Sondertilgungen',
                        wert: euro(stand.sondertilgungen),
                      ),
                      Kennzahlzeile(
                        bezeichnung: 'Zinsen im Planjahr${planjahr == null ? '' : ' $planjahr'}',
                        wert: euro(stand.zinsenImPlanjahr),
                      ),
                      Kennzahlzeile(
                        bezeichnung: 'Zinsen nächste Rate',
                        wert: euro(stand.zinsenNaechsteRate),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: Mass.abstand16),
    ];

    final tabelle = _Tilgungstabelle(
      plan: plan,
      zusammenfassung: [
        '${plan.zeilen.length} Raten',
        '$faellig fällig',
        plan.fehlendeRaten == 1 ? '1 fehlt' : '${plan.fehlendeRaten} fehlen',
      ].join(' · '),
      // Beim Öffnen stehen die zuletzt fälligen Raten oben, nicht der Kreditbeginn.
      ersteSichtbareZeile: math.max(0, faellig - 4),
    );

    return LayoutBuilder(
      builder: (context, grenzen) {
        const rand = EdgeInsets.all(Mass.abstand24);
        // In niedrigen Fenstern rollt die ganze Seite; sonst füllt der
        // Tilgungsplan den Rest und rollt für sich.
        if (grenzen.maxHeight < 820) {
          return SingleChildScrollView(
            padding: rand,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [...kopf, SizedBox(height: 420, child: tabelle)],
            ),
          );
        }
        return Padding(
          padding: rand,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [...kopf, Expanded(child: tabelle)],
          ),
        );
      },
    );
  }
}

class _Legende extends StatelessWidget {
  const _Legende(this.text, this.farbe);

  final String text;
  final Color farbe;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 16, height: 2, color: farbe),
        const SizedBox(width: 6),
        Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
        ),
      ],
    );
  }
}

class _Tilgungstabelle extends StatelessWidget {
  const _Tilgungstabelle({
    required this.plan,
    required this.zusammenfassung,
    required this.ersteSichtbareZeile,
  });

  final Tilgungsplan plan;
  final String zusammenfassung;
  final int ersteSichtbareZeile;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final gedaempft = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    String oderStrich(double betrag) => betrag == 0 ? '–' : euro(betrag);

    return Datentabelle(
      zeilenhoehe: 44,
      kopfhoehe: 40,
      ersteSichtbareZeile: ersteSichtbareZeile,
      kopf: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Tilgungsplan',
                style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
              ),
            ),
            Text(
              zusammenfassung,
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
        ),
      ),
      spalten: const [
        Tabellenspalte('Nr.', breite: 32),
        Tabellenspalte('Fälligkeit', breite: 92),
        Tabellenspalte('Anfangssaldo', breite: 110, rechts: true),
        Tabellenspalte('Zinsen', breite: 80, rechts: true),
        Tabellenspalte('Plan-Rate', breite: 92, rechts: true),
        Tabellenspalte('Ist-Rate', breite: 92, rechts: true),
        Tabellenspalte('Sondertilgung', breite: 100, rechts: true),
        Tabellenspalte('Tilgung', breite: 92, rechts: true),
        Tabellenspalte('Restschuld', breite: 110, rechts: true),
        Tabellenspalte('Status'),
      ],
      zeilen: plan.zeilen.length,
      zellen: (context, i) {
        final r = plan.zeilen[i];
        final (typ, chiptext) = ratenstatusChip(r.status);
        return [
          Text('${r.nr}', style: gedaempft),
          Text(datumText(r.faelligkeit), style: normal),
          Text(euro(r.anfangssaldo), style: normal),
          Text(euro(r.zinsen), style: normal),
          Text(euro(r.planRate), style: normal),
          Text(oderStrich(r.istRate), style: normal),
          Text(oderStrich(r.sondertilgung), style: normal),
          Text(euro(r.tilgung), style: normal),
          Text(euro(r.restschuld), style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
          StatusChip(typ: typ, text: chiptext),
        ];
      },
    );
  }
}
