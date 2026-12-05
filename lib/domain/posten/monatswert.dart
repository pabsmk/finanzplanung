import '../../core/excel/datum.dart';

/// Monatswert eines wiederkehrenden Postens: `Betrag × Zahlungen p. a. / 12`
/// (Spalte „Monatlich“ in tblEinnahmen, tblAusgaben und tblVertraege).
///
/// Ein unbekanntes Intervall ergibt wie in Excel (`IFERROR(…; 0)`) den Wert 0.
double monatswert(double betrag, int? zahlungenProJahr) =>
    zahlungenProJahr == null ? 0 : betrag * zahlungenProJahr / 12;

/// Wo ein wiederkehrender Posten am Stichtag steht.
enum Postenstatus {
  /// Beginnt erst nach dem Stichtag.
  zukuenftig,
  aktiv,

  /// Endete vor dem Stichtag.
  beendet,
}

/// Status eines Postens am [tag]. Aktiv ist er wie im Dashboard der
/// Finanzmappe, wenn er spätestens am Tag begonnen hat und frühestens am Tag
/// endet; fehlt Beginn oder Ende, gilt er nach dieser Seite unbegrenzt.
Postenstatus postenstatus({DateTime? beginn, DateTime? ende, required DateTime tag}) {
  if (beginn != null && beginn.isAfter(tag)) return Postenstatus.zukuenftig;
  if (ende != null && ende.isBefore(tag)) return Postenstatus.beendet;
  return Postenstatus.aktiv;
}

/// Ob ein Posten im Monat von [monat] zählt (Jahresplan!C6): Er hat spätestens
/// am Monatsletzten begonnen und endet frühestens am Monatsersten. Fehlt
/// Beginn oder Ende, gilt der Posten nach dieser Seite unbegrenzt.
bool aktivImMonat({DateTime? beginn, DateTime? ende, required DateTime monat}) {
  final erster = monatsanfang(monat);
  final letzter = eomonth(monat);
  final begonnen = beginn == null || !beginn.isAfter(letzter);
  final nichtBeendet = ende == null || !ende.isBefore(erster);
  return begonnen && nichtBeendet;
}
