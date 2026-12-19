import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db/datenbank.dart';
import '../design/tokens.dart';
import '../kredite/kredite_anbieter.dart';
import '../shell/modulkuerzel.dart';
import '../widgets/datentabelle.dart';
import '../widgets/hinweisband.dart';
import '../widgets/modulkopf.dart';
import '../widgets/status_chip.dart';
import '../widgets/zweizeilig.dart';
import 'abgleich_dialog.dart';
import 'gegenbuchung_anbieter.dart';
import 'gegenbuchungstexte.dart';
import 'konten_anbieter.dart';
import 'konto_dialog.dart';
import 'konto_rueckfragen.dart';
import 'kontoansicht.dart';
import 'kontotexte.dart';

/// Unteransicht „Konten“ des Haushaltsbuchs: alle Konten mit Kontostand,
/// Abgleich und Einlesestand; ein Klick auf eine Zeile öffnet die
/// Kontoansicht.
class KontenAnsicht extends ConsumerStatefulWidget {
  const KontenAnsicht({super.key, required this.onZurueck});

  /// Zurück zur Liste des Haushaltsbuchs.
  final VoidCallback onZurueck;

  @override
  ConsumerState<KontenAnsicht> createState() => _KontenAnsichtState();
}

class _KontenAnsichtState extends ConsumerState<KontenAnsicht> {
  /// Das Konto, dessen Ansicht offen ist.
  int? _geoeffnet;

  /// Solange ein Zeilenmenü offen ist, wirken die Kürzel nicht. Ein schlichtes
  /// Feld: Das Menü meldet sich auch mitten im Aufbau, und an der Seite
  /// ändert sich dadurch nichts.
  bool _menueOffen = false;

  void _neu() {
    if (!_menueOffen) _kontoDialog();
  }

  Future<void> _kontoDialog([KontoZeile? konto]) =>
      showDialog<void>(context: context, builder: (_) => KontoDialog(bisher: konto));

  @override
  Widget build(BuildContext context) {
    final konten = ref.watch(kontenProvider);
    final geoeffnet = _geoeffnet;
    if (geoeffnet != null) {
      if (konten.value?.any((k) => k.id == geoeffnet) ?? true) {
        return Kontoansicht(
          kontoId: geoeffnet,
          onZurueck: () => setState(() => _geoeffnet = null),
        );
      }
      // Das Konto gibt es nicht mehr: Die Liste steht wieder da. Ohne
      // setState, weil die Liste ohnehin gerade aufgebaut wird.
      _geoeffnet = null;
    }

    final staende = ref.watch(kontostaendeProvider);
    if (staende.hasError) {
      return Center(child: Text('Die Konten konnten nicht geladen werden: ${staende.error}'));
    }
    if (!staende.hasValue) return const Center(child: CircularProgressIndicator());
    final infos = staende.requireValue.values.toList();
    final bestand = ref.watch(bestandskontoProvider).value;
    // Das Konto aus der Umstellung, solange ihm der Anfangsstand fehlt.
    final einrichten = bestand != null &&
            (bestand.anfangsstand == null || bestand.anfangsstandAm == null)
        ? bestand
        : null;
    const abstand = SizedBox(height: Mass.abstand24);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: Mass.abstand24, vertical: Mass.abstand32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(right: Mass.abstand12),
                minimumSize: const Size(0, 36),
              ),
              onPressed: widget.onZurueck,
              icon: const Icon(Icons.chevron_left, size: 20),
              label: const Text('Haushaltsbuch'),
            ),
          ),
          const SizedBox(height: Mass.abstand8),
          Modulkuerzel(
            onNeu: _neu,
            onSuchen: null,
            child: Modulkopf(
              titel: 'Konten',
              untertitel: 'Anfangsstand, Kontostand und Abgleich deiner Konten',
              aktionen: [
                FilledButton.icon(
                  onPressed: _kontoDialog,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Konto anlegen'),
                ),
              ],
            ),
          ),
          abstand,
          if (einrichten != null) ...[
            Hinweisband(
              typ: StatusTyp.info,
              text: umstellungskontoText(einrichten.name),
              aktion: 'Bearbeiten',
              onAktion: () => _kontoDialog(einrichten),
            ),
            abstand,
          ],
          _Kontentabelle(
            infos: infos,
            personennamen: ref.watch(personennamenProvider),
            // Beim Laden und bei einem Fehler steht keine Zeile zu Überträgen.
            uebertraegeOffen:
                ref.watch(offeneUebertraegeProvider).value?.zeilenJeKonto ?? const {},
            onTap: (k) => setState(() => _geoeffnet = k.id),
            onAbgleichen: (k) => showDialog<void>(
              context: context,
              builder: (_) => AbgleichDialog(kontoId: k.id),
            ),
            onBearbeiten: _kontoDialog,
            onMenue: (offen) => _menueOffen = offen,
            onNachOben: (k) => ref.read(kontenRepositoryProvider).verschieben(k.id, nachOben: true),
            onNachUnten: (k) =>
                ref.read(kontenRepositoryProvider).verschieben(k.id, nachOben: false),
            onSchliessen: (k) => kontoSchliessen(context, ref, k),
            onWiederOeffnen: (k) => kontoWiederOeffnen(ref, k),
            onLoeschen: (k) => kontoLoeschen(context, ref, k),
          ),
        ],
      ),
    );
  }
}

