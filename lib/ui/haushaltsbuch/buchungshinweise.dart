import '../../data/db/datenbank.dart';
import '../zahlungen/zahlungshinweise.dart' show Festgehalten, festhaltetext;

bool _tagAnders(DateTime a, DateTime b) =>
    a.year != b.year || a.month != b.month || a.day != b.day;

bool _centAnders(double a, double b) => (a * 100).round() != (b * 100).round();

/// Der Text des Warnbands „abgeschlossenes Jahr“ im Buchungsdialog; `null`, wenn keins nötig ist.
///
/// [bisher] ist die gespeicherte Buchung (`null` bei „Neue Buchung“). [datum] und
/// [betrag] kommen aus den Feldern; `null` heißt leer oder unlesbar. [typ] ist der
/// gewählte Typ. [festgehalten] liefert `festgehaltenProvider`.
///
/// Beim Bearbeiten warnt das Band erst, wenn sich etwas ändert, das in die
/// archivierten Summen eingeht: Kalendertag, Cent-Betrag oder Typ.
/// Beschreibung und Kategorie zählen nicht. Ein unlesbares Feld zählt mit dem
/// gespeicherten Wert.
String? buchungsarchivtext({
  required BuchungZeile? bisher,
  required DateTime? datum,
  required double? betrag,
  required String typ,
  required Festgehalten festgehalten,
}) {
  if (bisher == null) {
    if (datum == null) return null;
    return festhaltetext(daten: [datum], restschuld: false, festgehalten: festgehalten);
  }
  final neuDatum = datum ?? bisher.datum;
  final neuBetrag = betrag ?? bisher.betrag;
  final anders = _tagAnders(bisher.datum, neuDatum) ||
      _centAnders(bisher.betrag, neuBetrag) ||
      typ != bisher.typ;
  if (!anders) return null;
  return festhaltetext(
    daten: [bisher.datum, neuDatum],
    restschuld: false,
    festgehalten: festgehalten,
  );
}
