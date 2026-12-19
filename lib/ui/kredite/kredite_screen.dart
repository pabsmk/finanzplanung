import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/modulkopf.dart';
import '../widgets/planjahrfehler.dart';
import '../widgets/status_chip.dart';
import 'kredit_detail.dart';
import 'kredit_dialog.dart';
import 'kredit_status.dart';
import 'kredite_anbieter.dart';
import 'kreditzahlung_dialog.dart';

/// Modul Kredite & Tilgungsplan: Übersicht aller Kredite (Figma-Screen
/// „Kredite“) und, nach Klick auf eine Zeile, die Detailansicht mit
/// Tilgungsplan (Figma-Screen „Kredit · Detail“).
class KrediteScreen extends ConsumerStatefulWidget {
  const KrediteScreen({super.key});

  @override
  ConsumerState<KrediteScreen> createState() => _KrediteScreenState();
}

class _KrediteScreenState extends ConsumerState<KrediteScreen> {
  /// id des Kredits, dessen Detailansicht offen ist.
  int? _geoeffnet;

  void _kreditBearbeiten(List<KreditMitStand> alle, [KreditMitStand? kredit]) {
    showDialog<void>(
      context: context,
      builder: (_) => KreditDialog(
        bisher: kredit?.zeile,
        vergebeneNamen: {
          for (final k in alle)
            if (k.zeile.id != kredit?.zeile.id) k.zeile.name,
        },
      ),
    );
  }

  void _zahlungErfassen(List<KreditMitStand> alle, [KreditMitStand? kredit]) {
    showDialog<void>(
      context: context,
      builder: (_) => KreditzahlungDialog(kredite: alle, vorauswahl: kredit),
    );
  }

  void _zahlungBearbeiten(List<KreditMitStand> alle, ZahlungZeile zeile) {
    showDialog<void>(
      context: context,
      builder: (_) => KreditzahlungDialog(kredite: alle, bisher: zeile),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(kredituebersichtProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) => fehler is PlanjahrUnlesbar
              ? _Planjahrseite(fehler: fehler)
              : Center(child: Text('Kredite konnten nicht geladen werden: $fehler')),
          data: (alle) {
            // Wird der geöffnete Kredit gelöscht, erscheint wieder die Übersicht.
            final offen = alle.where((k) => k.zeile.id == _geoeffnet).firstOrNull;
            if (offen != null) {
              return KreditDetail(
                kredit: offen,
                onZurueck: () => setState(() => _geoeffnet = null),
                onBearbeiten: () => _kreditBearbeiten(alle, offen),
                onZahlung: () => _zahlungErfassen(alle, offen),
                onZahlungBearbeiten: (zeile) => _zahlungBearbeiten(alle, zeile),
              );
            }
            return _Uebersicht(
              kredite: alle,
              onOeffnen: (k) => setState(() => _geoeffnet = k.zeile.id),
              onNeu: () => _kreditBearbeiten(alle),
              onZahlung: () => _zahlungErfassen(alle),
            );
          },
        );
  }
}

/// Ohne lesbares Planjahr bleibt der Kopf stehen, aber nichts lässt sich
/// anlegen; auch Strg+N tut dann nichts.
class _Planjahrseite extends StatelessWidget {
  const _Planjahrseite({required this.fehler});

  final PlanjahrUnlesbar fehler;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            child: Modulkopf(
              titel: 'Kredite & Tilgungsplan',
              untertitel: '',
              aktionen: [
                const OutlinedButton(onPressed: null, child: Text('Zahlung erfassen')),
                FilledButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neuer Kredit'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          Planjahrfehler(fehler: fehler),
        ],
      ),
    );
  }
}

class _Uebersicht extends ConsumerWidget {
  const _Uebersicht({
    required this.kredite,
    required this.onOeffnen,
    required this.onNeu,
    required this.onZahlung,
  });

