import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart' show datumText, euro, zahlGenau;
import '../konten/kontostand.dart' show centVon, istGueltigerBetrag, unterschiedAufCent;
import 'kostenkatalog.dart';
import 'nebenkostenbegriffe.dart';
import 'quote.dart';
import 'zeitanteil.dart';

export 'nebenkostenbegriffe.dart';

/// Was an einer Kostenposition auffällt.
sealed class Positionshinweis {
  const Positionshinweis();
}

/// Dem Schlüssel fehlt ein Wert; der gerechnete Anteil ist deshalb 0.
class SchluesselUnvollstaendig extends Positionshinweis {
  const SchluesselUnvollstaendig();
}

/// Kataloghinweis, herausgerechnet oder beides in einem Kennzeichen.
class NichtMitgezaehlt extends Positionshinweis {
  const NichtMitgezaehlt({this.katalog, required this.herausgerechnet});

  final Kataloghinweis? katalog;
  final bool herausgerechnet;
}

/// Der Anteil laut Abrechnung ist ein anderer als der gerechnete.
class WeichtAb extends Positionshinweis {
  const WeichtAb(this.unterschied);

  /// Laut Abrechnung minus gerechnet, auf den Cent.
  final double unterschied;
}

/// Mehr als 10 % über dem Vorjahreswert.
class Gestiegen extends Positionshinweis {
  const Gestiegen(this.veraenderung);

  final double veraenderung;
}

/// Ab diesem Unterschied in Euro weicht ein Anteil ab.
const abweichungAbEuro = 1.0;

