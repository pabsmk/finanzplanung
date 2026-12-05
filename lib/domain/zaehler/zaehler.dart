import '../../core/excel/datum.dart';

/// Eine Ablesung: Zählerstand an einem Tag.
typedef Ablesung = ({DateTime datum, double stand});

/// Bewertung eines Zählers (Spalte „Status“ von tblZaehler).
enum Zaehlerstatus {
  keineAblesung,

  /// Die letzte Ablesung liegt länger zurück als das Ableseintervall.
  ablesungFaellig,

  /// Es gibt Ablesungen, aber noch keine Hochrechnung – etwa weil
  /// Abrechnungsbeginn oder Anfangsstand fehlen.
  ohnePrognose,
  nachzahlung,
  guthaben,
}

/// Die berechneten Spalten eines Zählers.
class ZaehlerStand {
  const ZaehlerStand({
    required this.letzteAblesung,
    required this.letzterStand,
    required this.verbrauchSeitBeginn,
    required this.tageSeitBeginn,
    required this.prognoseJahresverbrauch,
    required this.prognoseJahreskosten,
    required this.abschlaegeJahr,
    required this.naechsteAblesung,
    required this.status,
  });

  final DateTime? letzteAblesung;
  final double? letzterStand;
  final double? verbrauchSeitBeginn;
  final int? tageSeitBeginn;

  /// Verbrauch seit Abrechnungsbeginn, auf 365 Tage hochgerechnet.
  final double? prognoseJahresverbrauch;

  /// Hochgerechneter Verbrauch mal Arbeitspreis plus zwölf Grundpreise.
  final double? prognoseJahreskosten;
  final double abschlaegeJahr;

  /// Letzte Ablesung plus Ableseintervall; so steht sie bei den Terminen.
  final DateTime? naechsteAblesung;
  final Zaehlerstatus status;

  /// Abschläge minus hochgerechnete Kosten: positiv ist ein Guthaben.
  double? get prognoseErgebnis =>
      prognoseJahreskosten == null ? null : abschlaegeJahr - prognoseJahreskosten!;
}

/// Berechnet einen Zähler aus Tarif, Abrechnungsbeginn und seinen Ablesungen.
ZaehlerStand berechneZaehler({
  required double arbeitspreis,
  required double grundpreisMonat,
  required double abschlagMonat,
  required DateTime? abrechnungsbeginn,
  required double? standBeiBeginn,
  required Iterable<Ablesung> ablesungen,
  required DateTime stichtag,
  required int ableseintervallTage,
}) {
  final letzte = ablesungen.fold<Ablesung?>(
    null,
    (bisher, a) => bisher == null || a.datum.isAfter(bisher.datum) ? a : bisher,
  );
  final abschlaege = abschlagMonat * 12;

  double? verbrauch;
  int? tage;
  double? jahresverbrauch;
  if (letzte != null && abrechnungsbeginn != null && standBeiBeginn != null) {
    verbrauch = letzte.stand - standBeiBeginn;
    tage = tageZwischen(abrechnungsbeginn, letzte.datum);
    if (tage > 0) jahresverbrauch = verbrauch / tage * 365;
  }
  final jahreskosten =
      jahresverbrauch == null ? null : jahresverbrauch * arbeitspreis + grundpreisMonat * 12;

  final Zaehlerstatus status;
  if (letzte == null) {
    status = Zaehlerstatus.keineAblesung;
  } else if (tageZwischen(letzte.datum, stichtag) > ableseintervallTage) {
    status = Zaehlerstatus.ablesungFaellig;
  } else if (jahreskosten == null) {
    status = Zaehlerstatus.ohnePrognose;
  } else {
    status = abschlaege - jahreskosten < 0 ? Zaehlerstatus.nachzahlung : Zaehlerstatus.guthaben;
  }

  return ZaehlerStand(
    letzteAblesung: letzte?.datum,
    letzterStand: letzte?.stand,
    verbrauchSeitBeginn: verbrauch,
    tageSeitBeginn: tage,
    prognoseJahresverbrauch: jahresverbrauch,
    prognoseJahreskosten: jahreskosten,
    abschlaegeJahr: abschlaege,
    naechsteAblesung: letzte == null ? null : plusTage(letzte.datum, ableseintervallTage),
    status: status,
  );
}

/// Eine Ablesung mit dem Verbrauch seit der vorherigen (Blatt Zählerstände).
class Verbrauchsablesung {
  const Verbrauchsablesung({
    required this.datum,
    required this.stand,
    required this.vorherige,
    required this.arbeitspreis,
  });

  final DateTime datum;
  final double stand;

  /// Die Ablesung davor; `null` bei der ersten.
  final Ablesung? vorherige;
  final double arbeitspreis;

  double? get verbrauch => vorherige == null ? null : stand - vorherige!.stand;

  int? get tage => vorherige == null ? null : tageZwischen(vorherige!.datum, datum);

  double? get proTag => (tage ?? 0) == 0 ? null : verbrauch! / tage!;

  /// Verbrauch mal Arbeitspreis, ohne Grundpreis.
  double? get kosten => verbrauch == null ? null : verbrauch! * arbeitspreis;

  /// Monat, dem der Verbrauch zugerechnet wird: Eine Ablesung am Ersten
  /// zählt zum Vormonat.
  DateTime get verbrauchsmonat => monatsanfang(plusTage(datum, -1));
}

/// Ordnet die Ablesungen eines Zählers nach Datum und stellt jeder ihre
/// vorherige zur Seite.
List<Verbrauchsablesung> berechneAblesungen(
  Iterable<Ablesung> ablesungen, {
  required double arbeitspreis,
}) {
  final sortiert = ablesungen.toList()..sort((a, b) => a.datum.compareTo(b.datum));
  return [
    for (final (i, a) in sortiert.indexed)
      Verbrauchsablesung(
        datum: a.datum,
        stand: a.stand,
        vorherige: i == 0 ? null : sortiert[i - 1],
        arbeitspreis: arbeitspreis,
      ),
  ];
}

/// Verbrauch und Verbrauchskosten eines Zählers in den zwölf Monaten eines
/// Jahres (Blatt Verbrauchsanalyse).
class Jahresverbrauch {
  const Jahresverbrauch({required this.verbrauch, required this.kosten});

  /// Januar bis Dezember.
  final List<double> verbrauch;
  final List<double> kosten;

  double get summeVerbrauch => verbrauch.fold(0, (s, v) => s + v);
  double get summeKosten => kosten.fold(0, (s, k) => s + k);
}

/// Verteilt die Verbräuche der [ablesungen] auf die Monate von [jahr].
Jahresverbrauch berechneJahresverbrauch(Iterable<Verbrauchsablesung> ablesungen, int jahr) {
  final verbrauch = List<double>.filled(12, 0);
  final kosten = List<double>.filled(12, 0);
  for (final a in ablesungen) {
    final monat = a.verbrauchsmonat;
    if (monat.year != jahr || a.verbrauch == null) continue;
    verbrauch[monat.month - 1] += a.verbrauch!;
    kosten[monat.month - 1] += a.kosten!;
  }
  return Jahresverbrauch(verbrauch: verbrauch, kosten: kosten);
}
