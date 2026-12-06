import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../../domain/termine/termine.dart';
import '../design/tokens.dart';
import '../shell/modul.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/kennzahlen.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/suche_und_filter.dart';
import 'benachrichtigungen_anbieter.dart';
import 'benachrichtigungen_dialog.dart';
import 'termin_dialog.dart';
import 'termine_anbieter.dart';

enum _Filter {
  alle('Alle'),
  dringend('Dringend'),
  bald('Bald'),
  geplant('Geplant'),

  /// Alle eigenen Termine – auch solche außerhalb der Vorschau.
  eigene('Eigene Termine');

  const _Filter(this.bezeichnung);
  final String bezeichnung;

  bool passt(Termin t) => switch (this) {
        _Filter.alle || _Filter.eigene => true,
        _Filter.dringend => t.dringlichkeit == Dringlichkeit.ueberfaellig ||
            t.dringlichkeit == Dringlichkeit.dringend,
        _Filter.bald => t.dringlichkeit == Dringlichkeit.bald,
        _Filter.geplant => t.dringlichkeit == Dringlichkeit.geplant,
      };
}

/// Modul, in dem ein Termin entsteht und gepflegt wird; `null` bei eigenen
/// Terminen und bei Quellen, deren Modul es noch nicht gibt.
Modul? _modulVon(Terminquelle quelle) => switch (quelle) {
      Terminquelle.vertraege => Modul.vertraege,
      Terminquelle.zaehler || Terminquelle.nebenkosten => Modul.zaehler,
      Terminquelle.kredite => Modul.kredite,
      Terminquelle.sparziele => Modul.vermoegen,
      Terminquelle.abrechnungen => Modul.jahresplan,
      Terminquelle.baufinanzierung => Modul.baufinanzierung,
      _ => null,
    };

/// Farbe und Text des Status-Chips. Eigene Termine, die länger zurückliegen,
/// als die Vorschau zeigt, gelten als vergangen.
(StatusTyp, String) _status(Termin t) {
  if (t.tage < -rueckschauTage) return (StatusTyp.neutral, 'Vergangen');
  return switch (t.dringlichkeit) {
    Dringlichkeit.ueberfaellig => (StatusTyp.kritisch, 'Überfällig'),
    Dringlichkeit.dringend => (StatusTyp.warnung, 'Dringend'),
    Dringlichkeit.bald => (StatusTyp.info, 'Bald'),
    Dringlichkeit.geplant => (StatusTyp.neutral, 'Geplant'),
  };
}

String _monateText(int monate) => monate == 1 ? '1 Monat' : '$monate Monate';

/// Modul Termine & Fristen nach dem gleichnamigen Figma-Screen: alle Fristen
/// der anderen Module und eigene Termine in einer Liste nach Datum.
class TermineScreen extends ConsumerStatefulWidget {
  const TermineScreen({super.key, required this.onModulOeffnen});

  /// Wechselt in das Modul, aus dem ein Termin stammt.
  final ValueChanged<Modul> onModulOeffnen;

  @override
  ConsumerState<TermineScreen> createState() => _TermineScreenState();
}

class _TermineScreenState extends ConsumerState<TermineScreen> {
  final _suche = TextEditingController();
  final _suchfokus = FocusNode();
  _Filter _filter = _Filter.alle;

  /// Solange die Auswahl der Vorschau offen ist, wirken die Kürzel nicht. Ein
  /// schlichtes Feld: Die Auswahl meldet sich auch mitten im Aufbau, und an der
  /// Seite ändert sich dadurch nichts.
  bool _vorschauOffen = false;

  @override
  void dispose() {
    _suche.dispose();
    _suchfokus.dispose();
    super.dispose();
  }

  void _neu() {
    if (!_vorschauOffen) _bearbeiten();
  }

  void _zurSuche() {
    if (_vorschauOffen) return;
    _suchfokus.requestFocus();
    _suche.selection = TextSelection(baseOffset: 0, extentOffset: _suche.text.length);
  }

  Future<void> _bearbeiten([TerminZeile? termin]) async {
    final datum = await showDialog<DateTime>(
      context: context,
      builder: (_) => TerminDialog(bisher: termin),
    );
    if (datum == null || !mounted) return;
    final vorschau = ref.read(terminVorschauProvider);
    final sichtbar = vorschau != null &&
        inVorschau(datum, stichtag: ref.read(stichtagProvider), horizontMonate: vorschau);
    // Ein Termin außerhalb der Vorschau stünde sonst nirgends in der Liste.
    if (!sichtbar) setState(() => _filter = _Filter.eigene);
  }