/// Die Eckdaten einer Abrechnung. Was hinter dem Vergleichswert steht, ist
/// freiwillig: Leer wird gerechnet wie ohne die Angabe.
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
    this.art,
    this.abrechnungVom,
    this.zahlungsziel,
    this.beglichenAm,
    this.beschlussAm,
    this.faelligLautBeschluss,
    this.vorauszahlungSumme,
    this.vorauszahlungAngerechnet,
    this.vorauszahlungRuecklage,
    this.ergebnisLautAbrechnung,
    this.quote,
    this.mitQuote,
    this.meaEigen,
    this.meaGesamt,
    this.nutzungVon,
    this.nutzungBis,
    this.nachMonaten = false,
    this.getragenHaushaltsnah,
    this.getragenHandwerker,
    this.einwendungAm,
    this.erledigtAm,
    this.einsichtVerlangtAm,
    this.einsichtGenommenAm,
    this.einwendungNotiz,
    this.erledigtNotiz,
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

  /// Gespeicherte Art der Abrechnung; gerechnet wird mit [wirksameArt].
  final String? art;

  /// Datum auf der Abrechnung.
  final DateTime? abrechnungVom;
  final DateTime? zahlungsziel;

  /// Tag, an dem die Nachzahlung bezahlt oder das Guthaben gutgeschrieben ist.
  final DateTime? beglichenAm;

  /// Beschluss über die Jahresabrechnung und der Zahltag darin, beim Hausgeld.
  final DateTime? beschlussAm;
  final DateTime? faelligLautBeschluss;

  /// Vereinbarte Vorauszahlungen des ganzen Zeitraums; leer folgen sie dem
  /// Monatsbetrag. Beim Hausgeld die beschlossenen Vorschüsse.
  final double? vorauszahlungSumme;

  /// Angerechnete Vorauszahlungen, beim Hausgeld die gezahlten Vorschüsse; leer
  /// heißt „wie vereinbart“.
  final double? vorauszahlungAngerechnet;

  /// Beitrag zur Erhaltungsrücklage in den Vorschüssen, nur beim Hausgeld.
  final double? vorauszahlungRuecklage;

  /// Guthaben (+) oder Nachzahlung (–), wie die Abrechnung es nennt.
  final double? ergebnisLautAbrechnung;

  /// Anteil des Haushalts am Eigentum; leer heißt „gehört ganz uns“.
  final double? quote;

  /// Ob mit der Quote gerechnet wird; leer heißt „ja“.
  final bool? mitQuote;

  /// Eigene und alle Miteigentumsanteile.
  final double? meaEigen;
  final double? meaGesamt;

  /// Zeit der Nutzung bei Ein- oder Auszug; leer reicht sie bis an den Rand des
  /// Zeitraums.
  final DateTime? nutzungVon;
  final DateTime? nutzungBis;

  /// Ob nach Monaten statt nach Tagen geteilt wird.
  final bool nachMonaten;

  /// Selbst getragene Beträge nach § 35a; leer gilt die Vorbelegung.
  final double? getragenHaushaltsnah;
  final double? getragenHandwerker;

  final DateTime? einwendungAm;
  final DateTime? erledigtAm;
  final DateTime? einsichtVerlangtAm;
  final DateTime? einsichtGenommenAm;
  final String? einwendungNotiz;
  final String? erledigtNotiz;

  Abrechnungsart get wirksameArt => Abrechnungsart.wirksam(art, wohnform);

  bool get gemietet => wohnform == Wohnform.miete;

  bool get istHausgeld => wohnform == Wohnform.eigentumswohnung;

  /// Die Quote, mit der gerechnet wird; `null`, wenn das Ergebnis voll zählt.
  double? get wirksameQuote => gemietet || mitQuote == false ? null : geltendeQuote(quote);

  /// Woran das Steuerjahr der Beträge nach § 35a hängt.
  DateTime? get stichtag35a => istHausgeld ? beschlussAm : erhaltenAm;

  /// Jahr der Abrechnung; `null` ohne Ende des Zeitraums.
  int? get jahr => bis?.year;

  /// Die Zeit der Nutzung; `null`, wenn der ganze Zeitraum zählt.
  Tagesspanne? get nutzungszeitraum =>
      nutzungszeit(von: von, bis: bis, nutzungVon: nutzungVon, nutzungBis: nutzungBis);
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
    this.katalog,
    this.eigenerWert,
    this.gesamtwert,
    this.massEinheit,
    this.anteilLautAbrechnung,
    this.ausRuecklage = false,
    this.zeitanteil,
    this.heizkosten = false,
  });

  final String kostenart;

  /// Ob die Position beim Nachrechnen mitzählt; wirkt nur bei „Gemietet“.
  final bool umlagefaehig;
  final Umlageschluessel? schluessel;

  /// Kosten des ganzen Hauses laut Abrechnung.
  final double kostenHaus;

  /// Der eigene Anteil im Vorjahr, zum Vergleich.
  final double? vorjahrAnteil;
  final Paragraf35a art35a;

  /// Teil des eigenen Anteils, der nach § 35a zählt (0..1).
  final double anteil35a;

  /// Die Kostenart im Katalog; leer heißt „nicht zugeordnet“.
  final Katalogwert? katalog;

  /// Eigener Wert, Gesamtwert und Einheit beim eigenen Schlüssel.
  final double? eigenerWert;
  final double? gesamtwert;
  final String? massEinheit;

  /// Der eigene Anteil, wie die Abrechnung ihn nennt.
  final double? anteilLautAbrechnung;

  /// Aus der Erhaltungsrücklage bezahlt; wirkt nur beim Hausgeld.
  final bool ausRuecklage;

  /// Eigene Wahl zur Aufteilung nach der Zeit; leer entscheidet der Schlüssel.
  final Zeitanteil? zeitanteil;
  final bool heizkosten;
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

/// Der Vergleichswert einer Position. Ohne [jahr] hat ihn der Nutzer eingetragen.
typedef Vorjahreswert = ({double betrag, int? jahr, int? umgerechnetAufTage});

/// Die berechneten Spalten einer Kostenposition.
class Positionsergebnis {
  const Positionsergebnis({
    required this.position,
    required this.meinAnteil,
    required this.betrag35a,
    this.zeitanteil,
    this.vorjahr,
    this.vorjahrAutomatisch,
    this.hinweise = const [],
  });

  final Kostenposition position;

  /// Gerechneter Anteil nach Schlüssel und Zeit.
  final double meinAnteil;

  /// Wie nach der Zeit geteilt wurde; `null`: voll.
  final Nutzungsanteil? zeitanteil;
  final Vorjahreswert? vorjahr;

  /// Der Wert aus der Abrechnung davor, auch wenn ein eigener eingetragen ist und
  /// vorgeht. Gerechnet wird nur mit [vorjahr].
  final Vorjahreswert? vorjahrAutomatisch;
  final double betrag35a;

