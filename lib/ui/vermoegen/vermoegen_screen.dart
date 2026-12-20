import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/runden.dart' as excel;
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/vermoegen/jahresendstand.dart';
import '../../domain/vermoegen/sparziele.dart';
import '../../domain/vermoegen/vermoegen.dart';
import '../design/tokens.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/anteilskarte.dart';
import '../widgets/datentabelle.dart';
import '../widgets/detailzeile.dart';
import '../widgets/fortschrittsbalken.dart';
import '../widgets/hinweisband.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import '../widgets/zweizeilig.dart';
import 'vermoegen_anbieter.dart';
import 'vermoegen_dialoge.dart';

enum _Bereich {
  vermoegen('Vermögen', 'Neue Position'),
  sparziele('Sparziele', 'Neues Sparziel');

  const _Bereich(this.bezeichnung, this.neu);
  final String bezeichnung;

  /// Beschriftung des Buttons im Kopf.
  final String neu;
}

/// Farbe und Text des Status-Chips eines Sparziels.
(StatusTyp, String) _status(Sparzielstatus status) => switch (status) {
      Sparzielstatus.erreicht => (StatusTyp.positiv, 'Erreicht'),
      Sparzielstatus.imPlan => (StatusTyp.positiv, 'Im Plan'),
      Sparzielstatus.rateZuNiedrig => (StatusTyp.warnung, 'Rate zu niedrig'),
    };

/// Vier Kennzahlen nebeneinander (Figma: „Kennzahlen“).
Widget _kennzahlen(List<(String, String, String)> werte) => Row(
      children: [
        for (final (i, (bezeichnung, wert, zusatz)) in werte.indexed) ...[
          if (i > 0) const SizedBox(width: Mass.abstand16),
          Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
        ],
      ],
    );

/// Modul Vermögen & Sparziele nach den Figma-Screens „Vermögen & Sparziele · …“.
class VermoegenScreen extends ConsumerStatefulWidget {
  const VermoegenScreen({super.key});

  @override
  ConsumerState<VermoegenScreen> createState() => _VermoegenScreenState();
}

class _VermoegenScreenState extends ConsumerState<VermoegenScreen> {
  _Bereich _bereich = _Bereich.vermoegen;

  void _zeige(Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

  void _neu() =>
      _zeige(_bereich == _Bereich.vermoegen ? const PositionDialog() : const SparzielDialog());

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: _neu,
            child: Modulkopf(
              titel: 'Vermögen & Sparziele',
              untertitel: 'Konten, Depots und Sachwerte, Notgroschen und Sparziele',
              aktionen: [
                FilledButton.icon(
                  onPressed: _neu,
                  icon: const Icon(Icons.add, size: 20),
                  label: Text(_bereich.neu),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          ..._jahresende(),
          ...switch (_bereich) {
            _Bereich.vermoegen => _vermoegen(),
            _Bereich.sparziele => _sparziele(),
          },
        ],
      ),
    );
  }

  /// Erinnerung an den Stand zum 31.12. des Planjahrs, über den Kennzahlen
  /// beider Bereiche.
  List<Widget> _jahresende() {
    final j = ref.watch(jahresendstandProvider);
    final planjahr = j.planjahr;
    final dezember = j.dezemberstand;
    final (String text, String aktion, Widget dialog)? band = switch (j.lage) {
      Jahresendlage.festhalten when planjahr != null => (
          'Jahresende $planjahr: Für den 31.12. ist noch kein Stand festgehalten. Trag die '
              'Stände deiner Konten und Depots vom Jahresende ein und halte ihn fest.',
          'Stand zum 31.12. festhalten',
          StandDialog(monat: jahresende(planjahr)),
        ),
      Jahresendlage.pruefen when dezember != null => (
          'Die App hat den Stand zum ${datumText(dezember.monat)} am '
              '${datumText(dezember.automatischAm!)} selbst festgehalten. Prüfe die Werte gegen '
              'deine Auszüge, bevor du das Jahr abschließt.',
          'Stand prüfen',
          StandDialog.bearbeiten(dezember),
        ),
      _ => null,
    };
    if (band == null) return const [];
    final (text, aktion, dialog) = band;
    return [
      Hinweisband(
        typ: StatusTyp.warnung,
        text: text,
        aktion: aktion,
        onAktion: () => _zeige(dialog),
      ),
      const SizedBox(height: Mass.abstand24),
    ];
  }

  /// Umschalter zwischen den beiden Bereichen, unter den Kennzahlen.
  List<Widget> _bereichswahl() => [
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
      ];