/// Die Tabelle der Konten nach dem Figma-Screen „Konten“.
class _Kontentabelle extends StatelessWidget {
  const _Kontentabelle({
    required this.infos,
    required this.personennamen,
    required this.uebertraegeOffen,
    required this.onTap,
    required this.onAbgleichen,
    required this.onBearbeiten,
    required this.onMenue,
    required this.onNachOben,
    required this.onNachUnten,
    required this.onSchliessen,
    required this.onWiederOeffnen,
    required this.onLoeschen,
  });

  final List<Kontostandinfo> infos;
  final (String, String) personennamen;

  /// Je Konto die offenen Zeilen, die als Übertrag zurückgehalten sind.
  final Map<int, int> uebertraegeOffen;

  final ValueChanged<KontoZeile> onTap;
  final ValueChanged<KontoZeile> onAbgleichen;
  final ValueChanged<KontoZeile> onBearbeiten;
  final ValueChanged<bool> onMenue;
  final ValueChanged<KontoZeile> onNachOben;
  final ValueChanged<KontoZeile> onNachUnten;
  final ValueChanged<KontoZeile> onSchliessen;
  final ValueChanged<KontoZeile> onWiederOeffnen;
  final ValueChanged<KontoZeile> onLoeschen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Datentabelle(
      // Die Seite rollt als Ganzes.
      rollend: false,
      mindestbreite: 1000,
      spalten: const [
        Tabellenspalte('Konto'),
        Tabellenspalte('Kontostand', breite: 120, rechts: true),
        Tabellenspalte('Abgestimmt bis', breite: 280),
        Tabellenspalte('Eingelesen bis', breite: 110),
        Tabellenspalte('', breite: 264),
      ],
      zeilen: infos.length,
      onTap: (i) => onTap(infos[i].konto),
      zellen: (context, i) {
        final info = infos[i];
        final k = info.konto;
        final geschlossen = k.geschlossenAm;
        // Ein geschlossenes Konto steht ganz gedämpft da.
        final primaer = geschlossen == null ? AppFarben.textPrimaer : AppFarben.textTertiaer;
        final sekundaer = geschlossen == null ? AppFarben.textSekundaer : AppFarben.textTertiaer;
        final normal = text.bodyMedium?.copyWith(color: primaer);
        final zweite = [
          k.art,
          inhaberAnzeige(k.inhaber, personennamen),
          if (k.hauptkonto) 'Hauptkonto',
          if (geschlossen != null) 'geschlossen am ${datumText(geschlossen)}',
        ].join(' · ');

        final stand = info.standHeute;
        final bis = info.abgestimmtBis;
        final eingelesen = info.eingelesenBis;
        final offen = uebertraegeOffen[k.id] ?? 0;
        final eingelesenText =
            Text(eingelesen == null ? '–' : datumText(eingelesen.bis), style: normal);
        return [
          Tooltip(
            message: k.name,
            child: Zweizeilig(k.name, zweite, obenFarbe: primaer, untenFarbe: sekundaer),
          ),
          if (stand == null)
            Zweizeilig('–', 'kein Anfangsstand',
                rechts: true, obenFarbe: primaer, untenFarbe: sekundaer)
          else
            Text(euro(stand), style: text.labelLarge?.copyWith(color: primaer)),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                bis == null
                    ? '–'
                    : info.abgestimmtBisAnfang
                        ? '${datumText(bis)} (Anfangsstand)'
                        : datumText(bis),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: normal,
              ),
              if (info.abweichungen.isNotEmpty) ...[
                const SizedBox(height: Mass.abstand4),
                // In einem schmalen Fenster wird der Hinweis gekürzt; der Tooltip
                // zeigt ihn ganz.
                Tooltip(
                  message: abweichungChip(info.abweichungen),
                  child: StatusChip(
                    typ: StatusTyp.warnung,
                    text: abweichungChip(info.abweichungen),
                  ),
                ),
              ],
            ],
          ),
          if (offen < 1)
            eingelesenText
          else
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                eingelesenText,
                const SizedBox(height: 2),
                Text(
                  uebertraegeOffenZeile(offen),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: AppFarben.statusWarnung),
                ),
              ],
            ),
          _Aktionen(
            konto: k,
            erstes: i == 0,
            letztes: i == infos.length - 1,
            farbe: geschlossen == null ? null : AppFarben.textTertiaer,
            onAbgleichen: () => onAbgleichen(k),
            onBearbeiten: () => onBearbeiten(k),
            onMenue: onMenue,
            onNachOben: () => onNachOben(k),
            onNachUnten: () => onNachUnten(k),
            onSchliessen: () => onSchliessen(k),
            onWiederOeffnen: () => onWiederOeffnen(k),
            onLoeschen: () => onLoeschen(k),
          ),
        ];
      },
    );
  }
}

