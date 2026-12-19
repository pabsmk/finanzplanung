import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../data/kredite_repository.dart';
import '../../domain/konten/konten.dart';
import '../../domain/kredite/tilgungsplan.dart';
import '../design/tokens.dart';
import '../einstellungen/einstellung_dialoge.dart' show anzahlText;
import '../haushaltsbuch/konten_anbieter.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart' show AuswahlChip;
import 'kredit_status.dart';
import 'kredite_anbieter.dart';
import 'restschuld_diagramm.dart';

/// Detailansicht eines Kredits nach dem Figma-Screen „Kredit · Detail“:
/// Kennzahlen, Verlauf der Restschuld, Zahlungsstand und darunter wahlweise
/// der Tilgungsplan oder die erfassten Zahlungen (Figma: „Kredit · Detail ·
/// Zahlungen“).
class KreditDetail extends ConsumerStatefulWidget {
  const KreditDetail({
    super.key,
    required this.kredit,
    required this.onZurueck,
    required this.onBearbeiten,
    required this.onZahlung,
    required this.onZahlungBearbeiten,
  });

  final KreditMitStand kredit;
  final VoidCallback onZurueck;
  final VoidCallback onBearbeiten;
  final VoidCallback onZahlung;

  /// Eine Zeile der Zahlungstabelle wurde angetippt.
  final ValueChanged<ZahlungZeile> onZahlungBearbeiten;

  @override
  ConsumerState<KreditDetail> createState() => _KreditDetailState();
}

class _KreditDetailState extends ConsumerState<KreditDetail> {
  /// Höhe der Karten mit Diagramm und Zahlungsstand: Titel, fünf Kennzahlen
  /// und der Innenabstand der Karte.
  static const double _hoeheVerlauf = 268;

  /// Die Zahlungen statt des Tilgungsplans. Lebt hier, damit die Wahl nach
  /// dem Speichern oder Löschen einer Zahlung bleibt; eine neu geöffnete
  /// Detailansicht beginnt beim Tilgungsplan.
  bool _zahlungen = false;

  @override
  Widget build(BuildContext context) {
    final kredit = widget.kredit;
    final onZahlung = widget.onZahlung;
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
          onPressed: widget.onZurueck,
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
            OutlinedButton(onPressed: widget.onBearbeiten, child: const Text('Bearbeiten')),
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

    // Immer nur eine der beiden Tabellen: Zwei verschiedene Klassen bekommen
    // beim Umschalten jede einen neuen State, so steht der Tilgungsplan
    // danach wieder bei den zuletzt fälligen Raten.
    final wahl = _Tabellenwahl(
      zahlungen: _zahlungen,
      onWahl: (zahlungen) => setState(() => _zahlungen = zahlungen),
    );
    final Widget tabelle;
    if (_zahlungen) {
      tabelle = _Zahlungstabelle(
        zeilen: ref.watch(kreditzahlungszeilenProvider(kredit.zeile.id)),
        wahl: wahl,
        onTap: widget.onZahlungBearbeiten,
      );
    } else {
      tabelle = _Tilgungstabelle(
        plan: plan,
        wahl: wahl,
        zusammenfassung: [
          '${plan.zeilen.length} Raten',
          '$faellig fällig',
          plan.fehlendeRaten == 1 ? '1 fehlt' : '${plan.fehlendeRaten} fehlen',
        ].join(' · '),
        // Beim Öffnen stehen die zuletzt fälligen Raten oben, nicht der Kreditbeginn.
        ersteSichtbareZeile: math.max(0, faellig - 4),
      );
    }

    return LayoutBuilder(
      builder: (context, grenzen) {
        const rand = EdgeInsets.all(Mass.abstand24);
        // In niedrigen Fenstern rollt die ganze Seite; sonst füllt die
        // Tabelle den Rest und rollt für sich.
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

/// Kopf der Tabellenkarte: die Wahl zwischen Tilgungsplan und Zahlungen,
/// rechts die Zusammenfassung der gezeigten Tabelle.
class _Tabellenwahl {
  const _Tabellenwahl({required this.zahlungen, required this.onWahl});

  final bool zahlungen;
  final ValueChanged<bool> onWahl;

  Widget kopf(BuildContext context, String zusammenfassung) {
    final text = Theme.of(context).textTheme;
    return Padding(
      // Mit den 32 hohen Chips bleibt der Kopf so hoch wie mit einem Titel.
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand12),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: Mass.abstand8,
              children: [
                AuswahlChip(
                  text: 'Tilgungsplan',
                  ausgewaehlt: !zahlungen,
                  onTap: () => onWahl(false),
                ),
                AuswahlChip(
                  text: 'Zahlungen',
                  ausgewaehlt: zahlungen,
                  onTap: () => onWahl(true),
                ),
              ],
            ),
          ),
          Text(
            zusammenfassung,
            style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
          ),
        ],
      ),
    );
  }
}

