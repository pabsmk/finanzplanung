import '../../core/excel/datum.dart';
import 'monatswert.dart';

/// Eine Einnahme oder Ausgabe, wie „Daten prüfen“ sie ansieht, um früher
/// geteilte Einträge zu finden.
typedef Pruefposten = ({
  /// Die Tabelle des Postens: „einnahmen“ oder „ausgaben“.
  String tabelle,
  int id,
  String bezeichnung,
  String kategorie,

  /// Nur bei Ausgaben: „Fix“ oder „Variabel“.
  String? kostenart,
  String intervall,
  double betrag,
  DateTime? beginn,
  DateTime? ende,

  /// Wie viele Betragsänderungen zum Posten gespeichert sind.
  int staende,

  /// Ob mindestens eine davon außerhalb von Beginn und Ende liegt und deshalb
  /// nicht zählt.
  bool ruhend,
});

/// Die Ketten aus [posten] (alle aus einer Tabelle), die sich zu einem
/// Eintrag mit Betragsverlauf zusammenführen lassen – in der Reihenfolge, in
/// der sie gefunden werden, jede Kette in ihrer Reihenfolge.
///
/// Zusammenführbar ist eine Kette nur, wenn das Ergebnis genau so rechnet wie
/// vorher: Sie hat mindestens zwei Glieder, alle Glieder tragen dieselbe
/// Kategorie und Kostenart, jedes außer dem ersten beginnt an einem
/// Monatsersten (dort gilt eine Betragsänderung), keines endet vor seinem
/// Beginn, und keines hat eine Betragsänderung, die schon jetzt nicht zählt.
List<List<Pruefposten>> zusammenfuehrbareKetten(List<Pruefposten> posten) {
  // Für die Erkennung zählen nur Bezeichnung, Intervall, Beginn und Ende; jeder
  // Posten steht hier mit genau einem Glied, eine Nummer verbände nichts.
  final ketten = postenketten([
    for (final p in posten)
      (
        posten: null,
        bezeichnung: p.bezeichnung,
        intervall: p.intervall,
        zahlungenProJahr: null,
        betrag: p.betrag,
        beginn: p.beginn,
        ende: p.ende,
      ),
  ]);
  bool zusammenfuehrbar(List<Pruefposten> kette) {
    if (kette.length < 2) return false;
    final erstes = kette.first;
    for (final (i, g) in kette.indexed) {
      if (g.kategorie != erstes.kategorie || g.kostenart != erstes.kostenart) return false;
      final beginn = g.beginn;
      if (i > 0 && (beginn == null || beginn.day != 1)) return false;
      final ende = g.ende;
      if (beginn != null && ende != null && nurDatum(ende).isBefore(nurDatum(beginn))) {
        return false;
      }
      if (g.ruhend) return false;
    }
    return true;
  }

  return [
    for (final indizes in ketten)
      if ([for (final i in indizes) posten[i]] case final kette when zusammenfuehrbar(kette))
        kette,
  ];
}
