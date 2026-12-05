/// Vermögensart, deren Stände als Notgroschen zählen.
const artNotgroschen = 'Tagesgeld';

/// Was die Übersicht von einer Vermögensposition braucht.
typedef Vermoegenswert = ({String art, double stand, bool liquide});

/// Die Übersicht des Blatts Vermögen.
class Vermoegensuebersicht {
  const Vermoegensuebersicht({
    required this.gesamt,
    required this.liquide,
    required this.verbindlichkeiten,
    required this.notgroschen,
    required this.notgroschenZiel,
    required this.reichweiteMonate,
    required this.notgroschenMonate,
    required this.nachArt,
  });

  /// Summe aller Positionen.
  final double gesamt;

  /// Davon kurzfristig verfügbar.
  final double liquide;

  /// Restschuld aller Kredite nach den erfassten Zahlungen.
  final double verbindlichkeiten;

  /// Summe der Positionen der Art [artNotgroschen].
  final double notgroschen;

  /// So viel sollte der Notgroschen betragen: die gewünschte Zahl von
  /// Monatsausgaben.
  final double notgroschenZiel;

  /// Wie viele Monatsausgaben der Notgroschen deckt.
  final double reichweiteMonate;

  /// Die in den Einstellungen gewünschte Reichweite.
  final double notgroschenMonate;

  /// Summe je Vermögensart in der Reihenfolge der Liste.
  final List<({String art, double stand})> nachArt;

  double get netto => gesamt - verbindlichkeiten;

  bool get notgroschenErreicht => reichweiteMonate >= notgroschenMonate;
}

/// Fasst die [positionen] zusammen.
///
/// [ausgabenMonat] sind die durchschnittlichen Gesamtausgaben eines Monats
/// laut Jahresplan; an ihnen misst sich der Notgroschen. Arten außerhalb der
/// Liste [arten] bekommen eine eigene Zeile am Ende.
Vermoegensuebersicht berechneVermoegen({
  required Iterable<Vermoegenswert> positionen,
  required Iterable<String> arten,
  required double verbindlichkeiten,
  required double ausgabenMonat,
  required double notgroschenMonate,
}) {
  double summe(bool Function(Vermoegenswert p) passt) =>
      positionen.where(passt).fold(0, (s, p) => s + p.stand);
  final notgroschen = summe((p) => p.art == artNotgroschen);
  return Vermoegensuebersicht(
    gesamt: summe((_) => true),
    liquide: summe((p) => p.liquide),
    verbindlichkeiten: verbindlichkeiten,
    notgroschen: notgroschen,
    notgroschenZiel: notgroschenMonate * ausgabenMonat,
    reichweiteMonate: ausgabenMonat == 0 ? 0 : notgroschen / ausgabenMonat,
    notgroschenMonate: notgroschenMonate,
    nachArt: [
      for (final art in {...arten, for (final p in positionen) p.art})
        (art: art, stand: summe((p) => p.art == art)),
    ],
  );
}
