import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';

/// Wohnsituation: Sie entscheidet, ob umgelegt und auf Fristen geprüft wird.
enum Wohnform {
  miete('Miete'),
  eigenheim('Eigenheim');

  const Wohnform(this.bezeichnung);
  final String bezeichnung;

  static Wohnform von(String bezeichnung) =>
      values.firstWhere((w) => w.bezeichnung == bezeichnung, orElse: () => miete);
}

/// Nach welchem Maßstab die Kosten des Hauses auf die Wohnung entfallen.
enum Umlageschluessel {
  wohnflaeche('Wohnfläche'),
  personen('Personen'),
  einheiten('Einheiten'),

  /// Der Betrag gilt unverändert, etwa bei Kosten nach Verbrauch.
  direkt('Direkt / Verbrauch');

  const Umlageschluessel(this.bezeichnung);
  final String bezeichnung;

  /// Unbekannte Schlüssel ergeben `null` – die Position zählt dann nicht.
  static Umlageschluessel? von(String bezeichnung) =>
      values.where((s) => s.bezeichnung == bezeichnung).firstOrNull;
}

/// Ob eine Position nach § 35a EStG steuerlich zählt.
enum Paragraf35a {
  keine('–'),
  haushaltsnah('Haushaltsnah'),
  handwerker('Handwerker');

  const Paragraf35a(this.bezeichnung);
  final String bezeichnung;

  static Paragraf35a von(String bezeichnung) =>
      values.firstWhere((a) => a.bezeichnung == bezeichnung, orElse: () => keine);
}

/// Ob die Abrechnung rechtzeitig zugegangen ist (§ 556 Abs. 3 BGB).
enum Fristpruefung {
  /// Eigentümer bekommen keine Abrechnung vom Vermieter.
  entfaellt,

  /// Das Zugangsdatum ist noch nicht eingetragen.
  offen,
  fristgerecht,
  verspaetet,
}

/// Ergebnis der Prüfung einer Kostenposition.
enum Pruefhinweis {
  ok,

  /// Mieter müssen die Position nicht tragen.
  nichtUmlagefaehig,

  /// Mehr als 10 % über dem Anteil des Vorjahres.
  starkGestiegen,
}

/// Die Eckdaten der Abrechnung (Abschnitt 1 des Blatts Nebenkosten).
class Eckdaten {
  const Eckdaten({
    this.wohnform = Wohnform.miete,
    this.von,
    this.bis,
    this.erhaltenAm,
    this.wohnflaeche = 0,
    this.wohnflaecheHaus = 0,
    this.personen = 1,
    this.personenHaus = 1,
    this.einheiten = 1,
    this.vorauszahlungMonat = 0,
    this.vergleichswert = 0,
  });

  final Wohnform wohnform;

  /// Abrechnungszeitraum.
  final DateTime? von;
  final DateTime? bis;

  /// Tag, an dem die Abrechnung zugegangen ist.
  final DateTime? erhaltenAm;
  final double wohnflaeche;
  final double wohnflaecheHaus;
  final int personen;
  final int personenHaus;
  final int einheiten;
  final double vorauszahlungMonat;

  /// Eigener Richtwert in Euro pro m² und Monat, einschließlich Heizung.
  final double vergleichswert;
}

/// Eine Kostenposition der Abrechnung (tblNebenkosten).
class Kostenposition {
  const Kostenposition({
    required this.kostenart,
    required this.umlagefaehig,
    required this.schluessel,
    required this.kostenHaus,
    this.vorjahrAnteil,
    this.art35a = Paragraf35a.keine,
    this.anteil35a = 0,
  });

  final String kostenart;
  final bool umlagefaehig;
  final Umlageschluessel? schluessel;

  /// Kosten des ganzen Hauses laut Abrechnung.
  final double kostenHaus;

  /// Der eigene Anteil im Vorjahr, zum Vergleich.
  final double? vorjahrAnteil;
  final Paragraf35a art35a;

  /// Teil des eigenen Anteils, der nach § 35a zählt (0..1).
  final double anteil35a;
}

/// Die berechneten Spalten einer Kostenposition.
class Positionsergebnis {
  const Positionsergebnis({
    required this.position,
    required this.meinAnteil,
    required this.betrag35a,
    required this.hinweis,
  });

  final Kostenposition position;
  final double meinAnteil;
  final double betrag35a;
  final Pruefhinweis hinweis;

  /// Änderung gegenüber dem Vorjahr; `null` ohne Vorjahreswert.
  double? get veraenderung {
    final vorjahr = position.vorjahrAnteil ?? 0;
    return vorjahr == 0 ? null : meinAnteil / vorjahr - 1;
  }
}

/// Ergebnis der geprüften Abrechnung (Abschnitt 3 des Blatts Nebenkosten).
class Nebenkostenergebnis {
  const Nebenkostenergebnis({
    required this.eckdaten,
    required this.monate,
    required this.positionen,
    required this.steuerermaessigung,
  });

  final Eckdaten eckdaten;

  /// Volle Monate des Abrechnungszeitraums.
  final int monate;
  final List<Positionsergebnis> positionen;

  /// Ungefähre Ermäßigung der Einkommensteuer aus den § 35a-Beträgen.
  final double steuerermaessigung;

  bool get _mieter => eckdaten.wohnform == Wohnform.miete;

  /// Spätester Zugang: zwölf Monate nach Ende des Zeitraums.
  DateTime? get zugangBis =>
      !_mieter || eckdaten.bis == null ? null : edate(eckdaten.bis!, 12);

