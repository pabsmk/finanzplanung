import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/finanzmathe.dart';
import '../../core/excel/runden.dart';
import 'kreditrechner.dart';

/// Stand einer Rate im Tilgungsplan (Spalte „Status“ im Blatt Tilgungsplan).
enum Ratenstatus {
  /// Fällig vor „Erfasst ab“ – gilt als planmäßig bezahlt.
  vorErfassung,
  bezahlt,

  /// Fällig, aber die erfasste Zahlung reicht nicht für die Plan-Rate.
  fehlt,

  /// Liegt nach dem Stichtag.
  geplant,
}

/// Ein Monat des Tilgungsplans.
class Tilgungsplanzeile {
  const Tilgungsplanzeile({
    required this.nr,
    required this.faelligkeit,
    required this.anfangssaldo,
    required this.zinsen,
    required this.planRate,
    required this.istRate,
    required this.sondertilgung,
    required this.angesetzteRate,
    required this.tilgung,
    required this.restschuld,
    required this.status,
  });

  final int nr;
  final DateTime faelligkeit;
  final double anfangssaldo;
  final double zinsen;

  /// Vereinbarte Rate, in der Schlussrate nur noch Restschuld plus Zinsen.
  final double planRate;

  /// Im Fälligkeitsmonat erfasste Kreditraten.
  final double istRate;

  /// Im Fälligkeitsmonat erfasste Sondertilgungen.
  final double sondertilgung;

  /// Rate, mit der gerechnet wird: im erfassten Zeitraum die Ist-Rate, sonst
  /// die Plan-Rate.
  final double angesetzteRate;
  final double tilgung;
  final double restschuld;
  final Ratenstatus status;
}

/// Tilgungsplan eines Kredits mit Plan und Ist (Blatt Tilgungsplan).
class Tilgungsplan {
  const Tilgungsplan({
    required this.zeilen,
    required this.restschuldHeute,
    required this.vollstaendigGetilgt,
    required this.zinsenGesamt,
    required this.zinsenUrsprungsplan,
    required this.fehlendeRaten,
    required this.ursprungsplan,
  });

  final List<Tilgungsplanzeile> zeilen;

  /// Restschuld nach der letzten bis zum Stichtag fälligen Rate.
  final double restschuldHeute;

  /// `false`, wenn die Restschuld innerhalb der berechneten Monate nicht auf
  /// null fällt – die Rate reicht dann kaum für die Zinsen.
  final bool vollstaendigGetilgt;

  /// Summe aller Zinsen: gezahlte und nach heutigem Stand noch anfallende.
  final double zinsenGesamt;

  /// Zinsen, wenn der Kredit genau nach Vertrag liefe.
  final double zinsenUrsprungsplan;
  final int fehlendeRaten;

  /// Restschuld laut Vertrag nach jeder Rate – Vergleichslinie im Diagramm.
  final List<double> ursprungsplan;

  /// Fälligkeit der letzten Rate; `null`, solange nicht vollständig getilgt.
  DateTime? get letzteRate =>
      (vollstaendigGetilgt && zeilen.isNotEmpty) ? zeilen.last.faelligkeit : null;

  /// Ersparte Zinsen gegenüber dem Vertrag, z. B. durch Sondertilgungen.
  double get zinsersparnis => zinsenUrsprungsplan - zinsenGesamt;
}

/// Berechnet den Tilgungsplan Monat für Monat.
///
/// Zinsen und Restschuld werden wie in der Finanzmappe in jeder Zeile auf Cent
/// gerundet. Die Mappe zeigt höchstens 120 Monate; die App rechnet bis
/// [maxMonate], damit auch lange Laufzeiten vollständig erscheinen.
Tilgungsplan berechneTilgungsplan(
  Kredit k, {
  required DateTime stichtag,
  Iterable<Kreditzahlung> zahlungen = const [],
  int maxMonate = 600,
}) {
  final r = k.zinssatz / 12;
  final rate = pmt(r, k.laufzeitMonate, -k.kreditsumme);

  // Zahlungen je Kalendermonat, getrennt nach Rate und Sondertilgung.
  final raten = <int, double>{};
  final sonder = <int, double>{};
  for (final z in zahlungen) {
    final ziel = z.sondertilgung ? sonder : raten;
    ziel.update(monatsnummer(z.datum), (summe) => summe + z.betrag, ifAbsent: () => z.betrag);
  }

  final erfasstAb = k.erfasstAb;
  final zeilen = <Tilgungsplanzeile>[];
  var saldo = k.kreditsumme;
  for (var nr = 1; nr <= maxMonate && saldo > 0.005; nr++) {
    final faelligkeit = edate(k.ersteRate, nr - 1);
    final monat = monatsnummer(faelligkeit);
    final zinsen = round(saldo * r, 2);
    final planRate = math.min(rate, saldo + zinsen);
    final istRate = raten[monat] ?? 0;
    final sondertilgung = sonder[monat] ?? 0;
    final erfasst = erfasstAb != null && !faelligkeit.isBefore(erfasstAb);
    final faellig = !faelligkeit.isAfter(stichtag);
    final angesetzt = (erfasst && faellig) ? istRate : planRate;
    final tilgung = angesetzt + sondertilgung - zinsen;
    final restschuld = math.max(0.0, round(saldo - tilgung, 2));

    final Ratenstatus status;
    if (!faellig) {
      status = Ratenstatus.geplant;
    } else if (!erfasst) {
      status = Ratenstatus.vorErfassung;
    } else {
      status = istRate >= planRate - 0.5 ? Ratenstatus.bezahlt : Ratenstatus.fehlt;
    }

    zeilen.add(Tilgungsplanzeile(
      nr: nr,
      faelligkeit: faelligkeit,
      anfangssaldo: saldo,
      zinsen: zinsen,
      planRate: planRate,
      istRate: istRate,
      sondertilgung: sondertilgung,
      angesetzteRate: angesetzt,
      tilgung: tilgung,
      restschuld: restschuld,
      status: status,
    ));
    saldo = restschuld;
  }

  final faelligeZeilen = zeilen.where((z) => !z.faelligkeit.isAfter(stichtag));
  return Tilgungsplan(
    zeilen: zeilen,
    restschuldHeute: faelligeZeilen.isEmpty ? k.kreditsumme : faelligeZeilen.last.restschuld,
    vollstaendigGetilgt: saldo <= 0.005,
    zinsenGesamt: zeilen.fold(0, (summe, z) => summe + z.zinsen),
    zinsenUrsprungsplan: rate * k.laufzeitMonate - k.kreditsumme,
    fehlendeRaten: zeilen.where((z) => z.status == Ratenstatus.fehlt).length,
    ursprungsplan: [
      for (var n = 1; n <= k.laufzeitMonate; n++)
        math.max(0.0, round(-fv(r, n, -rate, k.kreditsumme), 2)),
    ],
  );
}
