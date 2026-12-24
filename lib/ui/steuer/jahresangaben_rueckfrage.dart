import 'package:material_ui/material_ui.dart';

import '../../data/db/datenbank.dart';
import '../../data/steuerarchiv.dart' show erklaerungsdatenAus;
import '../../domain/steuer/erklaerung.dart';
import '../../domain/steuer/jahresangaben.dart';
import '../design/tokens.dart';
import '../widgets/aufzaehlung.dart';
import '../widgets/rueckfrage.dart';

/// Größte Höhe der Liste der Jahre; darüber rollt sie, damit Frage, Schlusssatz
/// und Knöpfe auch bei vielen Jahren im kleinsten Fenster stehen bleiben.
const _listenhoehe = 300.0;

/// Fragt vor einer Änderung der Angaben zum Haushalt, welche [jahre] ihre
/// bisherigen Angaben behalten (Figma: „Rückfrage · Frühere Jahre“), und liefert
/// die Aufträge zum Festhalten.
///
/// Vergangene Jahre sind angekreuzt, [laufendesJahr] nicht. Ein gesperrtes Jahr
/// wird ohne Wahl festgehalten; sind alle gesperrt oder ist keines betroffen,
/// kommt die Antwort ohne Dialog. [keineErklaerung] nennt die gesperrten Jahre,
/// für die keine Erklärung abgegeben wird – sonst hießen sie „schon abgegeben“.
/// `null`, wenn abgebrochen wurde, auch mit Escape oder einem Klick daneben.
Future<Map<int, Festhalteauftrag>?> jahresangabenRueckfrage(
  BuildContext context, {
  required List<BetroffenesJahr> jahre,
  required int laufendesJahr,
  required (String, String) namen,
  Set<int> keineErklaerung = const {},
}) async {
  final angekreuzt = {
    for (final j in jahre)
      if (!j.gesperrt && j.jahr != laufendesJahr) j.jahr,
  };
  if (jahre.any((j) => !j.gesperrt)) {
    final gespeichert = await showDialog<bool>(
      context: context,
      builder: (context) => _Jahresrueckfrage(
        jahre: jahre,
        laufendesJahr: laufendesJahr,
        namen: namen,
        keineErklaerung: keineErklaerung,
        angekreuzt: angekreuzt,
      ),
    );
    if (gespeichert != true) return null;
  }
  return {
    for (final j in jahre)
      if (j.gesperrt)
        j.jahr: (angaben: j.bisher, herkunft: herkunftAbgabe)
      else if (angekreuzt.contains(j.jahr))
        j.jahr: (angaben: j.bisher, herkunft: herkunftBewusst),
  };
}

/// Die Meldung nach dem Speichern der [auftraege] aus [jahresangabenRueckfrage];
/// `null`, wenn kein Jahr festgehalten wurde. „Schon abgegeben“ heißt es nur,
/// wenn das für alle Jahre stimmt, also keines bewusst gewählt ist und keines
/// in [keineErklaerung] steht.
String? festgehaltenMeldung(
  Map<int, Festhalteauftrag> auftraege, {
  Set<int> keineErklaerung = const {},
}) {
  if (auftraege.isEmpty) return null;
  final jahre = aufzaehlung([for (final j in auftraege.keys.toList()..sort()) '$j']);
  final alleAbgegeben = auftraege.entries
      .every((e) => e.value.herkunft == herkunftAbgabe && !keineErklaerung.contains(e.key));
  if (!alleAbgegeben) return 'Für $jahre sind die bisherigen Angaben festgehalten.';
  return auftraege.length == 1
      ? '$jahre ist schon abgegeben und behält die bisherigen Angaben.'
      : '$jahre sind schon abgegeben und behalten die bisherigen Angaben.';
}