  Widget _laedt(AsyncValue<Object?> wert) => Padding(
        padding: const EdgeInsets.all(Mass.abstand32),
        child: Center(
          child: wert.hasError
              ? Text('Die Daten konnten nicht geladen werden: ${wert.error}')
              : const CircularProgressIndicator(),
        ),
      );

  List<Widget> _vermoegen() {
    final uebersicht = ref.watch(vermoegensuebersichtProvider);
    final positionen = ref.watch(vermoegenspositionenProvider).value;
    final staende = ref.watch(vermoegensstaendeProvider).value;
    if (!uebersicht.hasValue || positionen == null || staende == null) return [_laedt(uebersicht)];
    final u = uebersicht.requireValue;

    return [
      _kennzahlen([
        ('Gesamtvermögen', euro(u.gesamt), 'davon liquide ${euro(u.liquide)}'),
        ('Verbindlichkeiten', euro(u.verbindlichkeiten), 'Restschuld der Kredite'),
        ('Nettovermögen', euro(u.netto), 'Vermögen minus Schulden'),
        (
          'Notgroschen',
          euro(u.notgroschen),
          'reicht für ${zahlKurz(excel.round(u.reichweiteMonate, 1))} von '
              '${zahlKurz(u.notgroschenMonate)} Monaten',
        ),
      ]),
      ..._bereichswahl(),
      _Positionstabelle(
        positionen: positionen,
        // Solange die Konten laden, steht die Tabelle ohne Hinweis da.
        neuer: ref.watch(kontostandNeuerProvider).value ?? const {},
        onTap: (p) => _zeige(PositionDialog(bisher: p)),
      ),
      const SizedBox(height: Mass.abstand24),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Anteilskarte(
              titel: 'Vermögen nach Art',
              leerText: 'Noch keine Positionen erfasst.',
              zeilen: [for (final a in u.nachArt) (name: a.art, betrag: a.stand)],
            ),
          ),
          const SizedBox(width: Mass.abstand16),
          Expanded(child: _verlauf(u, staende)),
        ],
      ),
    ];
  }

  /// Figma: „Karte · Vermögensverlauf“ – oben der heutige Stand, darunter die
  /// festgehaltenen Monatsenden.
  Widget _verlauf(Vermoegensuebersicht u, List<VermoegensstandZeile> staende) {
    final text = Theme.of(context).textTheme;
    String werte(double vermoegen, double schulden) =>
        'Vermögen ${euro(vermoegen)} · Schulden ${euro(schulden)}';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: Mass.abstand20, vertical: Mass.abstand16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Vermögensverlauf',
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _zeige(
                    StandDialog(monat: vorgeschlagenesMonatsende(ref.read(stichtagProvider))),
                  ),
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Stand festhalten'),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppFarben.rahmenStandard),
          Detailzeile(
            titel: 'Heute',
            beschreibung: werte(u.gesamt, u.verbindlichkeiten),
            wert: euro(u.netto),
            letzte: staende.isEmpty,
          ),
          for (final (i, s) in staende.indexed)
            Detailzeile(
              titel: monatLang(s.monat),
              beschreibung: werte(s.vermoegen, s.schulden),
              wert: euro(s.vermoegen - s.schulden),
              letzte: i == staende.length - 1,
              status: s.automatischAm == null
                  ? null
                  : const StatusChip(typ: StatusTyp.warnung, text: 'automatisch'),
              onTap: () => _zeige(StandDialog.bearbeiten(s)),
            ),
        ],
      ),
    );
  }

  List<Widget> _sparziele() {
    final uebersicht = ref.watch(sparzieluebersichtProvider);
    if (!uebersicht.hasValue) return [_laedt(uebersicht)];
    final (:ziele, :plan) = uebersicht.requireValue;

    return [
      _kennzahlen([
        ('Ø frei verfügbar', euro(plan.freiMonat), 'pro Monat laut Jahresplan'),
        ('Geplante Sparraten', euro(plan.summeGeplant), 'nötig wären ${euro(plan.summeBenoetigt)}'),
        ('Verbleibt', euro(plan.verbleibt), 'nach den geplanten Raten'),
        ('Gesamtfortschritt', prozent(plan.gesamtfortschritt), 'aller Zielbeträge'),
      ]),
      ..._bereichswahl(),
      _Sparzieltabelle(ziele: ziele, onTap: (z) => _zeige(SparzielDialog(bisher: z.ziel))),
    ];
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Vermögenszeile“. Kennt das
/// verknüpfte Konto einer Position einen neueren Stand laut Bank, steht unter
/// „Stand per“ „Kontostand neuer“ mit diesem Stand als Tooltip.
class _Positionstabelle extends StatelessWidget {
  const _Positionstabelle({required this.positionen, required this.neuer, required this.onTap});

  final List<VermoegenZeile> positionen;

  /// Je Positions-id der neuere Stand laut Bank (siehe [kontostandNeuerProvider]).
  final Map<int, StandLautBank> neuer;
  final ValueChanged<VermoegenZeile> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 960,
      leerText: 'Noch keine Vermögenspositionen erfasst.',
      spalten: [
        const Tabellenspalte('Position'),
        const Tabellenspalte('Art', breite: 150),
        const Tabellenspalte('Stand', breite: 120, rechts: true),
        // Nur mit dem Hinweis „Kontostand neuer“ breiter, denn in 96 passt er
        // nicht ganz; ohne ihn bleibt die Tabelle, wie sie war.
        Tabellenspalte('Stand per', breite: neuer.isEmpty ? 96 : 112),
        const Tabellenspalte('Liquide', breite: 90),
        const Tabellenspalte('Notiz', breite: 220),
        const Tabellenspalte('', breite: 20),
      ],
      zeilen: positionen.length,
      onTap: (i) => onTap(positionen[i]),
      zellen: (context, i) {
        final p = positionen[i];
        final standPer = p.standPer;
        final datum = Text(
          standPer == null ? '–' : datumText(standPer),
          style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
        );
        final bank = neuer[p.id];
        return [
          Zweizeilig(p.bezeichnung, p.institut),
          Text(p.art, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          Text(euro(p.stand), style: text.labelLarge?.copyWith(color: AppFarben.textPrimaer)),
          if (bank == null)
            datum
          else
            // Wie eine zweizeilige Zelle; der Tooltip gehört nur zum Hinweis.
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                datum,
                Tooltip(
                  message: standLautBankText(bank),
                  child: Text(
                    'Kontostand neuer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: AppFarben.statusWarnung),
                  ),
                ),
              ],
            ),
          StatusChip(
            typ: p.liquide ? StatusTyp.positiv : StatusTyp.neutral,
            text: p.liquide ? 'Ja' : 'Nein',
          ),
          Text(p.notiz, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Sparzielzeile“.
class _Sparzieltabelle extends StatelessWidget {
  const _Sparzieltabelle({required this.ziele, required this.onTap});

  final List<SparzielMitStand> ziele;
  final ValueChanged<SparzielMitStand> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);

    return Datentabelle(
      rollend: false,
      zeilenhoehe: 56,
      mindestbreite: 1000,
      leerText: 'Noch keine Sparziele erfasst.',
      spalten: const [
        Tabellenspalte('Sparziel'),
        Tabellenspalte('Ziel', breite: 120, rechts: true),
        Tabellenspalte('Gespart', breite: 130, rechts: true),
        Tabellenspalte('Fortschritt', breite: 130),
        Tabellenspalte('Rate', breite: 120, rechts: true),
        Tabellenspalte('Erreicht', breite: 100),
        Tabellenspalte('Status', breite: 140),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: ziele.length,
      onTap: (i) => onTap(ziele[i]),
      zellen: (context, i) {
        final (:ziel, :stand) = ziele[i];
        final (typ, statustext) = _status(stand.status);
        final zieldatum = ziel.zieldatum;
        final erreichtAm = stand.voraussichtlichErreicht;
        return [
          Zweizeilig(ziel.name, 'Priorität ${ziel.prioritaet}'),
          Zweizeilig(
            euro(ziel.zielbetrag),
            zieldatum == null ? 'ohne Datum' : 'bis ${datumText(zieldatum)}',
            rechts: true,
          ),
          Zweizeilig(
            euro(ziel.bereitsGespart),
            stand.fehlbetrag == 0 ? 'Ziel erreicht' : 'fehlen ${euro(stand.fehlbetrag)}',
            rechts: true,
          ),
          Row(
            children: [
              Expanded(child: Fortschrittsbalken(anteil: stand.fortschritt, farbe: typ.farbe)),
              const SizedBox(width: Mass.abstand8),
              SizedBox(
                width: 44,
                child: Text(
                  prozent(stand.fortschritt),
                  textAlign: TextAlign.right,
                  style: sekundaer,
                ),
              ),
            ],
          ),
          Zweizeilig(
            euro(ziel.geplanteRate),
            'nötig ${euro(stand.benoetigteRate)}',
            rechts: true,
          ),
          Text(
            switch (stand.status) {
              Sparzielstatus.erreicht => 'erreicht',
              _ => erreichtAm == null ? 'keine Rate' : datumText(erreichtAm),
            },
            style: text.bodyMedium?.copyWith(color: AppFarben.textPrimaer),
          ),
          StatusChip(typ: typ, text: statustext),
          const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}
