import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';

/// Bewertung eines Sparziels (Spalte „Status“ von tblSparziele).
enum Sparzielstatus {
  /// Der Zielbetrag ist angespart.
  erreicht,

  /// Die geplante Rate reicht bis zum Zieldatum.
  imPlan,
  rateZuNiedrig,
}

/// Die berechneten Spalten eines Sparziels.
class SparzielStand {
  const SparzielStand({
    required this.fehlbetrag,
    required this.monateBisZiel,
    required this.benoetigteRate,
    required this.fortschritt,
    required this.voraussichtlichErreicht,
    required this.status,
  });

  /// Was bis zum Zielbetrag noch fehlt; nie negativ.
  final double fehlbetrag;

  /// Volle Monate bis zum Zieldatum; `null` ohne Zieldatum, 0 wenn es
  /// erreicht oder verstrichen ist.
  final int? monateBisZiel;

  /// Monatsrate, mit der das Ziel pünktlich erreicht wird.
  final double benoetigteRate;

  /// Angesparter Anteil des Zielbetrags (0..1).
  final double fortschritt;

  /// Wann das Ziel mit der geplanten Rate erreicht ist; `null`, wenn es
  /// schon erreicht ist oder keine Rate geplant ist.
  final DateTime? voraussichtlichErreicht;
  final Sparzielstatus status;
}

/// Berechnet ein Sparziel zum [stichtag].
SparzielStand berechneSparziel({
  required double zielbetrag,
  required DateTime? zieldatum,
  required double bereitsGespart,
  required double geplanteRate,
  required DateTime stichtag,
}) {
  final fehlbetrag = math.max(0.0, zielbetrag - bereitsGespart);
  final monate = zieldatum == null
      ? null
      : !zieldatum.isAfter(stichtag)
          ? 0
          : datedifMonate(stichtag, zieldatum);
  final benoetigt = fehlbetrag == 0
      ? 0.0
      : (monate ?? 0) == 0
          ? fehlbetrag
          : fehlbetrag / monate!;
  return SparzielStand(
    fehlbetrag: fehlbetrag,
    monateBisZiel: monate,
    benoetigteRate: benoetigt,
    fortschritt: zielbetrag == 0 ? 0 : math.min(1.0, bereitsGespart / zielbetrag),
    voraussichtlichErreicht: fehlbetrag == 0 || geplanteRate <= 0
        ? null
        : edate(stichtag, roundUp(fehlbetrag / geplanteRate).toInt()),
    status: fehlbetrag == 0
        ? Sparzielstatus.erreicht
        // Ein halber Cent Spielraum gegen Rundungsreste, wie in der Mappe.
        : geplanteRate >= benoetigt - 0.005
            ? Sparzielstatus.imPlan
            : Sparzielstatus.rateZuNiedrig,
  );
}

/// Der „Sparplan-Check“ des Blatts Sparziele.
class Sparplan {
  const Sparplan({
    required this.freiMonat,
    required this.summeGeplant,
    required this.summeBenoetigt,
    required this.gesamtfortschritt,
    required this.rateZuNiedrig,
  });

  /// Ø frei verfügbar pro Monat laut Jahresplan.
  final double freiMonat;
  final double summeGeplant;
  final double summeBenoetigt;

  /// Angesparter Anteil aller Zielbeträge zusammen (0..1).
  final double gesamtfortschritt;

  /// Zahl der Ziele, deren Rate nicht reicht.
  final int rateZuNiedrig;

  /// Was vom frei Verfügbaren nach den geplanten Raten bleibt.
  double get verbleibt => freiMonat - summeGeplant;
}

/// Fasst alle Sparziele zusammen.
Sparplan berechneSparplan({
  required double freiMonat,
  required Iterable<({double zielbetrag, double bereitsGespart, double geplanteRate})> ziele,
  required Iterable<SparzielStand> staende,
}) {
  final zielsumme = ziele.fold<double>(0, (s, z) => s + z.zielbetrag);
  return Sparplan(
    freiMonat: freiMonat,
    summeGeplant: ziele.fold(0, (s, z) => s + z.geplanteRate),
    summeBenoetigt: staende.fold(0, (s, z) => s + z.benoetigteRate),
    gesamtfortschritt:
        zielsumme == 0 ? 0 : ziele.fold<double>(0, (s, z) => s + z.bereitsGespart) / zielsumme,
    rateZuNiedrig: staende.where((s) => s.status == Sparzielstatus.rateZuNiedrig).length,
  );
}
