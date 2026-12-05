import '../../core/excel/datum.dart';

/// Bewertung der Kündigungsfrist eines Vertrags (Spalte „Hinweis“ in tblVertraege).
enum VertragsHinweis {
  /// Frist liegt weiter entfernt als die Warnfrist.
  ok,

  /// Kündigung nur noch innerhalb der Warnfrist möglich.
  fristLaeuftBaldAb,

  /// Der Termin „Kündigen bis“ ist verstrichen.
  abgelaufen,

  /// Vertrag ist nicht mehr aktiv.
  gekuendigt,
}

/// Aus Beginn, Laufzeit und Fristen abgeleitete Termine eines Vertrags.
class Vertragsfristen {
  const Vertragsfristen({
    required this.endeMindestlaufzeit,
    required this.naechstesKuendbaresEnde,
    required this.kuendigenBis,
    required this.tageBisFrist,
    required this.hinweis,
  });

  /// Letzter Tag der Mindestvertragslaufzeit; `null` ohne Vertragsbeginn.
  final DateTime? endeMindestlaufzeit;

  /// Nächster Termin, zu dem der Vertrag noch gekündigt werden kann.
  final DateTime? naechstesKuendbaresEnde;

  /// Letzter Tag, an dem die Kündigung dafür eingehen muss.
  final DateTime? kuendigenBis;

  /// Tage vom Stichtag bis [kuendigenBis]; negativ, wenn verstrichen.
  final int? tageBisFrist;

  final VertragsHinweis hinweis;
}

/// Berechnet die Kündigungstermine eines Vertrags zum [stichtag].
///
/// Nach Ablauf der Mindestlaufzeit verlängert sich der Vertrag jeweils um
/// [verlaengerungMonate]. Gesucht ist das erste Laufzeitende, das vom Stichtag
/// aus unter Einhaltung der Kündigungsfrist noch erreichbar ist.
Vertragsfristen berechneVertragsfristen({
  required DateTime? beginn,
  required int mindestlaufzeitMonate,
  required int verlaengerungMonate,
  required int kuendigungsfristMonate,
  required bool aktiv,
  required DateTime stichtag,
  required int warnfristTage,
}) {
  if (beginn == null) {
    return Vertragsfristen(
      endeMindestlaufzeit: null,
      naechstesKuendbaresEnde: null,
      kuendigenBis: null,
      tageBisFrist: null,
      hinweis: aktiv ? VertragsHinweis.ok : VertragsHinweis.gekuendigt,
    );
  }

  final endeMlz = plusTage(edate(beginn, mindestlaufzeitMonate), -1);
  final fruehestesEnde = edate(stichtag, kuendigungsfristMonate);

  final DateTime kuendbaresEnde;
  if (!endeMlz.isBefore(fruehestesEnde) || verlaengerungMonate == 0) {
    kuendbaresEnde = endeMlz;
  } else {
    final startVerlaengerung = plusTage(endeMlz, 1);
    final abgelaufenePerioden =
        datedifMonate(startVerlaengerung, fruehestesEnde) ~/ verlaengerungMonate;
    kuendbaresEnde = plusTage(
      edate(startVerlaengerung, (abgelaufenePerioden + 1) * verlaengerungMonate),
      -1,
    );
  }

  final kuendigenBis = plusTage(edate(plusTage(kuendbaresEnde, 1), -kuendigungsfristMonate), -1);
  final tage = tageZwischen(stichtag, kuendigenBis);

  final VertragsHinweis hinweis;
  if (!aktiv) {
    hinweis = VertragsHinweis.gekuendigt;
  } else if (tage < 0) {
    hinweis = VertragsHinweis.abgelaufen;
  } else if (tage <= warnfristTage) {
    hinweis = VertragsHinweis.fristLaeuftBaldAb;
  } else {
    hinweis = VertragsHinweis.ok;
  }

  return Vertragsfristen(
    endeMindestlaufzeit: endeMlz,
    naechstesKuendbaresEnde: kuendbaresEnde,
    kuendigenBis: kuendigenBis,
    tageBisFrist: tage,
    hinweis: hinweis,
  );
}
