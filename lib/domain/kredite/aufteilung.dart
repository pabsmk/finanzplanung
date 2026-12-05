import '../../core/excel/runden.dart';
import 'kreditrechner.dart';

/// Wer bei der internen Aufteilung vorn liegt (Spalte „Hinweis“, Blatt
/// Kredite, „Aufteilung nach Personen“).
enum Ausgleichshinweis { keineZahlungen, ausgeglichen, person1HatMehrGetilgt, person2HatMehrGetilgt }

/// Wie sich Rate, Zahlungen und Restschuld eines Kredits auf die beiden
/// Personen verteilen.
class Kreditaufteilung {
  const Kreditaufteilung({
    required this.anteil1,
    required this.rate1,
    required this.rate2,
    required this.raten1,
    required this.raten2,
    required this.sondertilgung1,
    required this.sondertilgung2,
    required this.ausgleich1,
    required this.restschuldIntern1,
    required this.restschuldIntern2,
    required this.hinweis,
  });

  /// Anteil von Person 1 (0..1); Person 2 trägt den Rest.
  final double anteil1;
  double get anteil2 => 1 - anteil1;

  /// Anteilige Monatsrate.
  final double rate1;
  final double rate2;

  /// Bis zum Stichtag gezahlte Raten; gemeinsame Zahlungen zählen anteilig.
  final double raten1;
  final double raten2;
  final double sondertilgung1;
  final double sondertilgung2;

  double get getilgt1 => raten1 + sondertilgung1;
  double get getilgt2 => raten2 + sondertilgung2;

  /// Was Person 1 über ihren Anteil hinaus gezahlt hat; negativ, wenn sie im
  /// Rückstand ist. Für Person 2 gilt derselbe Betrag mit umgekehrtem Vorzeichen.
  final double ausgleich1;
  double get ausgleich2 => -ausgleich1;

  /// Anteil an der Restschuld, korrigiert um den Ausgleich.
  final double restschuldIntern1;
  final double restschuldIntern2;
  final Ausgleichshinweis hinweis;
}

/// Verteilt einen Kredit nach [anteilPerson1] auf die beiden Personen.
///
/// Wie in der Finanzmappe zählen alle Zahlungen bis zum [stichtag], auch die
/// vor „Erfasst ab“.
Kreditaufteilung berechneAufteilung({
  required double anteilPerson1,
  required double monatsrate,
  required double restschuldIst,
  required Iterable<Kreditzahlung> zahlungen,
  required DateTime stichtag,
}) {
  final anteil2 = 1 - anteilPerson1;
  var raten1 = 0.0, raten2 = 0.0, sonder1 = 0.0, sonder2 = 0.0;
  for (final z in zahlungen.where((z) => !z.datum.isAfter(stichtag))) {
    final (teil1, teil2) = switch (z.gezahltVon) {
      Zahler.person1 => (z.betrag, 0.0),
      Zahler.person2 => (0.0, z.betrag),
      Zahler.gemeinsam => (z.betrag * anteilPerson1, z.betrag * anteil2),
    };
    if (z.sondertilgung) {
      sonder1 += teil1;
      sonder2 += teil2;
    } else {
      raten1 += teil1;
      raten2 += teil2;
    }
  }

  final getilgt1 = raten1 + sonder1;
  final getilgt2 = raten2 + sonder2;
  final ausgleich1 = round(getilgt1 - (getilgt1 + getilgt2) * anteilPerson1, 2);

  final Ausgleichshinweis hinweis;
  if (getilgt1 + getilgt2 == 0) {
    hinweis = Ausgleichshinweis.keineZahlungen;
  } else if (ausgleich1.abs() < 1) {
    hinweis = Ausgleichshinweis.ausgeglichen;
  } else {
    hinweis = ausgleich1 > 0
        ? Ausgleichshinweis.person1HatMehrGetilgt
        : Ausgleichshinweis.person2HatMehrGetilgt;
  }

  return Kreditaufteilung(
    anteil1: anteilPerson1,
    rate1: monatsrate * anteilPerson1,
    rate2: monatsrate * anteil2,
    raten1: raten1,
    raten2: raten2,
    sondertilgung1: sonder1,
    sondertilgung2: sonder2,
    ausgleich1: ausgleich1,
    restschuldIntern1: restschuldIst * anteilPerson1 - ausgleich1,
    restschuldIntern2: restschuldIst * anteil2 + ausgleich1,
    hinweis: hinweis,
  );
}
