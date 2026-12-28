import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../domain/dashboard/terminauswahl.dart';
import '../../domain/termine/termine.dart';
import '../design/tokens.dart';
import '../shell/modul.dart';
import '../termine/termin_dialog.dart';
import '../termine/termine_anbieter.dart';
import '../termine/terminstatus.dart';
import '../termine/terminziel.dart';
import '../termine/titelhinweis.dart';
import '../widgets/fokuszeile.dart';
import '../widgets/status_chip.dart';
import '../widgets/zweizeilig.dart';
import '../zaehler/zaehler_anbieter.dart' show zaehlerwohnungenProvider;

/// Figma: „Karte · Nächste Termine“ aus Zeilen des Bausteins
/// „Dashboard/Terminzeile“ – was überfällig ist oder in den nächsten 30 Tagen
/// ansteht, aufgefüllt mit den folgenden Terminen bis zu sechs Zeilen.
///
/// Die Karte liest die Terminliste selbst und wartet für sich: Lädt sie oder
/// hat sie einen Fehler, sagt die Karte das, und der Rest der Startseite
/// bleibt stehen. Sie nimmt die Breite, die sie bekommt, und ihre natürliche
/// Höhe. Abgehakt wird nur in der Terminliste; die Karte hat kein Häkchen.
class Terminkarte extends ConsumerWidget {
  const Terminkarte({
    super.key,
    required this.onModulOeffnen,
    required this.onAusgabenOeffnen,
    required this.onSteuerOeffnen,
    this.onBewilligungenOeffnen,
    this.onNebenkostenOeffnen,
  });

  /// Öffnet das Modul, in dem die Quelle eines Termins gepflegt wird, und
  /// „Termine & Fristen“ für „Alle Termine“ und die Fußzeile.
  final ValueChanged<Modul> onModulOeffnen;

  /// Öffnet „Einnahmen & Ausgaben“ im Reiter „Ausgaben“.
  final VoidCallback onAusgabenOeffnen;

  /// Öffnet das Modul „Steuer“ mit diesem Steuerjahr.
  final ValueChanged<int> onSteuerOeffnen;

  /// Öffnet „Zuschüsse“ an der Karte „Bewilligte Leistungen“; ohne öffnet
  /// [onModulOeffnen] das Modul am Anfang.
  final VoidCallback? onBewilligungenOeffnen;

  /// Öffnet „Zähler & Nebenkosten“ an der Abrechnung oder am Zähler; ohne öffnet
  /// [onModulOeffnen] das Modul am Anfang.
  final ValueChanged<Nebenkostenziel>? onNebenkostenOeffnen;

  /// Springt wie ein Klick in der Terminliste: Ein eigener Termin öffnet
  /// seinen Dialog, eine Ausgabe den Reiter „Ausgaben“, ein Termin der Steuer
  /// ihr Modul mit seinem Steuerjahr, ein Weiterantrag die Karte der bewilligten
  /// Leistungen, ein Termin der Zähler und Nebenkosten seinen Zähler oder seine
  /// Abrechnung, alles andere das Modul seiner Quelle.
  void _oeffnen(BuildContext context, WidgetRef ref, Termin termin) {
    final id = termin.eintrag.eigenerTerminId;
    if (id != null) {
      final zeile = ref.read(eigeneTermineProvider).value?.where((t) => t.id == id).firstOrNull;
      // Solange die eigenen Termine noch laden, gibt es nichts zu bearbeiten;
      // die Terminliste zeigt den Termin dann ebenso.
      if (zeile == null) {
        onModulOeffnen(Modul.termine);
      } else {
        showDialog<DateTime>(context: context, builder: (_) => TerminDialog(bisher: zeile));
      }
      return;
    }
    if (oeffnetAusgaben(termin.eintrag)) {
      onAusgabenOeffnen();
      return;
    }
    if (steuerjahrVon(termin.eintrag) case final jahr?) {
      onSteuerOeffnen(jahr);
      return;
    }
    final zurKarte = onBewilligungenOeffnen;
    if (zurKarte != null && oeffnetBewilligungen(termin.eintrag)) {
      zurKarte();
      return;
    }
    final zuNebenkosten = onNebenkostenOeffnen;
    if (zuNebenkosten != null) {
      final wohnungen = ref.read(zaehlerwohnungenProvider);
      final ziel = nebenkostenzielVon(termin.eintrag, wohnungen: wohnungen);
      if (ziel != null) {
        zuNebenkosten(ziel);
        return;
      }
    }
    final modul = modulFuer(termin.eintrag.quelle);
    if (modul != null) onModulOeffnen(modul);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final termine = ref.watch(terminlisteProvider);
    final vorschau = ref.watch(terminVorschauProvider);
    // Gelesen wird die Zeile erst beim Klick; so ist sie dann schon geladen.
    ref.watch(eigeneTermineProvider);
    ref.watch(zaehlerwohnungenProvider);
    final text = Theme.of(context).textTheme;
    void alle() => onModulOeffnen(Modul.termine);

    final List<Widget> inhalt;
    if (termine.hasError) {
      inhalt = [
        _Zustandszeile(
          text: 'Termine konnten nicht geladen werden.',
          fehler: fehlerKurz(termine.error!),
        ),
      ];
    } else if (!termine.hasValue) {
      // Kein Drehkreis: Die Karte bleibt ruhig, während der Rest schon steht.
      inhalt = const [_Zustandszeile(text: 'Termine werden geladen …')];
    } else {
      final auswahl = waehleTermine(termine.requireValue);
      final weitere = weitereText(auswahl);
      inhalt = [
        if (auswahl.zeilen.isEmpty) _Zustandszeile(text: _leerText(vorschau)),
        if (auswahl.nichtsDringendes)
          Padding(
            padding: const EdgeInsets.only(top: Mass.abstand4, bottom: Mass.abstand8),
            child: Text(
              'In den nächsten 30 Tagen steht nichts an.',
              style: text.bodySmall?.copyWith(color: AppFarben.textSekundaer),
            ),
          ),
        for (final t in auswahl.zeilen)
          _Terminzeile(termin: t, onTap: () => _oeffnen(context, ref, t)),
        if (weitere != null) ...[
          const SizedBox(height: Mass.abstand8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: alle, child: Text(weitere)),
          ),
        ],
      ];
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Mass.abstand20),
        child: Column(
          // Natürliche Höhe, auch wenn die Spalte darum mehr Platz ließe.
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Nächste Termine',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(color: AppFarben.textPrimaer),
                  ),
                ),
                TextButton.icon(
                  onPressed: alle,
                  // Wie im Entwurf 36 hoch, damit der Titel nicht tiefer
                  // rückt als in den anderen Karten; rechts knapp, damit der
                  // Pfeil über den Pfeilen der Zeilen steht.
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.chevron_right, size: 20),
                  label: const Text('Alle Termine'),
                ),
              ],
            ),
            ...inhalt,
          ],
        ),
      ),
    );
  }

  /// Satz der leeren Karte; die Vorschau sagt, wie weit die Liste schaut.
  static String _leerText(int? monate) => switch (monate) {
        null => 'Keine Termine in der Vorschau.',
        1 => 'Keine Termine im nächsten Monat.',
        _ => 'Keine Termine in den nächsten $monate Monaten.',
      };
}

