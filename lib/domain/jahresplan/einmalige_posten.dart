/// Einmalige Posten – Nachzahlungen und Guthaben: ob sie bezahlt, offen oder
/// überfällig sind und mit welchem Tag und Betrag sie im Plan zählen. Die
/// Datei hängt weder von drift noch von der Datenbank ab.
library;

import '../../core/excel/datum.dart';
import '../../core/format.dart' show euro, zahlAusText;
import '../termine/termine.dart' show anlassTag;

/// Wie es um einen einmaligen Posten steht.
enum Postenzustand {
  /// Noch nicht fällig oder ohne Fälligkeit.
  offen,

  /// Fällig vor heute, am Tag „offen ab“ oder danach, und nicht abgehakt.
  ueberfaellig,

  /// „Bezahlt am“ ist eingetragen.
  bezahlt,

  /// Fällig vor dem Tag „offen ab“ und nicht abgehakt: gilt als erledigt.
  frueher,
}

/// Der Zustand eines einmaligen Postens am [stichtag].
///
/// [offenAb] ist der Tag, an dem die App das Abhaken zum ersten Mal kannte;
/// was davor fällig war und nicht abgehakt ist, gilt als erledigt. Fehlt er
/// (`null`), ist kein Posten überfällig. Geprüft wird in dieser Reihenfolge:
/// Mit [bezahltAm] ist der Posten bezahlt – auch ohne Fälligkeit und auch mit
/// einem Tag in der Zukunft. Ohne Fälligkeit oder mit einer Fälligkeit am
/// [stichtag] oder später ist er offen. Liegt die Fälligkeit vor [offenAb],
/// zählt er als früher, sonst als überfällig. Liegt [offenAb] nach dem
/// [stichtag], ist damit jeder vergangene, nicht bezahlte Posten früher.
///
/// Verglichen werden nur Kalendertage; eine Uhrzeit ändert nichts. Ob der
/// Posten im Plan berücksichtigt wird, spielt hier keine Rolle – den
/// Ausschluss nehmen die Verbraucher vor.
Postenzustand postenzustand({
  required DateTime? faelligAm,
  required DateTime? bezahltAm,
  required DateTime stichtag,
  required DateTime? offenAb,
}) {
  if (bezahltAm != null) return Postenzustand.bezahlt;
  if (faelligAm == null) return Postenzustand.offen;
  final faellig = nurDatum(faelligAm);
  if (!faellig.isBefore(nurDatum(stichtag))) return Postenzustand.offen;
  if (offenAb == null || faellig.isBefore(nurDatum(offenAb))) {
    return Postenzustand.frueher;
  }
  return Postenzustand.ueberfaellig;
}

/// Was „Bezahlt am“ beim Abhaken vorbelegt: der eingetragene Tag, bei einem
/// früheren Posten die Fälligkeit, sonst heute – immer ohne Uhrzeit.
///
/// Ein früherer Posten galt als erledigt und ist meist zur Fälligkeit gezahlt
/// worden. Mit dem heutigen Tag wanderte er in den laufenden Monat und zählte
/// in der Prognose doppelt, weil die Summe der Konten die Zahlung schon
/// enthält.
DateTime vorgabeBezahltAm({
  required DateTime? faelligAm,
  required DateTime? bezahltAm,
  required Postenzustand zustand,
  required DateTime stichtag,
}) =>
    switch (zustand) {
      Postenzustand.bezahlt => nurDatum(bezahltAm!),
      Postenzustand.frueher => nurDatum(faelligAm!),
      Postenzustand.offen || Postenzustand.ueberfaellig => nurDatum(stichtag),
    };

/// Der Tag, an dem der Posten im Plan zählt: der Tag der Zahlung, sonst die
/// Fälligkeit.
DateTime? wirksamerTag({required DateTime? faelligAm, required DateTime? bezahltAm}) =>
    bezahltAm ?? faelligAm;

