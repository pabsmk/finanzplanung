// Eingefrorene Rechnung für den Vergleich; nicht anpassen.
import 'package:finanzplanung/domain/parameter/parametersatz.dart';

/// Einkommensteuer nach dem Grundtarif (§ 32a EStG), in vollen Euro.
///
/// Entspricht der Formel in Steuer!C75 der Finanzmappe:
/// `x = INT(zvE)`, `y = (x − P_GFB) / 10000`, `z = (x − P_Z2) / 10000`,
/// Zone 2 `(P_A2·y + P_B2)·y`, Zone 3 `(P_A3·z + P_B3)·z + P_C3`,
/// Zone 4 `P_R4·x − P_D4`, Zone 5 `P_R5·x − P_D5`; Ergebnis abgerundet.
int einkommensteuerGrundtarif(double zuVersteuerndesEinkommen, Parametersatz p) {
  final x = zuVersteuerndesEinkommen <= 0 ? 0 : zuVersteuerndesEinkommen.floor();
  final y = (x - p.wert('P_GFB')) / 10000;
  final z = (x - p.wert('P_Z2')) / 10000;
  final double steuer;
  if (x <= p.wert('P_GFB')) {
    steuer = 0;
  } else if (x <= p.wert('P_Z2')) {
    steuer = (p.wert('P_A2') * y + p.wert('P_B2')) * y;
  } else if (x <= p.wert('P_Z3')) {
    steuer = (p.wert('P_A3') * z + p.wert('P_B3')) * z + p.wert('P_C3');
  } else if (x <= p.wert('P_Z4')) {
    steuer = p.wert('P_R4') * x - p.wert('P_D4');
  } else {
    steuer = p.wert('P_R5') * x - p.wert('P_D5');
  }
  return steuer.floor();
}

/// Einkommensteuer laut Tarif; bei Zusammenveranlagung nach dem
/// Splittingverfahren (doppelte Steuer auf das halbe Einkommen, Steuer!E75).
int einkommensteuer(
  double zuVersteuerndesEinkommen,
  Parametersatz p, {
  required bool zusammenveranlagung,
}) {
  if (!zusammenveranlagung) return einkommensteuerGrundtarif(zuVersteuerndesEinkommen, p);
  return 2 * einkommensteuerGrundtarif(zuVersteuerndesEinkommen / 2, p);
}