  Fristpruefung get frist {
    if (!_mieter) return Fristpruefung.entfaellt;
    final erhalten = eckdaten.erhaltenAm;
    final spaetestens = zugangBis;
    if (erhalten == null || spaetestens == null) return Fristpruefung.offen;
    return erhalten.isAfter(spaetestens) ? Fristpruefung.verspaetet : Fristpruefung.fristgerecht;
  }

  /// Einwendungen sind zwölf Monate nach Zugang möglich.
  DateTime? get einwendungenBis =>
      !_mieter || eckdaten.erhaltenAm == null ? null : edate(eckdaten.erhaltenAm!, 12);

  double get vorauszahlungen => eckdaten.vorauszahlungMonat * monate;

  double get kostenHaus => positionen.fold(0, (s, p) => s + p.position.kostenHaus);
  double get kostenGesamt => positionen.fold(0, (s, p) => s + p.meinAnteil);
  double get vorjahrGesamt => positionen.fold(0, (s, p) => s + (p.position.vorjahrAnteil ?? 0));

  /// Was Mieter nicht tragen müssen; Eigentümer tragen alles.
  double get nichtUmlagefaehig => !_mieter
      ? 0
      : positionen.where((p) => !p.position.umlagefaehig).fold(0, (s, p) => s + p.meinAnteil);

  double get abrechenbar => kostenGesamt - nichtUmlagefaehig;

  /// Guthaben (+) oder Nachzahlung (–) nach Abzug der nicht umlagefähigen Posten.
  double get ergebnis => vorauszahlungen - abrechenbar;

  /// Was die Abrechnung des Vermieters ohne Einwände ergibt; `null` im Eigenheim.
  double? get ergebnisLautVermieter => _mieter ? vorauszahlungen - kostenGesamt : null;

  double get kostenProQmMonat => eckdaten.wohnflaeche == 0 || monate == 0
      ? 0
      : abrechenbar / eckdaten.wohnflaeche / monate;

  /// Mehr als 10 % über dem eigenen Vergleichswert.
  bool get ueberVergleichswert => kostenProQmMonat > eckdaten.vergleichswert * 1.1;

  /// Monatliche Vorauszahlung, die die abrechenbaren Kosten deckt, auf 5 €
  /// aufgerundet.
  double get empfohleneVorauszahlung => monate == 0 ? 0 : roundUp(abrechenbar / monate / 5) * 5;

  double get anpassung => empfohleneVorauszahlung - eckdaten.vorauszahlungMonat;

  double summe35a(Paragraf35a art) =>
      positionen.where((p) => p.position.art35a == art).fold(0, (s, p) => s + p.betrag35a);
}

/// Prüft die Abrechnung: legt die Kosten um, bewertet jede Position und
/// stellt die Vorauszahlungen gegenüber.
///
/// [quoteHaushaltsnah] und [quoteHandwerker] sind die Ermäßigungssätze nach
/// § 35a EStG (Parameter `P_HHQuote` und `P_HWQuote`).
Nebenkostenergebnis berechneNebenkosten({
  required Eckdaten eckdaten,
  required Iterable<Kostenposition> positionen,
  required double quoteHaushaltsnah,
  required double quoteHandwerker,
}) {
  final e = eckdaten;
  final mieter = e.wohnform == Wohnform.miete;

  double anteil(Kostenposition p) {
    if (!mieter) return p.kostenHaus;
    return switch (p.schluessel) {
      Umlageschluessel.wohnflaeche =>
        e.wohnflaecheHaus == 0 ? 0 : p.kostenHaus * e.wohnflaeche / e.wohnflaecheHaus,
      Umlageschluessel.personen =>
        e.personenHaus == 0 ? 0 : p.kostenHaus * e.personen / e.personenHaus,
      Umlageschluessel.einheiten => e.einheiten == 0 ? 0 : p.kostenHaus / e.einheiten,
      Umlageschluessel.direkt => p.kostenHaus,
      null => 0,
    };
  }

  final ergebnisse = [
    for (final p in positionen)
      () {
        final mein = anteil(p);
        final vorjahr = p.vorjahrAnteil ?? 0;
        final veraenderung = vorjahr == 0 ? null : mein / vorjahr - 1;
        return Positionsergebnis(
          position: p,
          meinAnteil: mein,
          betrag35a: p.art35a == Paragraf35a.keine ? 0 : round(mein * p.anteil35a, 2),
          hinweis: mieter && !p.umlagefaehig
              ? Pruefhinweis.nichtUmlagefaehig
              : veraenderung != null && veraenderung > 0.1
                  ? Pruefhinweis.starkGestiegen
                  : Pruefhinweis.ok,
        );
      }(),
  ];
  double summe(Paragraf35a art) =>
      ergebnisse.where((p) => p.position.art35a == art).fold(0, (s, p) => s + p.betrag35a);

  return Nebenkostenergebnis(
    eckdaten: e,
    monate: e.von == null || e.bis == null || e.bis!.isBefore(e.von!)
        ? 0
        : datedifMonate(e.von!, plusTage(e.bis!, 1)),
    positionen: ergebnisse,
    steuerermaessigung: round(
      summe(Paragraf35a.haushaltsnah) * quoteHaushaltsnah +
          summe(Paragraf35a.handwerker) * quoteHandwerker,
      2,
    ),
  );
}
