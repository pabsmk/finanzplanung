import 'dart:math' as math;

import '../../core/excel/runden.dart';
import '../konten/kontostand.dart' show istGueltigerBetrag;
import 'erklaerung.dart';
import 'steuerbelege.dart';

/// Teilt einen Betrag auf den Cent genau in zwei Hälften für Person 1 und
/// Person 2; bei einer ungeraden Zahl von Cent bekommt Person 1 den letzten.
///
/// Gerechnet wird mit ganzen Cent als Kommazahl: Eine ganze Zahl von 64 Bit
/// bliebe bei sehr großen Beträgen ohne Fehler an ihrer Grenze stehen. Ein Betrag,
/// der sich nicht in Cent ausdrücken lässt, wird nicht geteilt ([UnsupportedError]).
(double, double) haelften(double betrag) {
  if (!istGueltigerBetrag(betrag)) {
    throw UnsupportedError('Der Betrag ist keine gültige Zahl ($betrag)');
  }
  final cent = round(betrag * 100);
  final person2 = (cent / 2).truncateToDouble();
  // „+ 0.0“ macht aus -0 eine 0.
  return ((cent - person2) / 100 + 0.0, person2 / 100 + 0.0);
}

/// Teilt Kapitalerträge oder einbehaltene Kapitalertragsteuer auf zwei
/// Erklärungen auf. Eigene Beträge gelten; hat nur eine Person einen, bekommt
/// die andere den Rest des Betrags im Haushalt, mindestens 0. Ohne eigene
/// Beträge zählt er je zur Hälfte.
(double, double) kapitalAufteilen({
  required double haushalt,
  required double? person1,
  required double? person2,
}) {
  final eigen1 = person1 == null ? null : round(person1, 2);
  final eigen2 = person2 == null ? null : round(person2, 2);
  double rest(double eigen) => round(math.max(0.0, haushalt - eigen), 2);
  return switch ((eigen1, eigen2)) {
    (final a?, final b?) => (a, b),
    (final a?, null) => (a, rest(a)),
    (null, final b?) => (rest(b), b),
    (null, null) => haelften(haushalt),
  };
}

/// Was der [person] aus einem Bereich zusteht.
///
/// Bei einer gemeinsamen Erklärung ihre eigenen Belege und die ungerundete
/// Hälfte der gemeinsamen. Bei zwei Erklärungen wird die Summe der
/// gemeinsamen Belege eines Bereichs auf den Cent geteilt, nicht jeder Beleg
/// für sich. Bei einer Person im Haushalt zählen gemeinsame Belege ganz bei
/// Person 1; Person 2 behält nur ihre eigenen, die nirgends eingehen.
double Function(Steuerbereich) belegeFuer(
  Belegauswertung belege,
  Belegperson person,
  Steuerform form,
) {
  assert(person != Belegperson.gemeinsam, 'Belege rechnen immer bei einer der beiden Personen.');
  double gemeinsam(Steuerbereich bereich) => belege.summeVon(bereich, Belegperson.gemeinsam);
  final erste = person == Belegperson.person1;
  return switch (form) {
    Steuerform.zusammen => (bereich) => belege.anteil(bereich, person),
    Steuerform.einzeln || Steuerform.unverheiratet => (bereich) {
        final (haelfte1, haelfte2) = haelften(gemeinsam(bereich));
        return belege.summeVon(bereich, person) + (erste ? haelfte1 : haelfte2);
      },
    Steuerform.allein => (bereich) =>
        belege.summeVon(bereich, person) + (erste ? gemeinsam(bereich) : 0),
  };
}

/// Was bei zwei Erklärungen nicht eingerechnet ist, weil für [person] sonst
/// nichts eingetragen ist: ihre Hälfte der gemeinsamen Belege – vor Quoten und
/// Höchstbeträgen –, ihr Anteil an Kapitalerträgen und einbehaltener Steuer und
/// ihr Anteil an gemeinsamen Vorauszahlungen.
typedef VerfallendeBetraege = ({
  Belegperson person,
  double belege,
  double kapitalertraege,
  double kapitalertragsteuer,
  double vorauszahlungen,
});
