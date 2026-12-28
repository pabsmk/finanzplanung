import '../../core/excel/datum.dart';
import 'nebenkostenfristen.dart' show ersterZeitraum;
import 'zeitanteil.dart';

/// Ob aus einem eingetragenen Tag des Zeitraums ein anderer wird. Dann könnte
/// eine andere Abrechnung gemeint sein; ein Tag, der bisher fehlte oder jetzt
/// fehlt, ist dafür kein Zeichen.
bool andereTage({
  required DateTime? von,
  required DateTime? bis,
  required DateTime? neuVon,
  required DateTime? neuBis,
}) {
  bool anderer(DateTime? vorher, DateTime? nachher) =>
      vorher != null && nachher != null && nurDatum(vorher) != nurDatum(nachher);
  return anderer(von, neuVon) || anderer(bis, neuBis);
}

/// Der Zeitraum für die erste Abrechnung einer Wohnung: das Kalenderjahr vor dem
/// [stichtag]. Ein Einzug in diesem Jahr oder danach verschiebt den Beginn; das
/// Ende ist immer ein 31.12.
Tagesspanne ersterVorschlag({required DateTime stichtag, DateTime? eingezogenAm}) {
  final beginn = datum(stichtag.year - 1, 1, 1);
  return ersterZeitraum(
    eingezogenAm == null || nurDatum(eingezogenAm).isBefore(beginn) ? beginn : eingezogenAm,
  );
}
