import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart' show datumText;
import '../konten/kontostand.dart' show centVon;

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

/// Ob [wert] – ein Betrag oder eine Fläche – auf zwei Stellen gerundet null ist, so
/// wie die App ihn zeigt. Durch so einen Rest geteilt, käme Unsinn oder Unendlich
/// heraus; er zählt deshalb wie nicht eingetragen.
bool _istLeer(double wert) => round(wert, 2) == 0;

/// Änderung von [neu] gegenüber [vorjahr] als Anteil; `null` ohne Vorjahreswert und
/// wenn sich kein endlicher Anteil ergibt.
double? _veraenderung(double neu, double vorjahr) {
  if (_istLeer(vorjahr)) return null;
  final anteil = neu / vorjahr - 1;
  return anteil.isFinite ? anteil : null;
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
  double? get veraenderung => _veraenderung(meinAnteil, position.vorjahrAnteil ?? 0);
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

  /// Ob Positionen da sind, aber noch keine Kosten – so steht eine neue
  /// Abrechnung da, bevor ihre Beträge eingetragen sind.
  bool get kostenFehlen => positionen.isNotEmpty && kostenHaus == 0;

  double get kostenGesamt => positionen.fold(0, (s, p) => s + p.meinAnteil);
  double get vorjahrGesamt => positionen.fold(0, (s, p) => s + (p.position.vorjahrAnteil ?? 0));

  /// Änderung der eigenen Kosten gegenüber dem Vorjahr; `null` ohne Vorjahreswerte.
  double? get veraenderungGesamt => _veraenderung(kostenGesamt, vorjahrGesamt);

  /// Was Mieter nicht tragen müssen; Eigentümer tragen alles.
  double get nichtUmlagefaehig => !_mieter
      ? 0
      : positionen.where((p) => !p.position.umlagefaehig).fold(0, (s, p) => s + p.meinAnteil);

  double get abrechenbar => kostenGesamt - nichtUmlagefaehig;

  /// Guthaben (+) oder Nachzahlung (–) nach Abzug der nicht umlagefähigen Posten.
  double get ergebnis => vorauszahlungen - abrechenbar;

  /// Was die Abrechnung des Vermieters ohne Einwände ergibt; `null` im Eigenheim.
  double? get ergebnisLautVermieter => _mieter ? vorauszahlungen - kostenGesamt : null;

  double get kostenProQmMonat => _istLeer(eckdaten.wohnflaeche) || monate == 0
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
        _istLeer(e.wohnflaecheHaus) ? 0 : p.kostenHaus * e.wohnflaeche / e.wohnflaecheHaus,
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
        final veraenderung = _veraenderung(mein, p.vorjahrAnteil ?? 0);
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

/// Betrag der Abrechnung, der nach § 35a EStG zählt, je Art.
typedef Paragraf35aBetrag = ({Paragraf35a art, double betrag});

/// Die Beträge nach § 35a der Abrechnung, haushaltsnahe Dienstleistungen
/// zuerst; eine Art ohne Betrag fehlt. Die Summen sind nicht auf den Cent
/// gerundet: Wer sie speichert, rundet.
List<Paragraf35aBetrag> paragraf35aBetraege(Nebenkostenergebnis e) => [
      for (final art in const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker])
        if (e.summe35a(art) case final betrag when betrag > 0) (art: art, betrag: betrag),
    ];

/// Wie der Steuerbeleg zu einem Betrag nach § 35a heißt und zu welcher
/// Steuerkategorie er gehört – gleich, ob er aus der laufenden Abrechnung
/// gerechnet oder festgehalten ist.
({String beschreibung, String kategorie}) belegtexte35a(Paragraf35a art) => switch (art) {
      Paragraf35a.haushaltsnah => (
          beschreibung: 'Nebenkostenabrechnung – haushaltsnahe Dienstleistungen',
          kategorie: 'Haushaltsnahe Dienstleistungen',
        ),
      Paragraf35a.handwerker => (
          beschreibung: 'Nebenkostenabrechnung – Handwerkerleistungen',
          kategorie: 'Handwerkerleistungen (Arbeitskosten)',
        ),
      Paragraf35a.keine => throw ArgumentError.value(art, 'art', 'zählt nicht nach § 35a'),
    };

/// Die Notiz eines festgehaltenen Belegs nach § 35a: woher er stammt und, wenn
/// beide Tage bekannt sind, aus welchem Zeitraum.
String belegnotiz35a({DateTime? von, DateTime? bis}) => [
      'aus der Nebenkostenabrechnung',
      if (von != null && bis != null) '${datumText(von)} – ${datumText(bis)}',
    ].join(' ');

/// Die Jahre, in die der Zeitraum einer Abrechnung fällt, aufsteigend. Von einem
/// halb eingetragenen Zeitraum zählt der bekannte Tag, und ein Zeitraum mit
/// vertauschten Tagen zählt wie der richtig herum eingetragene.
List<int> zeitraumjahre({DateTime? von, DateTime? bis}) {
  final tage = [?von?.year, ?bis?.year]..sort();
  return [
    if (tage.isNotEmpty)
      for (var jahr = tage.first; jahr <= tage.last; jahr++) jahr,
  ];
}

/// Die Steuerjahre, für die sich die Beträge nach § 35a festhalten lassen: das
/// Jahr des Zugangs, dann die [zeitraumjahre], jedes einmal. Ohne Zugang steht
/// auch das Jahr nach dem Zeitraum zur Wahl – dann kommt die Abrechnung meist –,
/// sofern es nicht nach dem Jahr des Stichtags liegt. Ohne Zugang und Zeitraum
/// sind es das Jahr des Stichtags und das davor.
List<int> steuerjahreZurWahl({
  DateTime? zugang,
  DateTime? von,
  DateTime? bis,
  required int stichtagjahr,
}) {
  final zeitraum = zeitraumjahre(von: von, bis: bis);
  if (zugang != null) return [...{zugang.year, ...zeitraum}];
  if (zeitraum.isEmpty) return [stichtagjahr, stichtagjahr - 1];
  final danach = zeitraum.last + 1;
  return [...zeitraum, if (danach <= stichtagjahr) danach];
}

/// Die Tage, an denen sich eine Abrechnung von der nächsten unterscheidet.
typedef Abrechnungstage = ({DateTime? von, DateTime? bis, DateTime? zugang});

/// Ob nach geänderten Eckdaten zu fragen ist, ob eine neue Abrechnung beginnt.
/// Das ist so, wenn ein eingetragener Tag ein anderer wird oder verschwindet
/// und etwas nach § 35a verloren gehen könnte: Es ist schon [festgehalten],
/// oder die Abrechnung [hatBetraege] nach § 35a. Ein bisher leeres Feld zu
/// füllen, ergänzt nur die laufende Abrechnung.
bool neueAbrechnungFraglich({
  required Abrechnungstage alt,
  required Abrechnungstage neu,
  required bool festgehalten,
  required bool hatBetraege,
}) {
  if (!festgehalten && !hatBetraege) return false;
  bool geaendert(DateTime? vorher, DateTime? nachher) =>
      vorher != null && (nachher == null || nurDatum(vorher) != nurDatum(nachher));
  return geaendert(alt.von, neu.von) ||
      geaendert(alt.bis, neu.bis) ||
      geaendert(alt.zugang, neu.zugang);
}

/// Ob zwei Beträge auf den Cent gleich sind – Summen von Kommazahlen weichen
/// sonst um winzige Reste voneinander ab.
bool gleicherCent(double a, double b) => centVon(a) == centVon(b);
