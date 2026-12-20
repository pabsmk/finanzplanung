import 'package:material_ui/material_ui.dart';

import '../../data/buchungen_repository.dart' show buchungskategorieUmbuchung;
import '../../data/db/datenbank.dart' show KontoZeile;
import '../../domain/konten/konten.dart' show istSparkonto;
import '../design/tokens.dart';
import 'konten_anbieter.dart' show kontoAnzeige;

/// Welche Konten das Feld „Gegenkonto“ anbietet; [gesperrt] heißt, das Feld
/// lässt keine Wahl zu.
typedef Gegenkontoangebot = ({List<KontoZeile> konten, bool gesperrt});

/// Die Konten für das Feld „Gegenkonto“ bei der Kategorie [kategorie]: zu
/// „Umbuchung“ jedes offene Konto, zu einer Kategorie der Ausgaben an einer
/// Abbuchung ([abgang]) jedes offene Sparkonto – eine Sparrate bleibt Ausgabe –,
/// sonst keines, und das Feld ist gesperrt; ebenso ohne Kategorie und bei
/// einer Kategorie nur der [einnahmen]. Das Konto [ohneKonto] (das der
/// Buchung selbst) fehlt immer. Ein schon [gespeichert]es Konto steht mit in
/// der Liste, auch wenn es geschlossen ist oder sonst nicht angeboten würde,
/// damit das Feld es nennen kann.
Gegenkontoangebot gegenkontoangebot({
  required List<KontoZeile> konten,
  required String? kategorie,
  required List<String> einnahmen,
  required List<String> ausgaben,
  required bool abgang,
  int? ohneKonto,
  int? gespeichert,
}) {
  final umbuchung = kategorie == buchungskategorieUmbuchung;
  final sparrate = abgang && kategorie != null && !umbuchung && ausgaben.contains(kategorie);
  if (!umbuchung && !sparrate) return (konten: const [], gesperrt: true);
  final geordnet = [...konten]
    ..sort((a, b) => a.position != b.position ? a.position - b.position : a.id - b.id);
  return (
    konten: [
      for (final k in geordnet)
        if (k.id != ohneKonto &&
            (k.id == gespeichert || k.geschlossenAm == null && (umbuchung || istSparkonto(k.art))))
          k,
    ],
    gesperrt: false,
  );
}

/// Das Feld „Gegenkonto“: zuerst „–“ (kein Konto), dann die Konten des
/// [angebot]s. Ein [wert] außerhalb des Angebots steht trotzdem als gewählter
/// Eintrag da, ein unbekannter als „unbekanntes Konto“. Mit [hinweis] ist das
/// Feld Pflicht: Es hat kein „–“, zeigt leer „Bitte wählen“ und darunter
/// klein den Hinweis. [hilfetext] steht wie bei jedem Feld darunter, auf
/// höchstens [hilfezeilen] Zeilen.
class Gegenkontofeld extends StatelessWidget {
  const Gegenkontofeld({
    super.key,
    required this.angebot,
    required this.wert,
    required this.onChanged,
    this.hilfetext,
    this.hinweis,
    this.hilfezeilen = 3,
  });

  final Gegenkontoangebot angebot;

  /// Das gewählte Konto; null heißt „–“ bzw. beim Pflichtfeld „noch keines“.
  final int? wert;
  final ValueChanged<int?> onChanged;
  final String? hilfetext, hinweis;
  final int hilfezeilen;

  @override
  Widget build(BuildContext context) {
    final pflicht = hinweis != null;
    final wert = this.wert;
    final ids = [for (final k in angebot.konten) k.id];
    final fremd = wert != null && !ids.contains(wert);
    Text zeile(String t) => Text(t, maxLines: 1, overflow: TextOverflow.ellipsis);
    final leer = pflicht && wert == null;
    return DropdownButtonFormField<int?>(
      // Ein neues Angebot oder ein von außen gesetzter Wert baut das Feld neu.
      key: ValueKey((wert, angebot.gesperrt, ids.join(','))),
      isExpanded: true,
      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
      initialValue: wert,
      hint: pflicht ? const Text('Bitte wählen') : null,
      decoration: InputDecoration(
        labelText: 'Gegenkonto',
        helperText: leer ? hinweis : hilfetext,
        helperMaxLines: hilfezeilen,
        helperStyle: leer
            ? Theme.of(context).textTheme.bodySmall?.copyWith(color: AppFarben.textSekundaer)
            : null,
      ),
      items: [
        if (!pflicht) DropdownMenuItem<int?>(value: null, child: zeile('–')),
        for (final k in angebot.konten)
          DropdownMenuItem<int?>(value: k.id, child: zeile(kontoAnzeige(k))),
        if (fremd) DropdownMenuItem<int?>(value: wert, child: zeile('unbekanntes Konto')),
      ],
      onChanged: angebot.gesperrt ? null : onChanged,
    );
  }
}
