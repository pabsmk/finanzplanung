/// Rundungsfunktionen mit dem Verhalten der gleichnamigen Excel-Funktionen.
library;

import 'dart:math' as math;

/// Excel rechnet mit 15 signifikanten Stellen. Ohne diese Glättung würde z. B.
/// 1,005 (binär 1,00499999…) auf 1,00 statt wie in Excel auf 1,01 gerundet.
double _geglaettet(double x) => double.parse(x.toStringAsPrecision(15));

/// `ROUND(x; stellen)` – kaufmännisch, bei 5 von der Null weg.
double round(double x, [int stellen = 0]) {
  if (x.isNaN || x.isInfinite) return x;
  final faktor = math.pow(10, stellen).toDouble();
  final skaliert = _geglaettet(x.abs() * faktor);
  final ergebnis = (skaliert + 0.5).floorToDouble() / faktor;
  return x < 0 ? -ergebnis : ergebnis;
}

/// `ROUNDUP(x; stellen)` – immer von der Null weg.
double roundUp(double x, [int stellen = 0]) {
  if (x.isNaN || x.isInfinite) return x;
  final faktor = math.pow(10, stellen).toDouble();
  final ergebnis = _geglaettet(x.abs() * faktor).ceilToDouble() / faktor;
  return x < 0 ? -ergebnis : ergebnis;
}
