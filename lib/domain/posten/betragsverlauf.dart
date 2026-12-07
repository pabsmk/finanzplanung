import '../verlauf/verlauf.dart';
import 'monatswert.dart';

/// Ein Stück der Laufzeit eines Postens mit einem Betrag – geformt wie ein
/// Glied, das das frühere Teilen eines Postens erzeugt hat. So rechnen
/// Jahresplan, Budget, Steuer und Einnahmencheck mit den Abschnitten genau
/// wie mit geteilten Einträgen.
typedef Postenabschnitt = ({DateTime? beginn, DateTime? ende, double betrag, double monatlich});

/// Der Betrag einer Einnahme oder Ausgabe über ihre Laufzeit: der Betrag am
/// Eintrag gilt ab Beginn, spätere Beträge stehen als Stände daneben.
class Betragsverlauf {
  Betragsverlauf({
    required double betrag,
    required this.zahlungenProJahr,
    DateTime? beginn,
    DateTime? ende,
    Iterable<Stand<double>> staende = const [],
  }) : zerlegung = Verlauf<double>(ausgangswert: betrag, staende: staende)
            .zerlege(beginn: beginn, ende: ende);

  final Zerlegung<double> zerlegung;

  /// Zahlungen im Jahr zum Intervall des Postens; null bei unbekanntem
  /// Intervall (dann ist jeder Monatswert 0).
  final int? zahlungenProJahr;

  /// Je Abschnitt der Laufzeit ein Eintrag, der früheste zuerst. Ohne Stände
  /// ist das genau einer mit Beginn, Ende und Betrag des Postens.
  List<Postenabschnitt> get abschnitte =>
      [for (final a in zerlegung.abschnitte) _postenabschnitt(a)];

  /// Der Abschnitt, der [tag] enthält; außerhalb der Laufzeit null.
  Postenabschnitt? abschnittAm(DateTime tag) {
    final a = zerlegung.abschnittAm(tag);
    return a == null ? null : _postenabschnitt(a);
  }

  /// Der Betrag an [tag]; vor dem Beginn der Ausgangswert, nach dem Ende der
  /// des letzten Abschnitts.
  double betragAm(DateTime tag) => zerlegung.wertAm(tag);

  double monatlichAm(DateTime tag) => monatswert(betragAm(tag), zahlungenProJahr);

  /// Der erste Stand nach [tag], der in der Laufzeit liegt; ruhende zählen
  /// nicht.
  Stand<double>? naechsterNach(DateTime tag) => zerlegung.naechsterNach(tag);

  /// Alle gespeicherten Stände, auch ruhende, der früheste zuerst.
  List<Stand<double>> get staende => zerlegung.verlauf.staende;

  /// Die Stände außerhalb der Laufzeit, die in keiner Rechnung zählen.
  List<Stand<double>> get ruhend => zerlegung.ruhend;

  Postenabschnitt _postenabschnitt(Abschnitt<double> a) => (
        beginn: a.von,
        ende: a.bis,
        betrag: a.wert,
        monatlich: monatswert(a.wert, zahlungenProJahr),
      );
}