  /// Alle Hinweise in fester Reihenfolge, der wichtigste zuerst.
  final List<Positionshinweis> hinweise;

  /// Laut Abrechnung, sonst gerechnet.
  double get geltenderAnteil => position.anteilLautAbrechnung ?? meinAnteil;

  /// Änderung gegenüber dem Vorjahr; `null` ohne Vorjahreswert.
  double? get veraenderung => _veraenderung(meinAnteil, vorjahr?.betrag ?? 0);
}

/// Die Ermäßigungssätze eines Jahres; `null`, wenn einer fehlt.
typedef Paragraf35aSaetze = ({
  int jahr,
  double? haushaltsnah,
  double? handwerker,
  Set<Paragraf35a> vorlaeufig,
});

/// Ergebnis der geprüften Abrechnung (Abschnitt 3 des Blatts Nebenkosten).
class Nebenkostenergebnis {
  const Nebenkostenergebnis({
    required this.eckdaten,
    required this.monate,
    required this.positionen,
    required this.steuerermaessigung,
    this.fehlendeSaetze = const [],
    this.ermaessigungVorlaeufig = false,
  });

  final Eckdaten eckdaten;

  /// Monate, mit denen gerechnet wird: bei Ein- oder Auszug die der Nutzung,
  /// sonst die vollen Monate des Zeitraums.
  final double monate;
  final List<Positionsergebnis> positionen;

  /// Ermäßigung der Einkommensteuer aus den § 35a-Beträgen, ohne Höchstbetrag;
  /// `null`, wenn zu einem Betrag der Satz fehlt.
  final double? steuerermaessigung;

  /// Die Arten mit Betrag, zu denen der Satz fehlt.
  final List<Paragraf35a> fehlendeSaetze;

  /// Ob der Satz zu einem der Beträge noch vorläufig ist.
  final bool ermaessigungVorlaeufig;

  bool get _mieter => eckdaten.gemietet;

  /// Bis wann die Abrechnung zugehen muss: zwölf Monate nach dem Ende des
  /// Zeitraums; ein Monatsletzter bleibt Monatsletzter.
  DateTime? get zugangBis =>
      !_mieter || eckdaten.bis == null ? null : zwoelfMonateWeiter(eckdaten.bis!);

  /// Einwendungen sind zwölf Monate nach Zugang möglich.
  DateTime? get einwendungenBis =>
      !_mieter || eckdaten.erhaltenAm == null ? null : edate(eckdaten.erhaltenAm!, 12);

  /// Vereinbarte Vorauszahlungen, beim Hausgeld die beschlossenen Vorschüsse.
  double get vereinbart =>
      eckdaten.vorauszahlungSumme ?? eckdaten.vorauszahlungMonat * monate;

  /// Angerechnete Vorauszahlungen; ohne Eintrag die vereinbarten.
  double get angerechnet => eckdaten.vorauszahlungAngerechnet ?? vereinbart;

  /// Womit gerechnet wird: bei „Gemietet“ die angerechneten, sonst die
  /// vereinbarten.
  double get vorauszahlungen => _mieter ? angerechnet : vereinbart;

  /// Um wie viel weniger angerechnet oder gezahlt ist als vereinbart. Der
  /// Rückstand steht nie im Ergebnis.
  double get rueckstand {
    if (eckdaten.wohnform == Wohnform.eigenheim || eckdaten.vorauszahlungAngerechnet == null) {
      return 0;
    }
    return mehrAufCent(vereinbart, angerechnet) ?? 0;
  }

  double get kostenHaus => positionen.fold(0, (s, p) => s + p.position.kostenHaus);

  /// Ob Positionen da sind, aber noch keine Kosten – so steht eine neue
  /// Abrechnung da, bevor ihre Beträge eingetragen sind.
  bool get kostenFehlen => positionen.isNotEmpty && kostenHaus == 0;

  /// Ob Kosten eingetragen sind; sonst sagt [nachgerechnet] nichts aus.
  bool get hatKosten => positionen.isNotEmpty && !kostenFehlen;

  /// Ob eine mitgezählte Position Kosten hat, aber keinen vollständigen
  /// Schlüssel. Die Kosten sind dann zu niedrig.
  bool get schluesselUnvollstaendig => positionen.any(
        (p) =>
            !_ausRuecklage(p) &&
            !_istHerausgerechnet(p) &&
            p.hinweise.any((h) => h is SchluesselUnvollstaendig),
      );

