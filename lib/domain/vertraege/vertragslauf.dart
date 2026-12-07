import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../jahresplan/jahresplan.dart';
import '../posten/monatswert.dart';
import '../verlauf/verlauf.dart';

/// Ein Vertrag über die Zeit: Beitragsverlauf, Beginn, Ende und Status an
/// einer Stelle zerlegt. Alle Leser rechnen hieraus, keiner zerlegt selbst.
class Vertragslauf {
  Vertragslauf({
    required double betrag,
    required this.zahlungenProJahr,
    required DateTime? beginn,
    required this.endetAm,
    required bool statusAktiv,
    Iterable<Stand<double>> staende = const [],
    required this.stichtag,
    required this.planjahr,
    required this.toleranzTage,
  })  : zaehlt = statusAktiv || endetAm != null,
        zerlegung = Verlauf<double>(ausgangswert: betrag, staende: staende)
            .zerlege(beginn: beginn, ende: endetAm);

  /// Der Betrag ab Beginn und die Beitragsänderungen innerhalb der Laufzeit
  /// bis [endetAm].
  final Zerlegung<double> zerlegung;

  /// Zahlungen im Jahr zum Intervall; null bei unbekanntem Intervall (dann
  /// ist jeder Monatswert 0).
  final int? zahlungenProJahr;
  final DateTime? endetAm;
  final DateTime stichtag;
  final int planjahr;

  /// Die Toleranz des Zahlungschecks in Tagen: Eine Zahlung so kurz vor oder
  /// nach einer Beitragsänderung darf schon dem neuen oder noch dem alten
  /// Beitrag gelten.
  final int toleranzTage;

  /// Ob der Vertrag überhaupt zählt: Nein nur, wenn er nicht „Aktiv“ ist und
  /// kein Enddatum hat – ein gekündigter Vertrag ohne Ende zählt nirgends.
  final bool zaehlt;

  /// Je Abschnitt der Laufzeit ein Planeintrag, der früheste zuerst; leer,
  /// wenn der Vertrag nicht zählt.
  List<PlanVertrag> get abschnitte => zaehlt
      ? [
          for (final a in zerlegung.abschnitte)
            (monatlich: monatswert(a.wert, zahlungenProJahr), beginn: a.von, ende: a.bis),
        ]
      : const [];

  /// Ob der Vertrag an [tag] läuft. Der Beginn spielt dabei keine Rolle: Ein
  /// Vertrag, der erst noch beginnt, zählt am Stichtag schon mit.
  bool laeuftAm(DateTime tag) {
    final ende = endetAm;
    return zaehlt && (ende == null || !nurDatum(tag).isAfter(nurDatum(ende)));
  }

  bool get laeuftAmStichtag => laeuftAm(stichtag);

  /// Der Beitrag an [tag]; vor dem Beginn der Ausgangswert, nach dem Ende der
  /// letzte.
  double betragAm(DateTime tag) => zerlegung.wertAm(tag);

  double get betragAmStichtag => betragAm(stichtag);

  /// Der Monatswert am Stichtag; 0, wenn der Vertrag dann nicht läuft.
  double get monatlichAmStichtag =>
      laeuftAmStichtag ? monatswert(betragAmStichtag, zahlungenProJahr) : 0;

  /// Was der Vertrag im Monat von [monat] kostet: Budget und Dashboard zählen
  /// ihn vom Monat seines Beginns bis zum Monat seines Endes.
  double monatlichImMonat(DateTime monat) {
    final erster = monatsanfang(monat);
    var summe = 0.0;
    for (final a in abschnitte) {
      if (aktivImMonat(beginn: a.beginn, ende: a.ende, monat: erster)) summe += a.monatlich;
    }
    return summe;
  }

  /// Was der Vertrag im Planjahr kostet, Monat für Monat addiert.
  double get sollImPlanjahr => summeImJahr(abschnitte, planjahr);

  /// Die nächste Beitragsänderung nach dem Stichtag innerhalb der Laufzeit;
  /// ruhende zählen nicht.
  Stand<double>? get naechsteAenderung => zerlegung.naechsterNach(stichtag);

  /// Alle gespeicherten Beitragsänderungen, auch ruhende, die früheste zuerst.
  List<Stand<double>> get staende => zerlegung.verlauf.staende;

  /// Die Beitragsänderungen außerhalb der Laufzeit, die nirgends zählen.
  List<Stand<double>> get ruhend => zerlegung.ruhend;

  /// Die Abweichung einer Zahlung über [betrag] vom [zahlungstag], auf Cent
  /// gerundet: die betragsmäßig kleinste zum Beitrag am Zahlungstag, eine
  /// Toleranz später oder eine Toleranz früher. So passen die vorab gezahlte
  /// und die verspätete Rate um eine Beitragsänderung. Bei Gleichstand gilt
  /// der Zahlungstag, danach der spätere Tag.
  double abweichungFuerZahlung(double betrag, DateTime zahlungstag) {
    var kleinste = round(betrag - betragAm(zahlungstag), 2);
    for (final tag in [
      plusTage(zahlungstag, toleranzTage),
      plusTage(zahlungstag, -toleranzTage),
    ]) {
      final abweichung = round(betrag - betragAm(tag), 2);
      if (abweichung.abs() < kleinste.abs()) kleinste = abweichung;
    }
    return kleinste;
  }
}

/// Die Summe der Monatswerte im [jahr]: Monat für Monat von Januar bis
/// Dezember die Abschnitte, die im Monat zählen, in ihrer Reihenfolge ab 0
/// addiert. Die feste Reihenfolge hält auch die letzte Stelle des Ergebnisses
/// fest.
double summeImJahr(Iterable<PlanVertrag> abschnitte, int jahr) {
  var summe = 0.0;
  for (var m = 1; m <= 12; m++) {
    final monat = DateTime.utc(jahr, m);
    for (final a in abschnitte) {
      if (aktivImMonat(beginn: a.beginn, ende: a.ende, monat: monat)) summe += a.monatlich;
    }
  }
  return summe;
}