/// „Abgleichen …“, „Bearbeiten …“ und das Menü einer Zeile. Was am Konto
/// nicht geht, ist im Menü ausgegraut.
class _Aktionen extends StatelessWidget {
  const _Aktionen({
    required this.konto,
    required this.erstes,
    required this.letztes,
    required this.farbe,
    required this.onAbgleichen,
    required this.onBearbeiten,
    required this.onMenue,
    required this.onNachOben,
    required this.onNachUnten,
    required this.onSchliessen,
    required this.onWiederOeffnen,
    required this.onLoeschen,
  });

  final KontoZeile konto;
  final bool erstes;
  final bool letztes;

  /// Schriftfarbe der Knöpfe; `null` wie in der App üblich.
  final Color? farbe;
  final VoidCallback onAbgleichen;
  final VoidCallback onBearbeiten;
  final ValueChanged<bool> onMenue;
  final VoidCallback onNachOben;
  final VoidCallback onNachUnten;
  final VoidCallback onSchliessen;
  final VoidCallback onWiederOeffnen;
  final VoidCallback onLoeschen;

  @override
  Widget build(BuildContext context) {
    final stil = farbe == null ? null : TextButton.styleFrom(foregroundColor: farbe);
    final offen = konto.geschlossenAm == null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        // Auch ein geschlossenes Konto lässt sich abgleichen.
        TextButton(style: stil, onPressed: onAbgleichen, child: const Text('Abgleichen …')),
        TextButton(style: stil, onPressed: onBearbeiten, child: const Text('Bearbeiten …')),
        MenuAnchor(
          onOpen: () => onMenue(true),
          onClose: () => onMenue(false),
          builder: (context, menue, _) => IconButton(
            tooltip: 'Weitere Aktionen',
            icon: Icon(Icons.more_vert, size: 20, color: farbe),
            onPressed: () => menue.isOpen ? menue.close() : menue.open(),
          ),
          menuChildren: [
            MenuItemButton(
              onPressed: erstes ? null : onNachOben,
              child: const Text('Nach oben'),
            ),
            MenuItemButton(
              onPressed: letztes ? null : onNachUnten,
              child: const Text('Nach unten'),
            ),
            // Das Hauptkonto bleibt offen, ein geschlossenes Konto ist es schon.
            MenuItemButton(
              onPressed: konto.hauptkonto || !offen ? null : onSchliessen,
              child: const Text('Schließen …'),
            ),
            MenuItemButton(
              onPressed: offen ? null : onWiederOeffnen,
              child: const Text('Wieder öffnen'),
            ),
            // Das Konto aus der Umstellung trägt die Zeilen von vor den Konten.
            MenuItemButton(
              onPressed: konto.bestand ? null : onLoeschen,
              child: const Text('Löschen …'),
            ),
          ],
        ),
      ],
    );
  }
}