/// Die Jahre aus [zeilen], in denen jeder eingetragene Stand „keine Erklärung“
/// ist – für `keineErklaerung` in [jahresangabenRueckfrage] und
/// [festgehaltenMeldung]. Hat eine zweite Erklärung des Jahres eine Abgabe oder
/// einen Bescheid, gilt das Jahr als abgegeben und fehlt hier.
Set<int> jahreOhneErklaerung(Iterable<SteuererklaerungZeile> zeilen) {
  final staende = <int, Set<Erklaerungsstand>>{};
  for (final zeile in zeilen) {
    if (erklaerungsdatenAus(zeile)?.eigenerStand case final stand?) {
      (staende[zeile.steuerjahr] ??= {}).add(stand);
    }
  }
  return {
    for (final MapEntry(key: jahr, value: s) in staende.entries)
      if (s.length == 1 && s.single == Erklaerungsstand.keineErklaerung) jahr,
  };
}

class _Jahresrueckfrage extends StatefulWidget {
  const _Jahresrueckfrage({
    required this.jahre,
    required this.laufendesJahr,
    required this.namen,
    required this.keineErklaerung,
    required this.angekreuzt,
  });

  final List<BetroffenesJahr> jahre;
  final int laufendesJahr;
  final (String, String) namen;
  final Set<int> keineErklaerung;

  /// Die gewählten Jahre; die Rückfrage schreibt sie bei jedem Umschalten.
  final Set<int> angekreuzt;

  @override
  State<_Jahresrueckfrage> createState() => _JahresrueckfrageState();
}

class _JahresrueckfrageState extends State<_Jahresrueckfrage> {
  bool _ohneErklaerung(BetroffenesJahr j) => widget.keineErklaerung.contains(j.jahr);

  String _titel(BetroffenesJahr j) {
    if (j.gesperrt) {
      return '${j.jahr} (${_ohneErklaerung(j) ? 'keine Erklärung' : 'schon abgegeben'})';
    }
    return j.jahr == widget.laufendesJahr ? '${j.jahr} (laufendes Jahr)' : '${j.jahr}';
  }

  Widget _kaestchen(BetroffenesJahr j) {
    final thema = Theme.of(context);
    final bisher = angabenText(j.bisher, widget.namen);
    // Ohne Erklärung gab es keine Abgabe, auf die sich der Satz berufen könnte.
    final bleibt =
        _ohneErklaerung(j) ? 'bleibt wie festgehalten' : 'bleibt wie bei der Abgabe';
    return CheckboxListTile(
      value: j.gesperrt || widget.angekreuzt.contains(j.jahr),
      onChanged: j.gesperrt
          ? null
          : (wert) => setState(() {
                if (wert ?? false) {
                  widget.angekreuzt.add(j.jahr);
                } else {
                  widget.angekreuzt.remove(j.jahr);
                }
              }),
      title: Text(
        _titel(j),
        style: thema.textTheme.bodyMedium?.copyWith(
          color: j.gesperrt ? thema.disabledColor : AppFarben.textPrimaer,
        ),
      ),
      subtitle: Text(
        j.gesperrt ? '$bleibt · $bisher' : bisher,
        style: thema.textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer),
      ),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      dense: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final klein =
        Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer);
    final nurLaufendes = widget.jahre.every((j) => j.jahr == widget.laufendesJahr);
    return AlertDialog(
      scrollable: true,
      // Auch der Titel bricht in der Textbreite um, sonst zieht er den Dialog
      // breiter als die übrigen Rückfragen.
      title: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: Text(
          nurLaufendes
              ? 'Soll ${widget.laufendesJahr} die bisherigen Angaben behalten?'
              : 'Sollen frühere Jahre die bisherigen Angaben behalten?',
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: rueckfrageTextbreite),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Für diese Jahre gibt es schon Daten zur Steuer. Angekreuzte Jahre rechnen weiter '
              'mit den bisherigen Angaben, die übrigen ab jetzt mit den neuen.',
            ),
            const SizedBox(height: Mass.abstand16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: _listenhoehe),
              child: SingleChildScrollView(
                // Die Kästchen färben ihre Zeile auf dem nächsten Material. Läge
                // es außerhalb der Liste, liefe die Farbe einer angeschnittenen
                // Zeile über den Rand der Liste hinaus.
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final j in widget.jahre) _kaestchen(j)],
                  ),
                ),
              ),
            ),
            const SizedBox(height: Mass.abstand16),
            Text('Rente und Versicherungscheck rechnen immer mit den neuen Angaben.', style: klein),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}