  bool _ausRuecklage(Positionsergebnis p) => eckdaten.istHausgeld && p.position.ausRuecklage;

  bool _istHerausgerechnet(Positionsergebnis p) => _mieter && !p.position.umlagefaehig;

  /// Summe der Anteile; beim Hausgeld ohne das aus der Rücklage Bezahlte.
  double get kostenGesamt =>
      positionen.where((p) => !_ausRuecklage(p)).fold(0, (s, p) => s + p.meinAnteil);

  /// Was beim Hausgeld aus der Erhaltungsrücklage bezahlt ist.
  double get ausRuecklage =>
      positionen.where(_ausRuecklage).fold(0, (s, p) => s + p.meinAnteil);

  /// Summe der Vorjahreswerte zu den Positionen, die auch in [kostenGesamt]
  /// stehen.
  double get vorjahrGesamt => positionen
      .where((p) => !_ausRuecklage(p))
      .fold(0, (s, p) => s + (p.vorjahr?.betrag ?? 0));

  /// Änderung der eigenen Kosten gegenüber dem Vorjahr; `null` ohne Vorjahreswerte.
  double? get veraenderungGesamt => _veraenderung(kostenGesamt, vorjahrGesamt);

  /// Was beim Nachrechnen nicht mitzählt; nur bei „Gemietet“.
  double get herausgerechnet => !_mieter
      ? 0
      : positionen.where(_istHerausgerechnet).fold(0, (s, p) => s + p.meinAnteil);

  double get abrechenbar => kostenGesamt - herausgerechnet;

  /// Guthaben (+) oder Nachzahlung (–) aus den eingetragenen Kosten – immer eine
  /// Zahl, auch ohne Kosten. Beim Hausgeld gehört der Beitrag zur Rücklage nicht
  /// zu den Kosten und geht vorher von den Vorschüssen ab.
  double get nachgerechnet => eckdaten.istHausgeld
      ? vereinbart - (eckdaten.vorauszahlungRuecklage ?? 0) - abrechenbar
      : vorauszahlungen - abrechenbar;

  /// Das Ergebnis der ganzen Abrechnung: laut Abrechnung, sonst nachgerechnet.
  /// `null` ohne Kosten und solange ein Schlüssel unvollständig ist.
  double? get ergebnisAbrechnung =>
      eckdaten.ergebnisLautAbrechnung ??
      (hatKosten && !schluesselUnvollstaendig ? nachgerechnet : null);

  /// Was davon den Haushalt trifft: mit Quote auf den Cent gerundet, sonst
  /// derselbe Wert.
  double? get ergebnisHaushalt {
    final ganz = ergebnisAbrechnung;
    final quote = eckdaten.wirksameQuote;
    return ganz == null || quote == null ? ganz : round(ganz * quote, 2);
  }

  /// Laut Abrechnung minus nachgerechnet, auf den Cent; `null`, wenn es nichts
  /// zu vergleichen gibt.
  double? get unterschied {
    final laut = eckdaten.ergebnisLautAbrechnung;
    if (laut == null || !hatKosten || schluesselUnvollstaendig) return null;
    return istGueltigerBetrag(laut) && istGueltigerBetrag(nachgerechnet)
        ? unterschiedAufCent(laut, nachgerechnet)
        : null;
  }

  /// Was sich ergibt, wenn nichts herausgerechnet wird; nur bei „Gemietet“.
  double? get ohneHerausrechnen => _mieter ? vorauszahlungen - kostenGesamt : null;

  double get kostenProQmMonat => _istLeer(eckdaten.wohnflaeche) || monate == 0
      ? 0
      : abrechenbar / eckdaten.wohnflaeche / monate;

  /// Mehr als 10 % über dem eigenen Vergleichswert.
  bool get ueberVergleichswert => kostenProQmMonat > eckdaten.vergleichswert * 1.1;

