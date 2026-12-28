import 'preise.dart';

/// Ein Anhalt für den Abschlag: Betrag je Zahlung und ob er aus der
/// Hochrechnung stammt statt aus der letzten Abrechnung.
typedef Abschlagsanhalt = ({double betrag, bool nachHochrechnung});

/// So viele Tage muss eine Abrechnung mindestens umfassen, damit ihr Verbrauch
/// als Jahresverbrauch gilt – eine Annahme der App.
const anhaltMindesttage = 350;

/// So viele Tage darf sie höchstens umfassen: Ein längerer Zeitraum ergäbe
/// einen zu hohen Jahresverbrauch. Ebenfalls eine Annahme der App.
const anhaltHoechsttage = 380;

/// Jahresverbrauch mal Arbeitspreis plus Grundpreis im Jahr, geteilt durch die
/// Zahl der Abschläge aus [stand]; aufgerundet mit [aufFuenfEuro].
///
/// Der Verbrauch kommt aus der [letzteAbrechnung] (erster und letzter Tag
/// zählen mit), sonst aus der [hochrechnung] auf das Abrechnungsjahr. `null`
/// ohne beides, ohne Abschlag, bei negativem Verbrauch oder wenn nichts zu
/// zahlen bliebe. Für einen Vorrat gibt es keinen Anhalt; das prüft der
/// Aufrufer.
Abschlagsanhalt? abschlagsanhalt({
  required Preisstand stand,
  required ({double verbrauch, int tage})? letzteAbrechnung,
  required double? hochrechnung,
}) {
  final anzahl = stand.abschlaegeJahr ?? 12;
  if (anzahl <= 0) return null;
  final ausAbrechnung = letzteAbrechnung != null &&
      letzteAbrechnung.tage >= anhaltMindesttage &&
      letzteAbrechnung.tage <= anhaltHoechsttage;
  final verbrauch = ausAbrechnung ? letzteAbrechnung.verbrauch : hochrechnung;
  if (verbrauch == null || verbrauch < 0) return null;
  final jeAbschlag = (verbrauch * stand.arbeitspreis + stand.grundpreisJahr) / anzahl;
  // Mit einer beschädigten Zahl bräche das Runden ab.
  if (!(jeAbschlag * 100).isFinite) return null;
  final betrag = aufFuenfEuro(jeAbschlag);
  return betrag <= 0 ? null : (betrag: betrag, nachHochrechnung: !ausAbrechnung);
}

/// Auf den Cent gerundet, dann auf volle fünf Euro aufgerundet.
///
/// Der winzige Zuschlag gleicht den Rechenrest von Gleitkomma aus: Ein genau
/// halber Cent läge sonst mitunter knapp darunter und ergäbe fünf Euro weniger.
double aufFuenfEuro(double betrag) => ((betrag * 100 + 1e-6).round() / 500).ceil() * 5.0;