/// Zeile statt der Termine: leer, beim Laden oder mit einem Fehler, dessen
/// Kurzform darunter steht.
class _Zustandszeile extends StatelessWidget {
  const _Zustandszeile({required this.text, this.fehler});

  final String text;
  final String? fehler;

  @override
  Widget build(BuildContext context) {
    final schrift = Theme.of(context).textTheme;
    return Container(
      // So hoch wie eine Terminzeile, damit die Karte beim Laden nicht springt.
      constraints: const BoxConstraints(minHeight: Fokuszeile.hoehe),
      alignment: Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: schrift.bodyMedium?.copyWith(color: AppFarben.textSekundaer)),
          if (fehler case final fehler?)
            Text(
              fehler,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: schrift.bodySmall?.copyWith(color: AppFarben.statusKritisch),
            ),
        ],
      ),
    );
  }
}

/// Figma: „Dashboard/Terminzeile“ – Bezeichnung mit „Datum · Bereich“
/// darunter, der Chip und der Pfeil ins Modul; Überfahren und Fokus wie jede
/// [Fokuszeile].
class _Terminzeile extends StatelessWidget {
  const _Terminzeile({required this.termin, required this.onTap});

  final Termin termin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = termin;
    final chip = terminkartenchip(t);
    return Fokuszeile(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: _Bezeichnung(
              bezeichnung: t.eintrag.bezeichnung,
              unten: '${datumText(t.datum)} · ${t.eintrag.bereich}',
            ),
          ),
          const SizedBox(width: Mass.abstand12),
          Tooltip(message: chip.tooltip, child: StatusChip(typ: chip.typ, text: chip.text)),
          const SizedBox(width: Mass.abstand12),
          // Wie in der Terminliste: Eigene Termine öffnen ihren Dialog und
          // haben keinen Pfeil; ihr Platz bleibt frei, damit die Chips
          // untereinander stehen.
          if (modulFuer(t.eintrag.quelle) == null)
            const SizedBox(width: 20)
          else
            const Icon(Icons.chevron_right, size: 20, color: AppFarben.textTertiaer),
        ],
      ),
    );
  }
}

/// Bezeichnung und die kleine Zeile darunter. Nur wenn die Bezeichnung nicht
/// in ihre Zeile passt und mit „…“ endet, steht sie ganz im Tooltip.
class _Bezeichnung extends StatelessWidget {
  const _Bezeichnung({required this.bezeichnung, required this.unten});

  final String bezeichnung;
  final String unten;

  @override
  Widget build(BuildContext context) {
    return Titelhinweis(
      titel: bezeichnung,
      // Dieselbe Schrift wie die obere Zeile von [Zweizeilig].
      stil: Theme.of(context).textTheme.bodyMedium,
      child: Zweizeilig(bezeichnung, unten, obenNormal: true),
    );
  }
}
