import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/datenbankstart.dart';
import '../../app/speicherort.dart';
import '../../app/system.dart';
import '../../app/version.dart';
import '../../data/db/umstellungsbericht.dart';
import '../../data/umstellungspruefung.dart';
import '../design/tokens.dart';
import '../einstellungen/sicherungen_dialog.dart';
import '../widgets/hinweisband.dart';
import '../widgets/pfadfeld.dart';
import '../widgets/status_chip.dart';

/// Meldet nach dem Start einmal, dass die Datenbank umgestellt wurde und wo
/// die Kopie vom Stand davor liegt. Ohne Umstellung geschieht nichts.
Future<void> meldeUmstellung(BuildContext context, WidgetRef ref, Startergebnis start) async {
  final bericht = start.bericht;
  if (bericht == null) return;
  final db = ref.read(datenbankProvider);
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => UmstellungDialog(bericht: bericht, ordner: start.ordner),
  );
  try {
    // Erst jetzt gilt der Bericht als gemeldet: Endet die App vorher, kommt
    // der Dialog beim nächsten Start wieder.
    await db.merkeUmstellungsbericht(null);
  } catch (_) {
    // Dann meldet ihn der nächste Start noch einmal.
  }
}

/// Figma: Dialog „Die Datenbank wurde umgestellt“ – sagt nach einer Umstellung,
/// wo die Kopie vom Stand davor liegt, dass keine entstanden ist oder was der
/// Vergleich mit ihr ergeben hat. Er schließt nur über „OK“.
class UmstellungDialog extends ConsumerWidget {
  const UmstellungDialog({super.key, required this.bericht, required this.ordner});

  final Umstellungsbericht bericht;

  /// Der Datenordner; `null` bei einer Datenbank im Arbeitsspeicher.
  final String? ordner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stil = Theme.of(context).textTheme;
    final klein = stil.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final ordner = this.ordner;
    final name = bericht.kopie;
    final kopie = ordner == null || name == null ? null : Speicherortdienst.pfad(ordner, name);
    final pruefung = bericht.pruefung;
    final befunde = [
      ...?pruefung?.abweichungen,
      // Ein Schaden an der Datei ist auch dann einer, wenn kein Satz dazu
      // überliefert ist.
      if (pruefung != null && !pruefung.dateiInOrdnung && pruefung.abweichungen.isEmpty)
        Umstellungspruefung.dateiBeschaedigt,
    ];
    final verglichen = pruefung?.verglichen ?? false;

    Widget warnung(String text) => Hinweisband(typ: StatusTyp.warnung, text: text);
    Widget hinweis(String text) => Text(text, style: klein);
    final kopiefeld =
        kopie == null ? null : Pfadfeld(bezeichnung: 'Kopie vom Stand davor', ordner: kopie);

    final String zusatz;
    final List<Widget> teile;
    if (befunde.isNotEmpty) {
      zusatz = verglichen
          ? ' Beim Vergleich mit dem Stand davor ist etwas aufgefallen:'
          : ' Bei der Prüfung danach ist etwas aufgefallen:';
      teile = [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Mass.abstand8,
          children: [for (final befund in befunde) warnung(befund)],
        ),
        kopiefeld ?? warnung('Eine Kopie vom Stand davor ließ sich nicht anlegen.'),
        hinweis(kopie == null
            ? 'Sieh nach, ob dir etwas fehlt, und melde den Fehler.'
            : 'Sieh nach, ob dir etwas fehlt. Wenn ja, hol den Stand davor über '
                '„Sicherungen“ zurück und melde den Fehler.'),
      ];
    } else if (kopiefeld == null) {
      zusatz = '';
      teile = [
        warnung('Eine Kopie vom Stand davor ließ sich nicht anlegen. Die Umstellung selbst '
            'ist gelungen.'),
        hinweis('Lege am besten gleich eine Sicherung an und prüfe, ob im Datenordner genug '
            'Platz frei ist.'),
        if (bericht.ohneKopie != null) hinweis('Grund: ${bericht.ohneKopie}'),
      ];
    } else {
      zusatz = verglichen
          ? ' Deine Daten wurden übernommen und geprüft.'
          : ' Deine Daten wurden übernommen.';
      teile = [
        kopiefeld,
        if (!verglichen)
          warnung('Die Datei ist in Ordnung. Die Kopie ließ sich nicht lesen – die Zahl der '
              'Einträge wurde nicht verglichen.'),
        hinweis('Du findest sie auch unter Einstellungen › Sicherungen. Von diesen Kopien '
            'bleiben die letzten drei.'),
      ];
    }

    return PopScope(
      canPop: false,
      child: Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Mass.abstand24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Die Datenbank wurde umgestellt',
                  style: stil.headlineSmall?.copyWith(color: AppFarben.textPrimaer),
                ),
                const SizedBox(height: Mass.abstand24),
                Text(
                  'Version $appVersion braucht einen neuen Aufbau der Datenbank.$zusatz',
                  style: stil.bodyMedium?.copyWith(color: AppFarben.textSekundaer),
                ),
                for (final teil in teile) ...[const SizedBox(height: Mass.abstand20), teil],
                const SizedBox(height: Mass.abstand24),
                Row(
                  children: [
                    // Fehlt die Kopie oder stimmt etwas nicht, führt der Weg zu
                    // den Sicherungen – dort lässt sich ein Stand zurückholen.
                    if (ordner != null && (befunde.isNotEmpty || kopiefeld == null))
                      TextButton(
                        onPressed: () async {
                          final navigator = Navigator.of(context);
                          // Nach dem Zurückholen gilt dieser Bericht nicht mehr.
                          if (await zeigeSicherungenDialog(context) != null) navigator.pop();
                        },
                        child: const Text('Sicherungen …'),
                      )
                    else if (ordner != null)
                      TextButton(
                        onPressed: () => ref.read(ordnerOeffnenProvider)(ordner),
                        child: const Text('Ordner öffnen'),
                      ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('OK'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
