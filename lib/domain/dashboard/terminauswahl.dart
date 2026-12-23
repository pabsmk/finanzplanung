import 'dart:math' as math;

import '../termine/termine.dart';

/// Höchstens so viele Termine zeigt die Karte „Nächste Termine“.
const terminkarteZeilen = 6;

/// Was die Karte „Nächste Termine“ aus der Terminliste zeigt.
class Terminauswahl {
  const Terminauswahl({
    required this.zeilen,
    required this.weitere,
    required this.weitereDringend,
    required this.dringend,
  });

  /// Die gezeigten Termine in der Reihenfolge der Liste.
  final List<Termin> zeilen;

  /// Termine der Liste, die nicht gezeigt werden.
  final int weitere;

  /// Davon überfällig oder in höchstens 30 Tagen fällig.
  final int weitereDringend;

  /// Überfällige und dringende Termine der ganzen Liste.
  final int dringend;

  /// Es gibt Termine, aber keinen dringenden: Die Karte sagt das über den Zeilen.
  bool get nichtsDringendes => dringend == 0 && zeilen.isNotEmpty;
}

/// Ob [t] überfällig ist oder in höchstens 30 Tagen ansteht – genau die
/// Termine, die [Terminliste.dringend] zählt.
bool istDringend(Termin t) =>
    t.dringlichkeit == Dringlichkeit.ueberfaellig || t.dringlichkeit == Dringlichkeit.dringend;

/// Die Termine für die Karte: zuerst die dringenden der [liste] in ihrer
/// Reihenfolge, höchstens [hoechstens]; ist noch Platz, die nächsten Termine
/// der Liste.
///
/// Weil die Liste nach Datum sortiert ist, stehen die dringenden ohnehin vorn;
/// die Regel steht trotzdem ausdrücklich da, damit sie lesbar bleibt. Die
/// Auswahl filtert, sortiert und zählt keine Tage selbst.
Terminauswahl waehleTermine(Terminliste liste, {int hoechstens = terminkarteZeilen}) {
  assert(hoechstens >= 0, 'Die Karte zeigt keine negative Zahl von Zeilen.');
  final dringende = [for (final t in liste.termine) if (istDringend(t)) t];
  final uebrige = [for (final t in liste.termine) if (!istDringend(t)) t];
  final zeilen = [
    ...dringende.take(hoechstens),
    ...uebrige.take(hoechstens - math.min(hoechstens, dringende.length)),
  ];
  final dringend = liste.dringend;
  return Terminauswahl(
    zeilen: zeilen,
    weitere: liste.termine.length - zeilen.length,
    weitereDringend: dringend - zeilen.where(istDringend).length,
    dringend: dringend,
  );
}

/// Text der Fußzeile; `null`, wenn nichts weiter in der Liste steht.
String? weitereText(Terminauswahl auswahl) {
  final weitere = auswahl.weitere;
  final davon = auswahl.weitereDringend;
  if (weitere <= 0) return null;
  if (davon <= 0) {
    return weitere == 1 ? '+ 1 weiterer Termin' : '+ $weitere weitere Termine';
  }
  if (davon >= weitere) {
    return weitere == 1
        ? '+ 1 weiterer dringender Termin'
        : '+ $weitere weitere dringende Termine';
  }
  return '+ $weitere weitere Termine, davon $davon dringend';
}
