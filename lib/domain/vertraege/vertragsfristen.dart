import '../../core/excel/datum.dart';

/// Bewertung der Kündigungsfrist eines Vertrags (Spalte „Hinweis“ in tblVertraege).
enum VertragsHinweis {
  /// Frist liegt weiter entfernt als die Warnfrist.
  ok,

  /// Kündigung nur noch innerhalb der Warnfrist möglich.
  fristLaeuftBaldAb,

  /// Der Termin „Kündigen bis“ ist verstrichen.
  abgelaufen,

  /// Vertrag ist nicht mehr aktiv und hat kein Enddatum.
  gekuendigt,

  /// Der Vertrag hat ein Enddatum; eine Kündigungsfrist ist nicht mehr offen.
  endet,

  /// Die Mindestlaufzeit ist vorbei, und der Vertrag lässt sich jederzeit mit
  /// der Kündigungsfrist beenden.
  jederzeitKuendbar,

  /// Die Frist zum nächsten kündbaren Ende ist geprüft; der Vertrag läuft
  /// bewusst eine weitere Verlängerung.
  verlaengert,

  /// Die Frist zum kündbaren Ende eines Vertrags ohne Verlängerung ist geprüft.
  /// Sie mahnt nicht mehr, auch wenn „Kündigen bis“ schon verstrichen ist.
  fristGeprueft,
}

/// Aus Beginn, Laufzeit und Fristen abgeleitete Termine eines Vertrags.
class Vertragsfristen {
  const Vertragsfristen({
    required this.endeMindestlaufzeit,
    required this.naechstesKuendbaresEnde,
    required this.kuendigenBis,
    required this.tageBisFrist,
    required this.hinweis,
    this.verlaengertBis,
  });

  /// Letzter Tag der Mindestvertragslaufzeit; `null` ohne Vertragsbeginn und
  /// ohne festes Vertragsjahr.
  final DateTime? endeMindestlaufzeit;

  /// Nächster Termin, zu dem der Vertrag noch gekündigt werden kann.
  final DateTime? naechstesKuendbaresEnde;

  /// Letzter Tag, an dem die Kündigung dafür eingehen muss; `null` auch, wenn
  /// der Vertrag nach der Mindestlaufzeit jederzeit kündbar ist.
  final DateTime? kuendigenBis;

  /// Tage vom Stichtag bis [kuendigenBis]; negativ, wenn verstrichen, und
  /// `null`, wenn es kein [kuendigenBis] gibt.
  final int? tageBisFrist;

  final VertragsHinweis hinweis;

  /// Ende der Verlängerung, die nach der geprüften Frist läuft; nur beim
  /// Hinweis [VertragsHinweis.verlaengert] gesetzt.
  final DateTime? verlaengertBis;

  /// Ob noch eine Kündigungsfrist offen ist, an die erinnert werden soll.
  /// Liste, Termine und Vertragsansicht zeigen „Kündigen bis“ nur dann.
  bool get fristOffen =>
      kuendigenBis != null &&
      (hinweis == VertragsHinweis.ok ||
          hinweis == VertragsHinweis.fristLaeuftBaldAb ||
          hinweis == VertragsHinweis.abgelaufen);
}

/// Letzter Tag der Verlängerung um [verlaengerungMonate], die nach dem
/// kündbaren Ende [kuendbaresEnde] beginnt. Nach dieser Rechnung nennen
/// Vertragsansicht und Dialog „Termin erledigt“ das Ende, bis zu dem ein
/// Vertrag mit geprüfter Frist weiterläuft.
DateTime verlaengerungsende(DateTime kuendbaresEnde, int verlaengerungMonate) =>
    plusTage(edate(plusTage(kuendbaresEnde, 1), verlaengerungMonate), -1);