  final List<KreditMitStand> kredite;
  final ValueChanged<KreditMitStand> onOeffnen;
  final VoidCallback onNeu;
  final VoidCallback onZahlung;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final namen = ref.watch(personennamenProvider);
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);
    // Die Aufteilung ist nur interessant, wenn ein Kredit geteilt wird.
    final geteilt = kredite.any((k) => k.zeile.anteilPerson1 < 1);

    String paar(String a, String b) => '$a / $b';

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: onNeu,
            child: Modulkopf(
              titel: 'Kredite & Tilgungsplan',
              untertitel: krediteZusammenfassung(kredite),
              aktionen: [
                OutlinedButton(
                  onPressed: kredite.isEmpty ? null : onZahlung,
                  child: const Text('Zahlung erfassen'),
                ),
                FilledButton.icon(
                  onPressed: onNeu,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neuer Kredit'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          if (kredite.isEmpty)
            Center(
              child: Leerzustand(
                icon: Icons.credit_card_outlined,
                titel: 'Noch keine Kredite',
                erklaerung: 'Lege einen Kredit an, um Rate, Restschuld und Tilgungsplan zu sehen '
                    'und Zahlungen gegen den Plan zu prüfen.',
                aktion: 'Neuer Kredit',
                onAktion: onNeu,
              ),
            )
          else ...[
            Datentabelle(
              rollend: false,
              spalten: const [
                Tabellenspalte('Kredit'),
                Tabellenspalte('Rate', breite: 100, rechts: true),
                Tabellenspalte('Restschuld', breite: 120, rechts: true),
                Tabellenspalte('Getilgt', breite: 72, rechts: true),
                Tabellenspalte('Voraussichtl. Ende', breite: 120),
                Tabellenspalte('Zahlungsstatus', breite: 230),
                Tabellenspalte('', breite: 20),
              ],
              zeilen: kredite.length,
              onTap: (i) => onOeffnen(kredite[i]),
              zellen: (context, i) {
                final k = kredite[i];
                final (typ, chiptext) = zahlungsstatusChip(k.stand);
                final ende = k.stand.voraussichtlichesEnde;
                return [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(k.zeile.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
                      if (k.zeile.bank.isNotEmpty)
                        Text(
                          k.zeile.bank,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                        ),
                    ],
                  ),
                  Text(euro(k.stand.monatsrate), style: betont),
                  Text(euro(k.stand.restschuldIst), style: betont),
                  Text(prozent(k.stand.getilgt), style: sekundaer),
                  Text(ende == null ? '–' : datumText(ende), style: primaer),
                  StatusChip(typ: typ, text: chiptext),
                  const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
                ];
              },
            ),
            if (geteilt) ...[
              const SizedBox(height: Mass.abstand24),
              Datentabelle(
                rollend: false,
                zeilenhoehe: 48,
                kopf: Padding(
                  padding: const EdgeInsets.all(Mass.abstand20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Aufteilung nach Personen',
                        style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                      ),
                      const SizedBox(height: Mass.abstand4),
                      Text(
                        'Gemeinsame Zahlungen werden nach Anteil aufgeteilt. '
                        'Werte jeweils ${paar(namen.$1, namen.$2)}.',
                        style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
                      ),
                    ],
                  ),
                ),
                spalten: const [
                  Tabellenspalte('Kredit'),
                  Tabellenspalte('Anteil', breite: 120),
                  Tabellenspalte('Rate pro Monat', breite: 190),
                  Tabellenspalte('Getilgt bisher', breite: 210),
                  Tabellenspalte('Ausgleich', breite: 270),
                ],
                zeilen: kredite.length,
                zellen: (context, i) {
                  final k = kredite[i];
                  final a = k.aufteilung;
                  final (typ, chiptext) = ausgleichChip(a, namen);
                  return [
                    Text(k.zeile.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
                    Text(paar(prozent(a.anteil1), prozent(a.anteil2)), style: sekundaer),
                    Text(paar(euro(a.rate1), euro(a.rate2)), style: primaer),
                    Text(paar(euro(a.getilgt1), euro(a.getilgt2)), style: primaer),
                    StatusChip(typ: typ, text: chiptext),
                  ];
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}