  /// Monatliche Vorauszahlung, die die abrechenbaren Kosten deckt, auf 5 €
  /// aufgerundet. `null` beim Hausgeld und solange ein Schlüssel unvollständig
  /// ist, weil die Kosten dann zu niedrig sind.
  double? get rechnerischeVorauszahlung {
    if (eckdaten.istHausgeld || schluesselUnvollstaendig) return null;
    return monate == 0 ? 0 : roundUp(abrechenbar / monate / 5) * 5;
  }

  /// Unterschied der [rechnerischeVorauszahlung] zur vereinbarten je Monat.
  double? get anpassung {
    final rechnerisch = rechnerischeVorauszahlung;
    final summe = eckdaten.vorauszahlungSumme;
    if (rechnerisch == null || summe != null && monate == 0) return null;
    return rechnerisch - (summe == null ? eckdaten.vorauszahlungMonat : summe / monate);
  }

  /// Summe der Positionen einer Art nach § 35a.
  double summe35a(Paragraf35a art) =>
      positionen.where((p) => p.position.art35a == art).fold(0, (s, p) => s + p.betrag35a);

  /// Womit der Betrag einer Art beginnt: die Summe der Positionen, mit Quote auf
  /// den Cent gerundet.
  double vorbelegung35a(Paragraf35a art) {
    final summe = summe35a(art);
    final quote = eckdaten.wirksameQuote;
    return quote == null ? summe : round(summe * quote, 2);
  }

  /// Was nach § 35a zählt: der selbst getragene Betrag unverändert, sonst die
  /// Vorbelegung.
  double betrag35a(Paragraf35a art) => _getragen(art) ?? vorbelegung35a(art);

  double? _getragen(Paragraf35a art) => switch (art) {
        Paragraf35a.haushaltsnah => eckdaten.getragenHaushaltsnah,
        Paragraf35a.handwerker => eckdaten.getragenHandwerker,
        Paragraf35a.keine => null,
      };

  /// Ob ein Betrag nach § 35a noch auf der Vorbelegung mit der Quote beruht.
  bool get vorbelegtMitQuote =>
      eckdaten.wirksameQuote != null &&
      _arten35a.any((art) => _getragen(art) == null && vorbelegung35a(art) > 0);
}

/// Die Arten, die nach § 35a zählen, in der Reihenfolge der Anzeige.
const _arten35a = [Paragraf35a.haushaltsnah, Paragraf35a.handwerker];

/// Um wie viel [a] auf den Cent über [b] liegt; `null`, wenn es nicht darüber
/// liegt oder sich nicht vergleichen lässt.
double? mehrAufCent(double a, double b) {
  if (!istGueltigerBetrag(a) || !istGueltigerBetrag(b)) return null;
  final mehr = unterschiedAufCent(a, b);
  return mehr > 0 ? mehr : null;
}

/// Ob dem Schlüssel von [p] ein Wert fehlt: bei Miteigentumsanteilen in den
/// Eckdaten [e], beim eigenen Schlüssel an der Position. Ein eigener Wert von 0
/// ist vollständig. Beim eigenen Haus wirkt kein Schlüssel.
bool schluesselFehlt(Kostenposition p, Eckdaten e) {
  bool fehlt(double? eigen, double? gesamt) =>
      eigen == null || gesamt == null || _istLeer(gesamt);
  if (e.wohnform == Wohnform.eigenheim) return false;
  return switch (p.schluessel) {
    Umlageschluessel.miteigentumsanteile => fehlt(e.meaEigen, e.meaGesamt),
    Umlageschluessel.eigener => fehlt(p.eigenerWert, p.gesamtwert),
    _ => false,
  };
}

/// Wie [p] nach der Zeit der Nutzung geteilt wird; `null`, wenn sie voll zählt.
/// Ohne eigene Wahl zählen Verbrauch und eigener Schlüssel voll, beim eigenen
/// Haus wird alles geteilt.
Nutzungsanteil? positionsanteil(Kostenposition p, Eckdaten e) {
  final voll = p.zeitanteil == null
      ? e.wohnform != Wohnform.eigenheim &&
          (p.schluessel == Umlageschluessel.direkt || p.schluessel == Umlageschluessel.eigener)
      : p.zeitanteil == Zeitanteil.voll;
  return voll
      ? null
      : nutzungsanteil(
          von: e.von,
          bis: e.bis,
          nutzungVon: e.nutzungVon,
          nutzungBis: e.nutzungBis,
          inMonaten: e.nachMonaten,
        );
}

