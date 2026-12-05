import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/nebenkosten/nebenkosten.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/kennzahlkarte.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/zweizeilig.dart';
import 'nebenkosten_anbieter.dart';
import 'nebenkosten_dialoge.dart';

const _pruefTipps = [
  'Nicht umlagefähig: Verwaltung, Instandhaltung und Reparaturen, Rücklagen, Bankgebühren, '
      'Kabel-TV-Sammelvertrag (seit 07/2024)',
  'Der Umlageschlüssel muss dem Mietvertrag entsprechen; Heizkosten zu 50–70 % nach Verbrauch',
  'Belegeinsicht beim Vermieter verlangen, bevor eine Nachzahlung geleistet wird',
  '§ 35a-Anteile (Hausreinigung, Garten, Hauswart, Schornsteinfeger) gehören in die '
      'Steuererklärung',
  'Eigentümer: eigene Rechnungen eintragen, Schlüssel „Direkt / Verbrauch“',
];

/// Änderung gegenüber dem Vorjahr mit Vorzeichen, z. B. `+3,7 %`.
String _veraenderung(double? v) =>
    v == null ? '–' : '${v > 0 ? '+' : ''}${prozent(v, nachkommastellen: 1)}';

/// Die vier Kennzahlen des Bereichs Nebenkosten (Figma: „Kennzahlen“).
class NebenkostenKennzahlen extends ConsumerWidget {
  const NebenkostenKennzahlen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(nebenkostenProvider).value?.ergebnis;
    if (e == null) return const SizedBox(height: 118);
    final lautVermieter = e.ergebnisLautVermieter;

    return Row(
      children: [
        for (final (i, (bezeichnung, wert, zusatz)) in [
          ('Abrechenbare Kosten', euro(e.abrechenbar), 'mein Anteil ohne nicht Umlagefähiges'),
          (
            'Vorauszahlungen',
            euro(e.vorauszahlungen),
            '${e.monate} Monate × ${euro(e.eckdaten.vorauszahlungMonat)}',
          ),
          (
            'Ergebnis',
            euroMitVorzeichen(e.ergebnis),
            [
              if (e.ergebnis < 0)
                'Nachzahlung'
              else if (e.ergebnis > 0)
                'Guthaben'
              else
                'ausgeglichen',
              // Nur nennenswert, wenn Einwände etwas ändern.
              if (lautVermieter != null && e.nichtUmlagefaehig > 0)
                'laut Vermieter ${euroMitVorzeichen(lautVermieter)}',
            ].join(' · '),
          ),
          (
            'Empfohlene Vorauszahlung',
            euro(e.empfohleneVorauszahlung),
            '${euroMitVorzeichen(e.anpassung)} pro Monat',
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: Mass.abstand16),
          Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
        ],
      ],
    );
  }
}