/// Der Betrag, mit dem der Posten im Plan zählt: der tatsächliche, wenn
/// „bezahlt am“ und ein tatsächlicher Betrag eingetragen sind, sonst der
/// geplante. Ein tatsächlicher Betrag ohne „bezahlt am“ wird übergangen.
///
/// Ohne tatsächlichen Betrag kommt [betrag] selbst zurück, ohne damit zu
/// rechnen – so bleibt ohne Haken jedes Bit des Plans gleich.
double wirksamerBetrag({
  required double betrag,
  required DateTime? bezahltAm,
  required double? istBetrag,
}) {
  if (bezahltAm != null && istBetrag != null) return istBetrag;
  return betrag;
}

/// Tatsächlicher minus geplanter Betrag, mit Vorzeichen; ohne tatsächlichen
/// Betrag 0. `null`, solange der Posten nicht bezahlt ist. Gerechnet wird mit
/// beiden Beträgen so, wie sie dastehen: Der Unterschied passt damit auch
/// dann zu den Beträgen daneben, wenn der geplante mehr Nachkommastellen hat,
/// und ist genau dann 0, wenn [weichtVomPlanAb] keine Abweichung sieht.
double? postenunterschied({
  required double betrag,
  required DateTime? bezahltAm,
  required double? istBetrag,
}) =>
    bezahltAm == null ? null : _wieAngezeigt(istBetrag ?? betrag) - _wieAngezeigt(betrag);

/// Der Betrag, wie er überall in der App dasteht: auf den Cent gerundet vom
/// selben Formatierer.
double _wieAngezeigt(double betrag) => zahlAusText(euro(betrag)) ?? betrag;

/// Ob der tatsächliche Betrag [istBetrag] vom geplanten [betrag] abweicht;
/// ohne tatsächlichen Betrag nie. Verglichen werden beide so, wie sie
/// dastehen – auf den Cent gerundet vom selben Formatierer wie überall in der
/// App: Ein geplanter Betrag mit mehr Nachkommastellen weicht von einem gleich
/// aussehenden tatsächlichen nicht ab, und jede Abweichung ist eine, die man
/// sieht. Selbst gerundet, etwa über „mal 100“, käme bei -100,005 als
/// Gleitkommazahl ein Cent mehr heraus, als dasteht.
bool weichtVomPlanAb({required double betrag, required double? istBetrag}) =>
    istBetrag != null && euro(istBetrag) != euro(betrag);

/// Der Betrag, mit dem die Übernahme ins Folgejahr den Posten vorbelegt: der
/// tatsächliche samt Vorzeichen, wenn der Posten bezahlt ist und der
/// tatsächliche Betrag mindestens einen halben Cent ausmacht; sonst der
/// geplante. Ein tatsächlicher Betrag von 0 belegt also mit dem Plan vor.
double uebernahmebetrag({
  required double betrag,
  required DateTime? bezahltAm,
  required double? istBetrag,
}) {
  if (bezahltAm != null && istBetrag != null && istBetrag.abs() >= 0.005) {
    return istBetrag;
  }
  return betrag;
}

/// Der Tag „offen ab“ aus dem Wert der Einstellung; `null` bei `null`, '' und
/// allem, was nicht genau ein echter Kalendertag `JJJJ-MM-TT` ist – auch mit
/// Leerzeichen davor oder dahinter.
DateTime? offenAbAusText(String? text) => text == null ? null : anlassTag(text);

/// Ein überfälliger Posten, wie Prognose und Startseite ihn brauchen.
typedef UeberfaelligerPosten = ({DateTime faelligAm, double betrag});

/// Anzahl und Summe (mit Vorzeichen: Nachzahlung −, Guthaben +).
typedef Postensumme = ({int anzahl, double summe});

/// Anzahl und Summe der Beträge von [posten], in der gegebenen Reihenfolge
/// addiert, beginnend bei 0.
Postensumme ueberfaelligeSumme(Iterable<UeberfaelligerPosten> posten) {
  var anzahl = 0;
  var summe = 0.0;
  for (final p in posten) {
    anzahl++;
    summe += p.betrag;
  }
  return (anzahl: anzahl, summe: summe);
}