  void _oeffnen(Termin termin, List<TerminZeile> eigene) {
    final id = termin.eintrag.eigenerTerminId;
    if (id != null) {
      _bearbeiten(eigene.where((t) => t.id == id).firstOrNull);
      return;
    }
    final modul = _modulVon(termin.eintrag.quelle);
    if (modul != null) widget.onModulOeffnen(modul);
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(terminlisteProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (fehler, _) =>
              Center(child: Text('Termine konnten nicht geladen werden: $fehler')),
          data: (liste) =>
              _inhalt(liste, ref.watch(eigeneTermineProvider).value ?? const <TerminZeile>[]),
        );
  }

  Widget _inhalt(Terminliste liste, List<TerminZeile> eigene) {
    final stichtag = ref.watch(stichtagProvider);
    final vorschau = ref.watch(terminVorschauProvider)!;
    final ueberfaellig = liste.anzahl(Dringlichkeit.ueberfaellig);
    final naechster = liste.naechster;
    final anzahl = liste.termine.length;
    final erinnert = ref.watch(erinnerungseinstellungenProvider)?.aktiv ?? true;

    final basis = _filter == _Filter.eigene
        ? [
            for (final t in eigene)
              Termin(
                eintrag: Termineintrag.eigener(
                  id: t.id,
                  datum: t.datum,
                  termin: t.termin,
                  bereich: t.bereich,
                ),
                datum: t.datum,
                tage: tageZwischen(stichtag, t.datum),
              ),
          ]
        : liste.termine;
    final suchtext = _suche.text.trim().toLowerCase();
    final sichtbar = [
      for (final t in basis)
        if (_filter.passt(t) &&
            (suchtext.isEmpty ||
                t.eintrag.bezeichnung.toLowerCase().contains(suchtext) ||
                t.eintrag.bereich.toLowerCase().contains(suchtext)))
          t,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Modulkuerzel(
            onNeu: _neu,
            onSuchen: liste.termine.isEmpty && eigene.isEmpty ? null : _zurSuche,
            child: Modulkopf(
              titel: 'Termine & Fristen',
              untertitel: '${anzahl == 1 ? '1 Termin' : '$anzahl Termine und Fristen'} aus '
                  'Verträgen, Zählern, Krediten, Sparzielen, Abrechnungen und eigenen Einträgen',
              aktionen: [
                _Vorschauwahl(
                  monate: vorschau,
                  onGewaehlt: (monate) => ref
                      .read(datenbankProvider)
                      .setzeEinstellung(Einstellung.terminVorschauMonate, '$monate'),
                  onOffen: (offen) => _vorschauOffen = offen,
                ),
                IconButton.outlined(
                  tooltip: 'Benachrichtigungen',
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const BenachrichtigungenDialog(),
                  ),
                  style: IconButton.styleFrom(
                    fixedSize: const Size(40, 40),
                    foregroundColor: AppFarben.primaer,
                    side: const BorderSide(color: AppFarben.rahmenStark),
                  ),
                  // Die einfache Glocke steht schon für das Modul selbst.
                  icon: Icon(
                    erinnert
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                    size: 20,
                  ),
                ),
                FilledButton.icon(
                  onPressed: _bearbeiten,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Neuer Termin'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Mass.abstand24),
          if (liste.termine.isEmpty && eigene.isEmpty)
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: Leerzustand(
                  icon: Icons.notifications_outlined,
                  titel: 'Noch keine Termine',
                  erklaerung: 'Kündigungsfristen, letzte Kreditraten, Sparziele und Abrechnungen '
                      'erscheinen hier von selbst, sobald sie erfasst sind. Eigene Termine wie '
                      'TÜV oder Ausweis trägst du selbst ein.',
                  aktion: 'Neuer Termin',
                  onAktion: _bearbeiten,
                ),
              ),
            )
          else ...[
            Row(
              children: [
                for (final (i, (bezeichnung, wert, zusatz)) in [
                  (
                    'Dringend',
                    '${liste.dringend}',
                    ueberfaellig == 0
                        ? 'in den nächsten 30 Tagen'
                        : 'davon $ueberfaellig überfällig',
                  ),
                  ('Bald', '${liste.bald}', 'in 31 bis 90 Tagen'),
                  ('Geplant', '${liste.geplant}', 'später als 90 Tage'),
                  (
                    'Nächster Termin',
                    naechster == null ? '–' : datumText(naechster.datum),
                    naechster?.eintrag.bezeichnung ?? 'kein Termin in der Vorschau',
                  ),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: Mass.abstand16),
                  Expanded(child: KpiKarte(bezeichnung: bezeichnung, wert: wert, zusatz: zusatz)),
                ],
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            Wrap(
              spacing: Mass.abstand8,
              runSpacing: Mass.abstand8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Suchfeld(
                  controller: _suche,
                  focusNode: _suchfokus,
                  hinweis: 'Termin oder Bereich suchen',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(width: Mass.abstand8),
                for (final f in _Filter.values)
                  AuswahlChip(
                    text: f.bezeichnung,
                    ausgewaehlt: f == _filter,
                    onTap: () => setState(() => _filter = f),
                  ),
              ],
            ),
            const SizedBox(height: Mass.abstand24),
            Expanded(
              child: _Termintabelle(
                termine: sichtbar,
                leerText: _filter == _Filter.eigene && eigene.isEmpty
                    ? 'Noch keine eigenen Termine.'
                    : 'Keine Termine für diese Auswahl.',
                onTap: (termin) => _oeffnen(termin, eigene),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Figma: „Auswahl · Vorschau“ – legt fest, wie weit die Liste vorausschaut.
class _Vorschauwahl extends StatelessWidget {
  const _Vorschauwahl({required this.monate, required this.onGewaehlt, required this.onOffen});

  final int monate;
  final ValueChanged<int> onGewaehlt;

  /// Meldet, ob die Auswahl gerade aufgeklappt ist. Sie ist keine eigene Seite,
  /// deshalb hält die Prüfung auf offene Dialoge die Kürzel hier nicht auf.
  final ValueChanged<bool> onOffen;

  static const _auswahl = [3, 6, 12, 24, 36];

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      onOpen: () => onOffen(true),
      onClose: () => onOffen(false),
      builder: (context, menue, _) => OutlinedButton.icon(
        onPressed: () => menue.isOpen ? menue.close() : menue.open(),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
        label: Text('Vorschau: ${_monateText(monate)}'),
      ),
      menuChildren: [
        // Ein anderswo gesetzter Wert bleibt wählbar.
        for (final m in {..._auswahl, monate}.toList()..sort())
          MenuItemButton(onPressed: () => onGewaehlt(m), child: Text(_monateText(m))),
      ],
    );
  }
}

/// Tabelle nach dem Figma-Baustein „Tabelle/Terminzeile“.
class _Termintabelle extends StatelessWidget {
  const _Termintabelle({required this.termine, required this.leerText, required this.onTap});

  final List<Termin> termine;
  final String leerText;
  final ValueChanged<Termin> onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final primaer = text.bodyMedium?.copyWith(color: AppFarben.textPrimaer);
    final sekundaer = text.bodyMedium?.copyWith(color: AppFarben.textSekundaer);
    final betont = text.labelLarge?.copyWith(color: AppFarben.textPrimaer);

    return Datentabelle(
      zeilenhoehe: 48,
      mindestbreite: 880,
      leerText: leerText,
      spalten: const [
        Tabellenspalte('Datum', breite: 100),
        Tabellenspalte('Termin / Frist'),
        Tabellenspalte('Bereich', breite: 170),
        Tabellenspalte('Fällig', breite: 120),
        Tabellenspalte('Status', breite: 130),
        Tabellenspalte('', breite: 20),
      ],
      zeilen: termine.length,
      onTap: (i) => onTap(termine[i]),
      zellen: (context, i) {
        final t = termine[i];
        final (typ, status) = _status(t);
        return [
          Text(datumText(t.datum), style: primaer),
          Text(t.eintrag.bezeichnung, maxLines: 1, overflow: TextOverflow.ellipsis, style: betont),
          Text(t.eintrag.bereich, maxLines: 1, overflow: TextOverflow.ellipsis, style: sekundaer),
          Text(faelligText(t.tage), style: sekundaer),
          StatusChip(typ: typ, text: status),
          // Der Pfeil führt in das Modul, aus dem der Termin stammt.
          if (_modulVon(t.eintrag.quelle) == null)
            const SizedBox.shrink()
          else
            const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ];
      },
    );
  }
}
