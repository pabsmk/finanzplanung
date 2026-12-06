import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/anbieter.dart';
import '../../app/speicherort.dart';
import '../../app/system.dart';
import '../../app/updatepruefung.dart';
import '../../app/version.dart';
import '../einstellungen/speicherort_dialog.dart';
import '../hilfe/update_dialog.dart';
import '../widgets/hinweisband.dart';
import '../widgets/pfadfeld.dart';
import '../widgets/status_chip.dart';
import 'startkarte.dart';

/// Klärt vor dem Start, wo die Datenbank liegt und ob diese Version sie öffnen
/// darf. Fehlt sie im gewählten Ordner – Laufwerk oder Cloud-Ordner nicht
/// verbunden – oder stammt sie aus einer neueren Version, zeigt die App statt
/// des Inhalts einen Startbildschirm und öffnet nichts.
class Speicherortpruefung extends ConsumerWidget {
  const Speicherortpruefung({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ort = ref.watch(speicherortProvider);
    final wert = ort.value;
    if (wert == null) {
      return Scaffold(
        body: ort.hasError
            ? Center(child: Text('Der Datenordner ließ sich nicht bestimmen: ${ort.error}'))
            : const SizedBox.expand(),
      );
    }
    if (wert.fehlt) return DatenbankFehltScreen(ort: wert);
    if (wert.zuNeu) return DatenbankZuNeuScreen(ort: wert);
    return child;
  }
}

/// Figma: „Start · Datenbank nicht gefunden“ – im gewählten Ordner und, wenn
/// dort Sicherungen liegen, auch im Standardordner oder im vorgegebenen.
class DatenbankFehltScreen extends ConsumerStatefulWidget {
  const DatenbankFehltScreen({super.key, required this.ort});

  final Speicherort ort;

  @override
  ConsumerState<DatenbankFehltScreen> createState() => _DatenbankFehltScreenState();
}

class _DatenbankFehltScreenState extends ConsumerState<DatenbankFehltScreen>
    with Ordnerwechsel<DatenbankFehltScreen> {
  Future<void> _erneut() async {
    neuLaden();
    final ort = await ref.read(speicherortProvider.future);
    if (mounted && ort.fehlt) {
      setState(() => meldung = 'Die Datenbank ist weiterhin nicht zu finden.');
    }
  }

  /// Beginnt bewusst neu – ohne Rückfrage: Der Knopf sagt, was er tut.
  Future<void> _leereAnlegen() async {
    setState(() => meldung = null);
    try {
      await ref.read(speicherortdienstProvider).leereDatenbankAnlegen();
    } on FileSystemException catch (fehler) {
      if (mounted) {
        setState(() => meldung = 'Die Datenbank ließ sich nicht anlegen. (${fehler.message})');
      }
      return;
    }
    if (mounted) neuLaden();
  }

  @override
  Widget build(BuildContext context) {
    final ort = widget.ort;
    final hinweise = [if (meldung != null) Hinweisband(typ: StatusTyp.warnung, text: meldung!)];
    if (ort.quelle != Speicherortquelle.gewaehlt) {
      return Startkarte(
        titel: 'Die Datenbank wurde nicht gefunden',
        text: 'Im Datenordner liegt keine Datei $datenbankdatei, aber es gibt dort Sicherungen. '
            'Vielleicht wurde die Datei verschoben oder gelöscht.',
        felder: [
          Pfadfeld(
            bezeichnung: 'Datenordner · ${speicherortquelleText(ort.quelle)}',
            ordner: ort.ordner,
          ),
        ],
        klein: 'Solange Sicherungen da sind, legt die App nicht von selbst eine neue, leere '
            'Datenbank an. Hol die jüngste Sicherung zurück – oder beginne bewusst neu.',
        hinweise: hinweise,
        aktionen: [
          FilledButton(
            onPressed: sicherungWiederherstellen,
            child: const Text('Sicherung wiederherstellen …'),
          ),
          OutlinedButton(onPressed: _erneut, child: const Text('Erneut versuchen')),
          TextButton(onPressed: _leereAnlegen, child: const Text('Leere Datenbank anlegen')),
        ],
      );
    }
    return Startkarte(
      titel: 'Die Datenbank wurde nicht gefunden',
      text: 'Im gewählten Ordner liegt keine Datei $datenbankdatei. Ist das Laufwerk '
          'oder der Cloud-Ordner verbunden?',
      felder: [Pfadfeld(bezeichnung: 'Gewählter Ordner', ordner: ort.ordner)],
      klein: 'Die App legt dort nicht von selbst eine neue, leere Datenbank an – '
          'deine Daten bleiben, wo sie sind.',
      hinweise: hinweise,
      aktionen: [
        FilledButton(onPressed: _erneut, child: const Text('Erneut versuchen')),
        if (ort.sicherungen)
          OutlinedButton(
            onPressed: sicherungWiederherstellen,
            child: const Text('Sicherung wiederherstellen …'),
          ),
        ...ordnerknoepfe(ort),
      ],
    );
  }
}

/// Figma: „Start · Datenbank aus neuerer Version“. Die Datenbank bleibt zu;
/// weiter geht es mit dem Update der App oder mit einem anderen Datenordner.
class DatenbankZuNeuScreen extends ConsumerStatefulWidget {
  const DatenbankZuNeuScreen({super.key, required this.ort});