/// Bereich „Nebenkosten“ nach dem Figma-Screen „Zähler & Nebenkosten ·
/// Nebenkosten“: Eckdaten, Ergebnis, Kostenpositionen und Prüftipps.
class NebenkostenBereich extends ConsumerWidget {
  const NebenkostenBereich({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(nebenkostenProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Text('Die Nebenkostenabrechnung konnte nicht berechnet werden: $fehler'),
          data: (daten) => _inhalt(context, ref, daten),
        );
  }

  Widget _inhalt(BuildContext context, WidgetRef ref, Nebenkostenuebersicht daten) {
    final e = daten.ergebnis;
    final eck = e.eckdaten;
    final mieter = eck.wohnform == Wohnform.miete;
    final erhalten = eck.erhaltenAm;
    void zeige(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Kennzahlkarte(
                titel: 'Abrechnung & Eckdaten',
                aktion: OutlinedButton(
                  onPressed: () => zeige(EckdatenDialog(bisher: daten.eckdaten)),
                  child: const Text('Eckdaten ändern'),
                ),
                zeilen: [
                  ('Wohnsituation', eck.wohnform.bezeichnung),
                  (
                    'Abrechnungszeitraum',
                    eck.von == null || eck.bis == null
                        ? '–'
                        : '${datumText(eck.von!)} – ${datumText(eck.bis!)}',
                  ),
                  if (mieter) ...[
                    (
                      'Abrechnung erhalten am',
                      erhalten == null
                          ? 'noch offen'
                          : [
                              datumText(erhalten),
                              switch (e.frist) {
                                Fristpruefung.fristgerecht => 'fristgerecht',
                                Fristpruefung.verspaetet => 'verspätet',
                                _ => null,
                              },
                            ].nonNulls.join(' · '),
                    ),
                    (
                      'Einwendungen möglich bis',
                      e.einwendungenBis == null ? '–' : datumText(e.einwendungenBis!),
                    ),
                  ],
                  (
                    'Wohnfläche',
                    '${zahlKurz(eck.wohnflaeche)} m² von ${zahlKurz(eck.wohnflaecheHaus)} m²',
                  ),
                  ('Personen', '${eck.personen} von ${eck.personenHaus}'),
                  ('Wohneinheiten im Haus', '${eck.einheiten}'),
                  ('Vergleichswert pro m² und Monat', euro(eck.vergleichswert)),
                ],
              ),
            ),
            const SizedBox(width: Mass.abstand16),
            Expanded(
              child: Kennzahlkarte(
                titel: 'Ergebnis',
                zeilen: [
                  ('Kosten gesamt (mein Anteil)', euro(e.kostenGesamt)),
                  ('davon nicht umlagefähig', euro(e.nichtUmlagefaehig)),
                  if (e.ergebnisLautVermieter case final lautVermieter?)
                    ('Laut Vermieter-Abrechnung', euroMitVorzeichen(lautVermieter)),
                  (
                    'Kosten pro m² und Monat',
                    [
                      euro(e.kostenProQmMonat),
                      if (eck.vergleichswert > 0)
                        e.ueberVergleichswert ? 'über Vergleichswert' : 'im Rahmen',
                    ].join(' · '),
                  ),
                  (
                    '§ 35a haushaltsnahe Dienstleistungen',
                    euro(e.summe35a(Paragraf35a.haushaltsnah)),
                  ),
                  ('§ 35a Handwerkerleistungen', euro(e.summe35a(Paragraf35a.handwerker))),
                  ('Steuerermäßigung daraus (ca.)', euro(e.steuerermaessigung)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Mass.abstand24),
        if (daten.positionen.isEmpty)
          Align(
            alignment: Alignment.topCenter,
            child: Leerzustand(
              icon: Icons.receipt_long_outlined,
              titel: 'Noch keine Kostenpositionen',
              erklaerung: 'Trage die Positionen deiner Abrechnung ein. Die üblichen Kostenarten '
                  'mit Umlageschlüssel kannst du als Vorlage anlegen und dann die Beträge '
                  'ergänzen.',
              aktion: 'Übliche Kostenarten anlegen',
              onAktion: ref.read(nebenkostenRepositoryProvider).standardkostenartenAnlegen,
            ),
          )
        else
          _Positionstabelle(
            daten: daten,
            onTap: (i) => zeige(KostenpositionDialog(bisher: daten.positionen[i])),
          ),
        const SizedBox(height: Mass.abstand24),
        const _Tippkarte(),
      ],
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Nebenkostenzeile“ mit Summenzeile.
class _Positionstabelle extends StatelessWidget {
  const _Positionstabelle({required this.daten, required this.onTap});

  final Nebenkostenuebersicht daten;

  /// Öffnet die Position mit diesem Index.
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    final e = daten.ergebnis;
    final n = daten.positionen.length;

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1000,
      spalten: const [
        Tabellenspalte('Kostenart'),
        Tabellenspalte('Kosten Haus', breite: 110, rechts: true),
        Tabellenspalte('Mein Anteil', breite: 110, rechts: true),
        Tabellenspalte('Vorjahr', breite: 100, rechts: true),
        Tabellenspalte('Veränderung', breite: 90, rechts: true),
        Tabellenspalte('§ 35a', breite: 120, rechts: true),
        Tabellenspalte('Prüfhinweis', breite: 190),
        Tabellenspalte('', breite: 20),
      ],
      // Unter den Positionen steht die Summenzeile.
      zeilen: n + 1,
      onTap: (i) {
        if (i < n) onTap(i);
      },
      zellen: (context, i) {
        if (i == n) {
          final vorjahr = e.vorjahrGesamt;
          return [
            Zweizeilig('Summe', n == 1 ? '1 Position' : '$n Positionen'),
            Text(euro(e.kostenHaus), style: betont),
            Text(euro(e.kostenGesamt), style: betont),
            Text(vorjahr == 0 ? '–' : euro(vorjahr), style: sekundaer),
            Text(
              _veraenderung(vorjahr == 0 ? null : e.kostenGesamt / vorjahr - 1),
              style: sekundaer,
            ),
            Text(
              euro(e.summe35a(Paragraf35a.haushaltsnah) + e.summe35a(Paragraf35a.handwerker)),
              style: betont,
            ),
            const SizedBox.shrink(),
            const SizedBox.shrink(),
          ];
        }
        final zeile = daten.positionen[i];
        final p = e.positionen[i];
        final vorjahr = zeile.vorjahrAnteil;
        final (typ, hinweis) = switch (p.hinweis) {
          Pruefhinweis.ok => (StatusTyp.positiv, 'In Ordnung'),
          Pruefhinweis.nichtUmlagefaehig => (StatusTyp.kritisch, 'Nicht umlagefähig'),
          Pruefhinweis.starkGestiegen => (
              StatusTyp.warnung,
              '+${(p.veraenderung! * 100).round()} % ggü. Vorjahr',
            ),
        };
        return [
          Zweizeilig(
            zeile.kostenart,
            [if (zeile.betrkv.isNotEmpty) zeile.betrkv, zeile.schluessel].join(' · '),
          ),
          Text(euro(zeile.kostenHaus), style: primaer),
          Text(euro(p.meinAnteil), style: betont),
          Text(vorjahr == null ? '–' : euro(vorjahr), style: sekundaer),
          Text(_veraenderung(p.veraenderung), style: sekundaer),
          if (p.position.art35a == Paragraf35a.keine)
            Text('–', style: sekundaer)
          else
            Zweizeilig(p.position.art35a.bezeichnung, euro(p.betrag35a), rechts: true),
          StatusChip(typ: typ, text: hinweis),
          const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}

/// Figma: „Karte · Prüftipps“ – worauf bei einer Abrechnung zu achten ist.
class _Tippkarte extends StatelessWidget {
  const _Tippkarte();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Prüftipps', style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer)),
            const SizedBox(height: Mass.abstand8),
            for (final tipp in _pruefTipps)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '• $tipp',
                  style: text.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
