import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/format.dart';
import '../../domain/ausgabe/tabellenausgabe.dart';
import '../design/tokens.dart';

/// Fragt nach Ordner und Namen und schreibt [inhalt] dorthin. Liefert die
/// Adresse der Datei oder `null`, wenn der Nutzer abbricht; ein Fehler beim
/// Schreiben kommt als Ausnahme.
typedef Speicherdialog = Future<Uri?> Function({
  required String dateiname,
  required Uint8List inhalt,
  required String titel,
  String? startordner,
});

/// Der Speicherdialog von Windows. Er fragt vor dem Überschreiben selbst nach.
/// Tests ersetzen ihn.
final speicherdialogProvider = Provider<Speicherdialog>(
  (ref) => ({required dateiname, required inhalt, required titel, startordner}) =>
      FilePicker.saveFile(
        fileName: dateiname,
        bytes: inhalt,
        mimeType: 'text/csv',
        dialogTitle: titel,
        initialDirectory: startordner,
      ),
);

/// Der Ordner, in dem der Speicherdialog beginnt: „Dokumente“. Lässt er sich
/// nicht ermitteln, ist es `null`, und Windows wählt selbst – daran soll das
/// Speichern nicht scheitern.
final ausgabeordnerProvider = Provider<Future<String?> Function()>((ref) => () async {
      try {
        return (await getApplicationDocumentsDirectory()).path;
      } catch (_) {
        return null;
      }
    });

/// Ob gerade eine Ausgabe läuft. Das merkt sich nicht das Widget: Wer die Seite
/// bei offenem Speicherdialog verlässt und zurückkommt, bekäme sonst einen
/// zweiten.
class _Ausgabesperre {
  bool belegt = false;
}

final _ausgabesperreProvider = Provider<_Ausgabesperre>((ref) => _Ausgabesperre());

/// Was der Nutzer liest, wenn das Speichern der Datei mit [fehler] scheitert.
/// Die Nummern sind die Fehlercodes von Windows.
String speicherfehlerText(Object fehler) {
  final ursache = fehler is FileSystemException ? fehler.osError : null;
  return switch (ursache?.errorCode) {
    // Ein anderes Programm hält die ganze Datei oder einen Teil davon fest.
    32 || 33 => 'Die Datei ist noch in einem anderen Programm geöffnet, zum Beispiel in '
        'Excel. Schließ sie dort und versuch es noch einmal.',
    // Zugriff verweigert oder schreibgeschützter Datenträger.
    5 || 19 => 'In diesen Ordner darf die App nicht schreiben. Wähl einen anderen.',
    // Kennt Windows die Ursache, steht nur sie da: In der ganzen Ausnahme käme
    // der Pfad davor, und ein langer Pfad schnitte sie ab.
    _ => 'Die Datei ließ sich nicht speichern. (${fehlerKurz(ursache ?? fehler)})',
  };
}

/// Die beiden Knöpfe „Als CSV speichern“ und „Kopieren“ über einer Liste. Sie
/// bleiben auch dann beieinander, wenn die Filterzeile umbricht.
class Listenausgabe extends ConsumerStatefulWidget {
  const Listenausgabe({
    super.key,
    required this.tabelle,
    required this.dateiname,
    required this.dialogtitel,
    required this.was,
    required this.csvTooltip,
    required this.kopierenTooltip,
  });

  /// Baut die Tabelle erst beim Klick. `null` sperrt beide Knöpfe; den Grund
  /// nennen die Tooltips.
  final Ausgabetabelle Function()? tabelle;

  /// Der vorgeschlagene Name samt Endung „.csv“.
  final String dateiname;
  final String dialogtitel;

  /// Was in den Zeilen steht, für die Meldungen: „Beleg“ und „Belege“.
  /// Aus der Endung der Einzahl folgt nach dem Kopieren „Füge ihn …“ oder, bei
  /// „-ung“, „Füge sie …“; ein anderes weibliches Wort bräuchte dort seinen Fall.
  final ({String eine, String mehrere}) was;
  final String csvTooltip;
  final String kopierenTooltip;

  @override
  ConsumerState<Listenausgabe> createState() => _ListenausgabeState();
}

class _ListenausgabeState extends ConsumerState<Listenausgabe> {
  /// Führt [ausgabe] aus und zeigt ihre Meldung; `null` heißt abgebrochen.
  /// Melder und Sperre stehen vor dem ersten Warten fest, damit die Meldung
  /// auch erscheint, wenn die Seite inzwischen verlassen wurde.
  Future<void> _ausgeben(Future<String?> Function() ausgabe) async {
    final sperre = ref.read(_ausgabesperreProvider);
    if (sperre.belegt) return;
    final melder = ScaffoldMessenger.of(context);
    sperre.belegt = true;
    final String? meldung;
    try {
      meldung = await ausgabe();
    } finally {
      sperre.belegt = false;
    }
    if (meldung == null || !melder.mounted) return;
    melder
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(meldung)));
  }

  Future<String?> _speichern(Ausgabetabelle Function() baue) async {
    final speichere = ref.read(speicherdialogProvider);
    final ordner = ref.read(ausgabeordnerProvider);
    final Listenausgabe(:dateiname, :dialogtitel, :was) = widget;
    try {
      final tabelle = baue();
      final datei = await speichere(
        dateiname: dateiname,
        inhalt: csvBytes(tabelle),
        titel: dialogtitel,
        startordner: await ordner(),
      );
      if (datei == null) return null;
      // Die Datei steht schon: Eine Adresse ohne Pfad darf nicht als Fehler enden.
      final name = datei.pathSegments.lastOrNull ?? dateiname;
      return '${_anzahl(tabelle, was)} gespeichert: „$name“.';
    } catch (fehler) {
      return speicherfehlerText(fehler);
    }
  }

  Future<String?> _kopieren(Ausgabetabelle Function() baue) async {
    final was = widget.was;
    try {
      final tabelle = baue();
      await Clipboard.setData(ClipboardData(text: kopiertext(tabelle)));
      // „den Beleg“, aber „die Buchung“: Wörter auf „-ung“ sind weiblich.
      final einzeln = was.eine.endsWith('ung') ? 'sie' : 'ihn';
      final fuerwort = tabelle.zeilen.length == 1 ? einzeln : 'sie';
      return '${_anzahl(tabelle, was)} kopiert. Füge $fuerwort zum Beispiel in Excel ein.';
    } catch (_) {
      return 'Das ließ sich nicht kopieren. Versuch es noch einmal.';
    }
  }

  static String _anzahl(Ausgabetabelle tabelle, ({String eine, String mehrere}) was) {
    final n = tabelle.zeilen.length;
    return '${ganzzahlText(n)} ${n == 1 ? was.eine : was.mehrere}';
  }

  @override
  Widget build(BuildContext context) {
    final baue = widget.tabelle;

    Widget knopf(
      String text,
      String tooltip,
      Future<String?> Function(Ausgabetabelle Function() baue) ausgabe,
    ) =>
        Tooltip(
          message: tooltip,
          constraints: const BoxConstraints(maxWidth: 420),
          child: OutlinedButton(
            onPressed: baue == null ? null : () => _ausgeben(() => ausgabe(baue)),
            child: Text(text),
          ),
        );

    return Wrap(
      spacing: Mass.abstand8,
      runSpacing: Mass.abstand8,
      children: [
        knopf('Als CSV speichern', widget.csvTooltip, _speichern),
        knopf('Kopieren', widget.kopierenTooltip, _kopieren),
      ],
    );
  }
}