/// Anteil an den Kosten von [p], bevor nach der Zeit geteilt wird.
double _anteilNachSchluessel(Kostenposition p, Eckdaten e) {
  double teil(double? eigen, double? gesamt) =>
      eigen == null || gesamt == null || _istLeer(gesamt) ? 0 : p.kostenHaus * eigen / gesamt;
  if (e.wohnform == Wohnform.eigenheim) return p.kostenHaus;
  return switch (p.schluessel) {
    Umlageschluessel.wohnflaeche =>
      _istLeer(e.wohnflaecheHaus) ? 0 : p.kostenHaus * e.wohnflaeche / e.wohnflaecheHaus,
    Umlageschluessel.personen =>
      e.personenHaus == 0 ? 0 : p.kostenHaus * e.personen / e.personenHaus,
    Umlageschluessel.einheiten => e.einheiten == 0 ? 0 : p.kostenHaus / e.einheiten,
    Umlageschluessel.direkt => p.kostenHaus,
    Umlageschluessel.miteigentumsanteile => teil(e.meaEigen, e.meaGesamt),
    Umlageschluessel.eigener => teil(p.eigenerWert, p.gesamtwert),
    null => 0,
  };
}

/// Rechnet eine Position; [automatisch] ist der Vorjahreswert aus der
/// Abrechnung davor. Eine eigene Eingabe geht ihm vor, auch 0.
Positionsergebnis _rechnePosition(Kostenposition p, Eckdaten e, Vorjahreswert? automatisch) {
  final basis = _anteilNachSchluessel(p, e);
  final zeit = positionsanteil(p, e);
  final mein = zeit == null ? basis : basis * zeit.teil / zeit.ganz;
  final geltend = p.anteilLautAbrechnung ?? mein;
  final eingetragen = p.vorjahrAnteil;
  final vorjahr = eingetragen == null
      ? automatisch
      : (betrag: eingetragen, jahr: null, umgerechnetAufTage: null);
  final veraenderung = _veraenderung(mein, vorjahr?.betrag ?? 0);
  final gestiegen = veraenderung != null && veraenderung > 0.1;
  final herausgerechnet = e.gemietet && !p.umlagefaehig;

  List<Positionshinweis> hinweise() {
    final katalog = kataloghinweis(p.katalog, nutzung: e.wohnform, bis: e.bis, anteil: geltend);
    final unvollstaendig = p.kostenHaus != 0 && schluesselFehlt(p, e);
    final laut = p.anteilLautAbrechnung;
    final unterschied = laut != null &&
            p.kostenHaus != 0 &&
            istGueltigerBetrag(laut) &&
            istGueltigerBetrag(mein)
        ? unterschiedAufCent(laut, mein)
        : 0.0;
    return [
      if (unvollstaendig) const SchluesselUnvollstaendig(),
      if (katalog != null || herausgerechnet)
        NichtMitgezaehlt(katalog: katalog, herausgerechnet: herausgerechnet),
      if (!unvollstaendig && unterschied.abs() >= abweichungAbEuro) WeichtAb(unterschied),
      if (!unvollstaendig &&
          gestiegen &&
          istGueltigerBetrag(mein) &&
          (veraenderung * 100).isFinite)
        Gestiegen(veraenderung),
    ];
  }

  return Positionsergebnis(
    position: p,
    meinAnteil: mein,
    zeitanteil: zeit,
    vorjahr: vorjahr,
    vorjahrAutomatisch: automatisch,
    betrag35a: p.art35a == Paragraf35a.keine ? 0 : round(geltend * p.anteil35a, 2),
    hinweise: hinweise(),
  );
}