/// Berechnet die Kündigungstermine eines Vertrags zum [stichtag].
///
/// Mindestlaufzeit und Verlängerungen rechnen ab [laufzeitAb], ohne diesen Tag
/// ab [beginn]. Nach Ablauf der Mindestlaufzeit verlängert sich der Vertrag
/// jeweils um [verlaengerungMonate]. Gesucht ist das erste Laufzeitende, das
/// vom Stichtag aus unter Einhaltung der Kündigungsfrist noch erreichbar ist.
/// Ist [kuendigungsfristTage] gesetzt, gilt die Frist in Tagen, und
/// [kuendigungsfristMonate] zählt nicht.
Vertragsfristen berechneVertragsfristen({
  required DateTime? beginn,
  required int mindestlaufzeitMonate,
  required int verlaengerungMonate,
  required int kuendigungsfristMonate,
  required bool aktiv,
  required DateTime stichtag,
  required int warnfristTage,
  DateTime? endetAm,
  bool jederzeitKuendbar = false,
  DateTime? fristGeprueftBis,
  int? kuendigungsfristTage,
  DateTime? laufzeitAb,
}) {
  final anker = laufzeitAb ?? beginn;
  if (anker == null) {
    return Vertragsfristen(
      endeMindestlaufzeit: null,
      naechstesKuendbaresEnde: null,
      kuendigenBis: null,
      tageBisFrist: null,
      hinweis: endetAm != null
          ? VertragsHinweis.endet
          : aktiv
              ? VertragsHinweis.ok
              : VertragsHinweis.gekuendigt,
    );
  }

  final fristTage = kuendigungsfristTage;
  final endeMlz = plusTage(edate(anker, mindestlaufzeitMonate), -1);
  final fruehestesEnde = fristTage != null
      ? plusTage(stichtag, fristTage)
      : edate(stichtag, kuendigungsfristMonate);

  // Sobald die Kündigung zum Ende der Mindestlaufzeit nicht mehr möglich ist,
  // endet ein jederzeit kündbarer Vertrag frühestens nach der Frist ab heute.
  // Die Daten hängen nur daran, nicht an Status oder Enddatum.
  final jederzeit = jederzeitKuendbar && endeMlz.isBefore(fruehestesEnde);

  final DateTime kuendbaresEnde;
  if (jederzeit) {
    kuendbaresEnde = fruehestesEnde;
  } else if (!endeMlz.isBefore(fruehestesEnde) || verlaengerungMonate == 0) {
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

  final DateTime? kuendigenBis;
  if (jederzeit) {
    kuendigenBis = null;
  } else if (fristTage != null) {
    kuendigenBis = plusTage(kuendbaresEnde, -fristTage);
  } else {
    kuendigenBis = plusTage(edate(plusTage(kuendbaresEnde, 1), -kuendigungsfristMonate), -1);
  }
  final tage = kuendigenBis == null ? null : tageZwischen(stichtag, kuendigenBis);

  // Eine geprüfte Frist greift nur für genau das Ende, das geprüft wurde. Ist
  // die Frist verstrichen und rückt das Ende damit eine Verlängerung weiter,
  // oder rückt eine Korrektur der Laufzeit das Ende vor, gilt wieder die
  // gewöhnliche Warnung. Ohne Verlängerung bleibt das kündbare Ende das Ende
  // der Mindestlaufzeit; dort hält die Prüfung darum auch über „Kündigen bis“
  // hinaus.
  final geprueft = fristGeprueftBis;
  final endeGeprueft = geprueft != null && nurDatum(geprueft) == kuendbaresEnde;
  final verlaengertBis = verlaengerungMonate > 0 && endeGeprueft
      ? verlaengerungsende(kuendbaresEnde, verlaengerungMonate)
      : null;

  final VertragsHinweis hinweis;
  if (endetAm != null) {
    hinweis = VertragsHinweis.endet;
  } else if (!aktiv) {
    hinweis = VertragsHinweis.gekuendigt;
  } else if (jederzeit) {
    hinweis = VertragsHinweis.jederzeitKuendbar;
  } else if (verlaengertBis != null) {
    hinweis = VertragsHinweis.verlaengert;
  } else if (verlaengerungMonate == 0 && endeGeprueft) {
    hinweis = VertragsHinweis.fristGeprueft;
  } else if (tage! < 0) {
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
    verlaengertBis: hinweis == VertragsHinweis.verlaengert ? verlaengertBis : null,
  );
}
