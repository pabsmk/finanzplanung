/// Wie ein Zählerstand zustande kam. Eine reine Angabe: Sie wirkt auf keine
/// Zahl, keinen Status und keine Rückfrage.
enum Ablesart {
  selbst('selbst', 'Selbst abgelesen', ''),
  versorger('versorger', 'Vom Versorger', 'vom Versorger'),
  geschaetzt('geschaetzt', 'Geschätzt', 'geschätzt');

  const Ablesart(this.schluessel, this.bezeichnung, this.kurz);

  /// So steht die Art in der Datenbank.
  final String schluessel;

  /// So steht die Art in der Auswahl.
  final String bezeichnung;

  /// Zusatz in der Liste der Ablesungen; leer beim üblichen Fall.
  final String kurz;

  /// `null` bei leerem oder unbekanntem Schlüssel.
  static Ablesart? aus(String? schluessel) =>
      values.where((a) => a.schluessel == schluessel).firstOrNull;
}