/// Prüft die Abrechnung: legt die Kosten um, bewertet jede Position und
/// stellt die Vorauszahlungen gegenüber.
///
/// [saetze] sind die Ermäßigungssätze nach § 35a EStG. [vorjahr] gehört der
/// Reihe nach zu [positionen]; leer gibt es keine automatischen Vergleichswerte.
Nebenkostenergebnis berechneNebenkosten({
  required Eckdaten eckdaten,
  required Iterable<Kostenposition> positionen,
  required Paragraf35aSaetze saetze,
  List<Vorjahreswert?> vorjahr = const [],
}) {
  final e = eckdaten;
  final ergebnisse = [
    for (final (i, p) in positionen.indexed)
      _rechnePosition(p, e, i < vorjahr.length ? vorjahr[i] : null),
  ];
  final monate = vorauszahlungsmonate(
    von: e.von,
    bis: e.bis,
    nutzungVon: e.nutzungVon,
    nutzungBis: e.nutzungBis,
  );

  final ohneErmaessigung = Nebenkostenergebnis(
    eckdaten: e,
    monate: monate,
    positionen: ergebnisse,
    steuerermaessigung: null,
  );
  final haushaltsnah = ohneErmaessigung.betrag35a(Paragraf35a.haushaltsnah);
  final handwerker = ohneErmaessigung.betrag35a(Paragraf35a.handwerker);
  final satzHaushaltsnah = saetze.haushaltsnah;
  final satzHandwerker = saetze.handwerker;
  final fehlende = [
    if (haushaltsnah != 0 && satzHaushaltsnah == null) Paragraf35a.haushaltsnah,
    if (handwerker != 0 && satzHandwerker == null) Paragraf35a.handwerker,
  ];
  final vorlaeufig = saetze.vorlaeufig;
  return Nebenkostenergebnis(
    eckdaten: e,
    monate: monate,
    positionen: ergebnisse,
    steuerermaessigung: fehlende.isNotEmpty
        ? null
        : round(
            haushaltsnah * (satzHaushaltsnah ?? 0) + handwerker * (satzHandwerker ?? 0),
            2,
          ),
    fehlendeSaetze: fehlende,
    ermaessigungVorlaeufig:
        haushaltsnah != 0 && vorlaeufig.contains(Paragraf35a.haushaltsnah) ||
            handwerker != 0 && vorlaeufig.contains(Paragraf35a.handwerker),
  );
}

/// Eigener Wert und Gesamtwert eines Schlüssels.
typedef Schluesselwert = ({double eigen, double gesamt});

/// Die beiden Zahlen hinter dem Anteil: Fläche, Personen, 1 von n Einheiten,
/// Miteigentumsanteile oder eigener Schlüssel. `null` bei festem Betrag, beim
/// eigenen Haus und wenn ein Wert fehlt.
Schluesselwert? schluesselwert(Kostenposition p, Eckdaten e) {
  if (e.wohnform == Wohnform.eigenheim || schluesselFehlt(p, e)) return null;
  Schluesselwert? wert(double? eigen, double? gesamt) =>
      eigen == null || gesamt == null ? null : (eigen: eigen, gesamt: gesamt);
  return switch (p.schluessel) {
    Umlageschluessel.wohnflaeche => _istLeer(e.wohnflaeche) || _istLeer(e.wohnflaecheHaus)
        ? null
        : (eigen: e.wohnflaeche, gesamt: e.wohnflaecheHaus),
    Umlageschluessel.personen => e.personen == 0 || e.personenHaus == 0
        ? null
        : (eigen: e.personen.toDouble(), gesamt: e.personenHaus.toDouble()),
    Umlageschluessel.einheiten =>
      e.einheiten == 0 ? null : (eigen: 1, gesamt: e.einheiten.toDouble()),
    Umlageschluessel.miteigentumsanteile => wert(e.meaEigen, e.meaGesamt),
    Umlageschluessel.eigener => wert(p.eigenerWert, p.gesamtwert),
    Umlageschluessel.direkt || null => null,
  };
}

/// Die Zeile unter dem Betrag einer Position; `null` bei vollem festem Betrag
/// und bei unvollständigem Schlüssel.
String? rechenzeile(Positionsergebnis p, Eckdaten e) {
  final position = p.position;
  final zeit = p.zeitanteil;
  final wert = schluesselwert(position, e);
  final fest = e.wohnform == Wohnform.eigenheim || position.schluessel == Umlageschluessel.direkt;
  if (fest ? zeit == null : wert == null) return null;
  final schluessel = wert == null
      ? ''
      : switch (position.schluessel) {
          Umlageschluessel.wohnflaeche =>
            ' × ${zahlGenau(wert.eigen)}\u00A0m² / ${zahlGenau(wert.gesamt)}\u00A0m²',
          Umlageschluessel.personen =>
            ' × ${zahlGenau(wert.eigen)} / ${zahlGenau(wert.gesamt)} Personen',
          Umlageschluessel.einheiten => ' / ${zahlGenau(wert.gesamt)} Wohneinheiten',
          _ => ' × ${zahlGenau(wert.eigen)} / ${zahlGenau(wert.gesamt)}',
        };
  final zeitraum = zeit == null
      ? ''
      : ' × ${zahlGenau(zeit.teil)} / ${zahlGenau(zeit.ganz)} '
          '${zeit.inMonaten ? 'Monate' : 'Tage'}';
  return '${euro(p.meinAnteil)} = ${euro(position.kostenHaus)}$schluessel$zeitraum';
}

