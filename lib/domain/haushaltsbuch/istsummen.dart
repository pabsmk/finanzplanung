import '../../core/excel/datum.dart';

/// Eine Ist-Buchung aus dem Haushaltsbuch (tblBuchungen).
typedef Buchung = ({DateTime datum, bool einnahme, double betrag});

/// Summen einer Menge von Buchungen.
class IstSumme {
  const IstSumme({required this.einnahmen, required this.ausgaben});

  final double einnahmen;
  final double ausgaben;

  double get saldo => einnahmen - ausgaben;
}

/// Summiert Einnahmen und Ausgaben der [buchungen].
///
/// [weitereAusgaben] sind Beträge, die nicht im Haushaltsbuch stehen, aber zu
/// den Ist-Ausgaben zählen: Der Jahresplan der Finanzmappe rechnet dort die
/// Zahlungen auf Verträge und Kredite hinzu.
IstSumme istSumme(Iterable<Buchung> buchungen, {Iterable<double> weitereAusgaben = const []}) {
  var einnahmen = 0.0;
  var ausgaben = weitereAusgaben.fold<double>(0, (summe, betrag) => summe + betrag);
  for (final b in buchungen) {
    if (b.einnahme) {
      einnahmen += b.betrag;
    } else {
      ausgaben += b.betrag;
    }
  }
  return IstSumme(einnahmen: einnahmen, ausgaben: ausgaben);
}

/// Ob [datum] im Kalendermonat von [monat] liegt (Spalte „Monat“ der Tabellen
/// tblBuchungen und tblZahlungen).
bool imMonat(DateTime datum, DateTime monat) => monatsnummer(datum) == monatsnummer(monat);