class _Tilgungstabelle extends StatelessWidget {
  const _Tilgungstabelle({
    required this.plan,
    required this.wahl,
    required this.zusammenfassung,
    required this.ersteSichtbareZeile,
  });

  final Tilgungsplan plan;
  final _Tabellenwahl wahl;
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
      kopf: wahl.kopf(context, zusammenfassung),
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

/// Der Name des Kontos einer Zahlung: ohne eigenes Konto das Konto aus der
/// Umstellung; „unbekanntes Konto“ für eine id, die es nicht gibt.
String _kontoname(ZahlungZeile z, List<KontoZeile> konten, int? bestand) {
  final id = bestand == null ? z.kontoId : kontoVon(z.kontoId, bestand);
  if (id == null) return '–';
  for (final k in konten) {
    if (k.id == id) return k.name;
  }
  return 'unbekanntes Konto';
}

/// Die Notiz einer Zahlung; eine Zahlung, die aufs Konto eingeht, trägt davor
/// den Chip „Eingang“.
Widget _notizzelle(ZahlungZeile z, TextStyle? stil) {
  final notiz = Text(z.notiz, maxLines: 1, overflow: TextOverflow.ellipsis, style: stil);
  if (z.zufluss != true) return notiz;
  const chip = Tooltip(
    message: 'Zählt auf dem Konto als Eingang. Restschuld und Ausgaben rechnen wie bisher.',
    child: StatusChip(typ: StatusTyp.info, text: 'Eingang'),
  );
  // In einer schmalen Spalte (kleines Fenster) kürzen Chip und Notiz beide, der Chip weniger,
  // statt über den Rand zu laufen; sonst behält der Chip seine Breite.
  return LayoutBuilder(
    builder: (context, platz) => Row(
      children: [
        if (platz.maxWidth < _schmaleNotiz) const Flexible(flex: 2, child: chip) else chip,
        const SizedBox(width: Mass.abstand8),
        Flexible(child: notiz),
      ],
    ),
  );
}

/// Unter dieser Breite der Notizspalte kürzt auch der Chip „Eingang“.
const _schmaleNotiz = 160.0;

/// Die erfassten Zahlungen des Kredits, neueste zuerst; eine Zeile öffnet
/// „Zahlung bearbeiten“. Ab zwei Konten steht vor dem Betrag das Konto.
class _Zahlungstabelle extends ConsumerWidget {
  const _Zahlungstabelle({required this.zeilen, required this.wahl, required this.onTap});

  /// `null`, solange die Zahlungen laden.
  final List<ZahlungZeile>? zeilen;
  final _Tabellenwahl wahl;
  final ValueChanged<ZahlungZeile> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zeilen = this.zeilen;
    final mitKonten = ref.watch(mehrereKontenProvider);
    final konten = ref.watch(kontenProvider).value ?? const <KontoZeile>[];
    final bestand = ref.watch(bestandskontoProvider).value?.id;
    if (zeilen == null) return const Center(child: CircularProgressIndicator());

    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final (name1, name2) = ref.watch(personennamenProvider);
    String person(String gezahltVon) => switch (gezahltVon) {
          gezahltVonPerson1 => name1,
          gezahltVonPerson2 => name2,
          _ => gezahltVon,
        };

    return Datentabelle(
      zeilenhoehe: 44,
      kopfhoehe: 40,
      // Schmaler als der Tilgungsplan: Auch in einem kleineren Fenster bleibt
      // die Anzahl rechts im Kopf zu sehen.
      mindestbreite: 800,
      kopf: wahl.kopf(context, anzahlText(zeilen.length, 'Zahlung', 'Zahlungen')),
      leerText: 'Für diesen Kredit ist noch keine Zahlung erfasst.',
      spalten: [
        const Tabellenspalte('Datum', breite: 92),
        const Tabellenspalte('Art', breite: 120),
        if (mitKonten) const Tabellenspalte('Konto', breite: 140),
        const Tabellenspalte('Betrag', breite: 100, rechts: true),
        const Tabellenspalte('Gezahlt von', breite: 160),
        const Tabellenspalte('Notiz'),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i]),
      zellen: (context, i) {
        final z = zeilen[i];
        return [
          Text(datumText(z.datum), style: normal),
          Text(z.zahlungsart, maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
          if (mitKonten)
            Text(
              _kontoname(z, konten, bestand),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sekundaer,
            ),
          Text(euro(z.betrag), style: betont),
          Text(person(z.gezahltVon), maxLines: 1, overflow: TextOverflow.ellipsis, style: normal),
          _notizzelle(z, normal),
        ];
      },
    );
  }
}