/// Betrag der Abrechnung, der nach § 35a EStG zählt, je Art.
typedef Paragraf35aBetrag = ({Paragraf35a art, double betrag});

/// Die Beträge nach § 35a der Abrechnung, haushaltsnahe Dienstleistungen
/// zuerst; eine Art ohne Betrag fehlt. Selbst getragene Beträge gehen vor. Die
/// Summen sind nicht auf den Cent gerundet: Wer sie speichert, rundet.
List<Paragraf35aBetrag> paragraf35aBetraege(Nebenkostenergebnis e) => [
      for (final art in _arten35a)
        if (e.betrag35a(art) case final betrag when betrag > 0) (art: art, betrag: betrag),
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
/// Jahr des Zugangs, dann die [zeitraumjahre], jedes einmal. Beim Hausgeld ist
/// der [zugang] der Tag des Beschlusses. Ohne Zugang steht auch das Jahr nach dem
/// Zeitraum zur Wahl – dann kommt die Abrechnung meist –, sofern es nicht nach
/// dem Jahr des Stichtags liegt. Ohne Zugang und Zeitraum sind es das Jahr des
/// Stichtags und das davor.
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

/// Wie es um die Beträge nach § 35a einer Abrechnung steht. Die erste
/// zutreffende Lage gilt; nur bei [offen] zählen sie von selbst.
enum Paragraf35aLage {
  /// Die Beträge stehen schon als Belege.
  festgehalten,

  /// Eine Berichtigung hat die Abrechnung ersetzt.
  zaehltNicht,

  /// Der Haushalt wohnt dort nicht selbst.
  nichtSelbstBewohnt,

  /// Eine Abrechnung davor in der Kette der Berichtigungen ist festgehalten.
  urspruenglicheFestgehalten,

  /// Ohne den Tag, an dem das Steuerjahr hängt.
  ohneStichtag,
  offen,
}

Paragraf35aLage paragraf35aLage({
  required bool festgehalten,
  required bool zaehlt,
  required bool selbstBewohnt,
  required bool urspruenglicheFestgehalten,
  required DateTime? stichtag,
}) {
  if (festgehalten) return Paragraf35aLage.festgehalten;
  if (!zaehlt) return Paragraf35aLage.zaehltNicht;
  if (!selbstBewohnt) return Paragraf35aLage.nichtSelbstBewohnt;
  if (urspruenglicheFestgehalten) return Paragraf35aLage.urspruenglicheFestgehalten;
  return stichtag == null ? Paragraf35aLage.ohneStichtag : Paragraf35aLage.offen;
}

/// Die Abrechnungen mit verschieden gewähltem Steuerjahr, je mit dem Jahr ihres
/// Stichtags. Verglichen wird die Wahl – das Jahr des Stichtags oder ein anderes –
/// unter allen Abrechnungen mit einem Stichtag im selben Jahr.
Map<int, int> verschiedeneSteuerjahre(
  Iterable<({int id, DateTime stichtag, int steuerjahr})> abrechnungen,
) {
  final wahl = <int, Set<bool>>{};
  for (final a in abrechnungen) {
    (wahl[a.stichtag.year] ??= {}).add(a.steuerjahr == a.stichtag.year);
  }
  return {
    for (final a in abrechnungen)
      if (wahl[a.stichtag.year]!.length > 1) a.id: a.stichtag.year,
  };
}

/// Ob zwei Beträge auf den Cent gleich sind – Summen von Kommazahlen weichen
/// sonst um winzige Reste voneinander ab.
bool gleicherCent(double a, double b) => centVon(a) == centVon(b);