  final Speicherort ort;

  @override
  ConsumerState<DatenbankZuNeuScreen> createState() => _DatenbankZuNeuScreenState();
}

class _DatenbankZuNeuScreenState extends ConsumerState<DatenbankZuNeuScreen>
    with Ordnerwechsel<DatenbankZuNeuScreen> {
  /// Der Hauptknopf: erst die Suche nach dem Update, dann das Update selbst.
  Widget _updateknopf(Updatestand stand) {
    final neu = stand.neu;
    if (stand.lage == Updatelage.suche) {
      return const FilledButton(onPressed: null, child: Text('Suche läuft …'));
    }
    if (neu == null) {
      return FilledButton(
        onPressed: () => ref.read(updatepruefungProvider.notifier).suche(),
        child: const Text('Nach Update suchen'),
      );
    }
    if (neu.installer == null) {
      // Ohne Installationsprogramm bleibt nur die Seite der Veröffentlichung.
      return FilledButton(
        onPressed: () => ref.read(adresseOeffnenProvider)('${neu.seite}'),
        child: const Text('Im Browser ansehen'),
      );
    }
    return FilledButton(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => UpdateDialog(veroeffentlichung: neu),
      ),
      child: const Text('Update installieren …'),
    );
  }

  /// Was die Suche nach dem Update ergeben hat.
  Widget? _updatehinweis(Updatestand stand) {
    final neu = stand.neu;
    if (neu != null) {
      return Hinweisband(typ: StatusTyp.info, text: 'Version ${neu.version} ist verfügbar.');
    }
    return switch (stand.lage) {
      Updatelage.aktuell => const Hinweisband(
          typ: StatusTyp.warnung,
          text: 'Es ist keine neuere Version veröffentlicht. Öffne die Datenbank mit der '
              'Version der App, mit der du zuletzt gearbeitet hast.',
        ),
      Updatelage.fehler => Hinweisband(typ: StatusTyp.warnung, text: stand.fehler ?? ''),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ort = widget.ort;
    final stand = ref.watch(updatepruefungProvider);
    final updatehinweis = _updatehinweis(stand);
    final fest = ort.quelle == Speicherortquelle.umgebung;
    return Startkarte(
      titel: 'Die Datenbank stammt aus einer neueren Version',
      text: 'Sie wurde zuletzt mit einer neueren Version der App geöffnet. Diese Version '
          '($appVersion) öffnet sie nicht, damit dabei nichts verloren geht.',
      felder: [
        Pfadfeld(
          bezeichnung: 'Datenordner · ${speicherortquelleText(ort.quelle)}',
          ordner: ort.ordner,
        ),
      ],
      klein: 'Mit der neuesten Version der App geht es weiter – deine Daten bleiben, wie '
          'sie sind.',
      hinweise: [
        if (fest) festVorgegebenText(context),
        ?updatehinweis,
        if (meldung != null) Hinweisband(typ: StatusTyp.warnung, text: meldung!),
      ],
      aktionen: [_updateknopf(stand), ...ordnerknoepfe(ort)],
    );
  }
}
