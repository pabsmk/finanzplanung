import 'dart:math' as math;

import '../parameter/parametersatz.dart';

/// Planjahr, ab dem die Neuregelung des Wohngelds gilt.
const wohngeldNeuregelungAb = 2027;

/// Der Arbeitnehmer-Pauschbetrag, mit dem das Wohngeld rechnet, und – nur falls
/// abweichend – der geplante, noch nicht beschlossene.
typedef Wohngeldpauschbetrag = ({double geltend, double? vorlaeufig});

/// Wählt den geltenden Pauschbetrag aus. [parameterwert] ist der des Planjahres,
/// [zuletztBeschlossen] der jüngste frühere feststehende Betrag; er fehlt, wenn
/// der Parameterwert selbst feststeht oder es keinen früheren gibt.
Wohngeldpauschbetrag wohngeldpauschbetrag({
  required double parameterwert,
  double? zuletztBeschlossen,
}) {
  if (zuletztBeschlossen == null || zuletztBeschlossen == parameterwert) {
    return (geltend: parameterwert, vorlaeufig: null);
  }
  return (geltend: zuletztBeschlossen, vorlaeufig: parameterwert);
}

/// Was sich beim Wohngeld nach dem Planjahr richtet: der Abzug für
/// Werbungskosten und die Obergrenze des Betrags.
class Wohngeldregeln {
  const Wohngeldregeln._({
    required this.jahr,
    required this.pauschbetrag,
    this.vorlaeufigerPauschbetrag,
  });

  /// Die Regeln für das Jahr von [parameter].
  factory Wohngeldregeln.fuer(Parametersatz parameter, {double? zuletztBeschlossenerPauschbetrag}) {
    final (:geltend, :vorlaeufig) = wohngeldpauschbetrag(
      parameterwert: parameter.wert('P_ANPausch'),
      zuletztBeschlossen:
          parameter.jahr >= wohngeldNeuregelungAb ? zuletztBeschlossenerPauschbetrag : null,
    );
    return Wohngeldregeln._(
      jahr: parameter.jahr,
      pauschbetrag: geltend,
      vorlaeufigerPauschbetrag: vorlaeufig,
    );
  }

  final int jahr;

  /// Der geltende Arbeitnehmer-Pauschbetrag im Jahr.
  final double pauschbetrag;

  /// Der geplante, noch nicht beschlossene Pauschbetrag; `null`, wenn der
  /// geltende auch der des Planjahres ist, und immer vor 2027.
  final double? vorlaeufigerPauschbetrag;

  /// Ob die Regeln ab 2027 gelten.
  bool get neu => jahr >= wohngeldNeuregelungAb;

  /// Dieselben Regeln mit dem geplanten Pauschbetrag; `null` ohne einen solchen.
  Wohngeldregeln? get mitVorlaeufigem => switch (vorlaeufigerPauschbetrag) {
        final betrag? => Wohngeldregeln._(jahr: jahr, pauschbetrag: betrag),
        null => null,
      };

  /// Abzug vom Lohn einer Person im Jahr. Ab 2027 zählt höchstens der
  /// Pauschbetrag, auch wenn die Werbungskosten höher sind (§ 14 Abs. 1 Satz 5
  /// WoGG); bis 2026 gilt, was die Steuerschätzung ansetzt ([angesetzt]).
  double werbungskosten({required double angesetzt, required double steuerpflichtigerLohn}) =>
      neu ? math.min(math.max(0.0, steuerpflichtigerLohn), pauschbetrag) : angesetzt;

  /// Abzug von den Renten einer Person im Jahr: der Pauschbetrag, ab 2027 nie
  /// mehr als die Renten selbst.
  double werbungskostenRente(double renten, double pauschbetragRente) {
    if (renten <= 0) return 0;
    return neu ? math.min(renten, pauschbetragRente) : pauschbetragRente;
  }

  /// Das Ergebnis der Wohngeldformel: ab 2027 höchstens Miete oder Belastung
  /// vor der Anhebung auf den Mindestwert (§ 19 Abs. 4 WoGG).
  double begrenzt(double ungerundet, double mVorAnhebung) =>
      neu ? math.min(ungerundet, mVorAnhebung) : ungerundet;
}
