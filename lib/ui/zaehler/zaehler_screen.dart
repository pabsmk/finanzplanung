import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../domain/zaehler/zaehler.dart';
import '../design/tokens.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import 'nebenkosten_bereich.dart';
import 'nebenkosten_dialoge.dart';
import 'zaehler_anbieter.dart';
import 'zaehler_dialoge.dart';

const _monate = ['Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];

enum _Bereich {
  zaehler('Zähler', 'Neuer Zähler'),
  ablesungen('Ablesungen', 'Neue Ablesung'),
  nebenkosten('Nebenkosten', 'Neue Kostenart');

  const _Bereich(this.bezeichnung, this.neu);
  final String bezeichnung;

  /// Beschriftung des Buttons im Kopf.
  final String neu;
}

/// Farbe und Text des Status-Chips eines Zählers.
(StatusTyp, String) _status(Zaehlerstatus status) => switch (status) {
      Zaehlerstatus.keineAblesung => (StatusTyp.neutral, 'Noch keine Ablesung'),
      Zaehlerstatus.ablesungFaellig => (StatusTyp.info, 'Ablesung fällig'),
      Zaehlerstatus.ohnePrognose => (StatusTyp.neutral, 'Noch keine Prognose'),
      Zaehlerstatus.nachzahlung => (StatusTyp.warnung, 'Nachzahlung erwartet'),
      Zaehlerstatus.guthaben => (StatusTyp.positiv, 'Guthaben erwartet'),
    };

/// Menge mit Einheit, z. B. `46.585 kWh`; [ganz] rundet auf ganze Einheiten.
String _menge(double wert, String einheit, {bool ganz = false}) =>
    '${zahlKurz(ganz ? wert.roundToDouble() : wert)}${einheit.isEmpty ? '' : ' $einheit'}';

/// Modul Zähler & Nebenkosten nach den Figma-Screens „Zähler & Nebenkosten · …“:
/// Zähler mit Prognose, Ablesungen, Verbrauch je Monat und die Nebenkostenabrechnung.
class ZaehlerScreen extends ConsumerStatefulWidget {
  const ZaehlerScreen({super.key});

  @override
  ConsumerState<ZaehlerScreen> createState() => _ZaehlerScreenState();
}

class _ZaehlerScreenState extends ConsumerState<ZaehlerScreen> {
  _Bereich _bereich = _Bereich.zaehler;

  /// Zähler, dessen Ablesungen gezeigt werden; `null`: alle.
  int? _filter;

  void _zeige(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

  @override
  Widget build(BuildContext context) {
    return ref.watch(zaehleruebersichtProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Die Zähler konnten nicht geladen werden: $fehler')),
          data: _inhalt,
        );
  }

  Widget _inhalt(List<ZaehlerMitStand> zaehler) {
    final zeilen = [for (final z in zaehler) z.zeile];
    // Der Filter verweist auf einen Zähler, den es noch gibt.
    final filter = zeilen.any((z) => z.id == _filter) ? _filter : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkopf(
            titel: 'Zähler & Nebenkosten',
            untertitel: 'Zähler mit Tarifen und Ablesungen, Verbrauchsprognose und '
                'Nebenkostenabrechnung',
            aktionen: [
              FilledButton.icon(
                // Eine Ablesung braucht einen Zähler.
                onPressed: _bereich == _Bereich.ablesungen && zaehler.isEmpty
                    ? null
                    : () => _zeige(switch (_bereich) {
                          _Bereich.zaehler => const ZaehlerDialog(),
                          _Bereich.ablesungen =>
                            AblesungDialog(zaehler: zeilen, vorgabeZaehlerId: filter),
                          _Bereich.nebenkosten => const KostenpositionDialog(),
                        }),
                icon: const Icon(Icons.add, size: 20),
                label: Text(_bereich.neu),
              ),
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          if (_bereich == _Bereich.nebenkosten)
            const NebenkostenKennzahlen()
          else
            _kennzahlen(zaehler),
          const SizedBox(height: Mass.abstand24),
          Wrap(
            spacing: Mass.abstand8,
            children: [
              for (final b in _Bereich.values)
                AuswahlChip(
                  text: b.bezeichnung,
                  ausgewaehlt: b == _bereich,
                  onTap: () => setState(() => _bereich = b),
                ),
            ],
          ),
          const SizedBox(height: Mass.abstand24),
          ...switch (_bereich) {
            _Bereich.zaehler => [
                _Zaehlertabelle(
                  zaehler: zaehler,
                  onTap: (z) => _zeige(
                    ZaehlerDialog(bisher: z.zeile, ablesungen: z.ablesungen.length),
                  ),
                ),
                if (zaehler.isNotEmpty) ...[
                  const SizedBox(height: Mass.abstand24),
                  _Verbrauchstabelle(zaehler: zaehler, jahr: ref.watch(planjahrProvider)),
                ],
              ],
            _Bereich.ablesungen => [
                if (zaehler.length > 1) ...[
                  Wrap(
                    spacing: Mass.abstand8,
                    runSpacing: Mass.abstand8,
                    children: [
                      AuswahlChip(
                        text: 'Alle Zähler',
                        ausgewaehlt: filter == null,
                        onTap: () => setState(() => _filter = null),
                      ),
                      for (final z in zeilen)
                        AuswahlChip(
                          text: z.name,
                          ausgewaehlt: z.id == filter,
                          onTap: () => setState(() => _filter = z.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: Mass.abstand24),
                ],
                _Ablesungstabelle(
                  zaehler: [
                    for (final z in zaehler)
                      if (filter == null || z.zeile.id == filter) z,
                  ],
                  onTap: (a) => _zeige(AblesungDialog(zaehler: zeilen, bisher: a.zeile)),
                ),
              ],
            _Bereich.nebenkosten => [const NebenkostenBereich()],
          },
        ],
      ),
    );
  }

  /// Summen über alle Zähler und die nächste anstehende Ablesung.
  Widget _kennzahlen(List<ZaehlerMitStand> zaehler) {
    final stichtag = ref.watch(stichtagProvider);
    final mitPrognose = zaehler.where((z) => z.stand.prognoseJahreskosten != null).toList();
    final kosten = mitPrognose.fold<double>(0, (s, z) => s + z.stand.prognoseJahreskosten!);
    final ergebnis = mitPrognose.fold<double>(0, (s, z) => s + z.stand.prognoseErgebnis!);
    final mitTermin = zaehler.where((z) => z.stand.naechsteAblesung != null).toList()
      ..sort((a, b) => a.stand.naechsteAblesung!.compareTo(b.stand.naechsteAblesung!));
    final naechste = mitTermin.firstOrNull;

    return Row(
      children: [
        for (final (i, (bezeichnung, wert, zusatz)) in [
          (
            'Abschläge im Jahr',
            euro(zaehler.fold(0, (s, z) => s + z.stand.abschlaegeJahr)),
            zaehler.length == 1 ? '1 Zähler' : '${zaehler.length} Zähler',
          ),
          ('Kosten laut Prognose', euro(kosten), 'Verbrauch hochgerechnet'),
          (
            'Erwartetes Ergebnis',
            euroMitVorzeichen(ergebnis),
            mitPrognose.isEmpty
                ? 'noch keine Prognose'
                : ergebnis < 0
                    ? 'Nachzahlung'
                    : 'Guthaben',
          ),
          (
            'Nächste Ablesung',
            naechste == null ? '–' : datumText(naechste.stand.naechsteAblesung!),
            naechste == null
                ? 'noch keine Ablesung erfasst'
                : '${naechste.zeile.name}'
                    '${naechste.stand.naechsteAblesung!.isBefore(stichtag) ? ' · überfällig' : ''}',
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: Mass.abstand16),
          Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
        ],
      ],
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Zählerzeile“.
class _Zaehlertabelle extends StatelessWidget {
  const _Zaehlertabelle({required this.zaehler, required this.onTap});

  final List<ZaehlerMitStand> zaehler;
  final ValueChanged<ZaehlerMitStand> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1000,
      leerText: 'Noch keine Zähler erfasst.',
      spalten: const [
        Tabellenspalte('Zähler'),
        Tabellenspalte('Letzte Ablesung', breite: 130, rechts: true),
        Tabellenspalte('Verbrauch', breite: 130, rechts: true),
        Tabellenspalte('Kosten', breite: 160, rechts: true),
        Tabellenspalte('Ergebnis', breite: 110, rechts: true),
        Tabellenspalte('Status', breite: 170),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zaehler.length,
      onTap: (i) => onTap(zaehler[i]),
      zellen: (context, i) {
        final z = zaehler[i].zeile;
        final s = zaehler[i].stand;
        final (typ, statustext) = _status(s.status);
        final ergebnis = s.prognoseErgebnis;
        return [
          Zweizeilig(
            z.name,
            [z.medium, if (z.zaehlernummer.isNotEmpty) z.zaehlernummer].join(' · '),
          ),
          Zweizeilig(
            s.letzterStand == null ? '–' : _menge(s.letzterStand!, z.einheit),
            s.letzteAblesung == null ? 'noch keine' : 'am ${datumText(s.letzteAblesung!)}',
            rechts: true,
          ),
          Zweizeilig(
            s.prognoseJahresverbrauch == null
                ? '–'
                : _menge(s.prognoseJahresverbrauch!, z.einheit, ganz: true),
            'pro Jahr',
            rechts: true,
          ),
          Zweizeilig(
            s.prognoseJahreskosten == null ? '–' : euro(s.prognoseJahreskosten!),
            'Abschläge ${euro(s.abschlaegeJahr)}',
            rechts: true,
          ),
          Text(
            ergebnis == null ? '–' : euroMitVorzeichen(ergebnis),
            style: text.labelLarge?.copyWith(
              color: (ergebnis ?? 0) < 0 ? AppFarben.statusKritisch : AppFarben.textPrimaer,
            ),
          ),
          StatusChip(typ: typ, text: statustext),
          const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}

/// Verbrauch je Zähler und Monat des Planjahres (Blatt Verbrauchsanalyse).
class _Verbrauchstabelle extends StatelessWidget {
  const _Verbrauchstabelle({required this.zaehler, required this.jahr});

  final List<ZaehlerMitStand> zaehler;
  final int? jahr;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final normal = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    String wert(double v) => v == 0 ? '–' : zahlKurz(v.roundToDouble());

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
                'Verbrauch je Monat ${jahr ?? ''}',
                style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
              ),
            ),
            Text(
              'aus den Ablesungen · eine Ablesung am Ersten zählt zum Vormonat',
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ],
        ),
      ),
      spalten: [
        const Tabellenspalte('Zähler'),
        for (final monat in _monate) Tabellenspalte(monat, breite: 54, rechts: true),
        const Tabellenspalte('Summe', breite: 80, rechts: true),
        const Tabellenspalte('Kosten', breite: 60, rechts: true),
      ],
      zeilen: zaehler.length,
      zellen: (context, i) {
        final z = zaehler[i];
        final einheit = z.zeile.einheit;
        return [
          Text(
            einheit.isEmpty ? z.zeile.name : '${z.zeile.name} ($einheit)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: normal,
          ),
          for (final v in z.jahr.verbrauch) Text(wert(v), style: normal),
          Text(wert(z.jahr.summeVerbrauch), style: betont),
          Text(euroGanz(z.jahr.summeKosten), style: betont),
        ];
      },
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Ablesungszeile“, neueste zuerst.
class _Ablesungstabelle extends StatelessWidget {
  const _Ablesungstabelle({required this.zaehler, required this.onTap});

  final List<ZaehlerMitStand> zaehler;
  final ValueChanged<AblesungMitVerbrauch> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final zeilen = [
      for (final z in zaehler)
        for (final a in z.ablesungen) (zaehler: z.zeile, ablesung: a),
    ]..sort((a, b) {
        final nachDatum = b.ablesung.zeile.datum.compareTo(a.ablesung.zeile.datum);
        return nachDatum != 0 ? nachDatum : a.zaehler.id.compareTo(b.zaehler.id);
      });

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 48,
      mindestbreite: 1000,
      leerText: 'Noch keine Ablesungen erfasst.',
      spalten: const [
        Tabellenspalte('Datum', breite: 100),
        Tabellenspalte('Zähler'),
        Tabellenspalte('Zählerstand', breite: 130, rechts: true),
        Tabellenspalte('Verbrauch', breite: 120, rechts: true),
        Tabellenspalte('Tage', breite: 60, rechts: true),
        Tabellenspalte('Ø pro Tag', breite: 100, rechts: true),
        Tabellenspalte('Kosten', breite: 100, rechts: true),
        Tabellenspalte('Notiz', breite: 160),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: zeilen.length,
      onTap: (i) => onTap(zeilen[i].ablesung),
      zellen: (context, i) {
        final (:zaehler, :ablesung) = zeilen[i];
        final v = ablesung.verbrauch;
        final einheit = zaehler.einheit;
        return [
          Text(datumText(v.datum), style: sekundaer),
          Text(
            zaehler.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer),
          ),
          Text(_menge(v.stand, einheit), style: primaer),
          Text(v.verbrauch == null ? '–' : _menge(v.verbrauch!, einheit), style: primaer),
          Text(v.tage == null ? '–' : '${v.tage}', style: sekundaer),
          Text(v.proTag == null ? '–' : _menge(v.proTag!, einheit), style: sekundaer),
          Text(v.kosten == null ? '–' : euro(v.kosten!), style: primaer),
          Text(
            ablesung.zeile.notiz,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sekundaer,
          ),
          const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}
