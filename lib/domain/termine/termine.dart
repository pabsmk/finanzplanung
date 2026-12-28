import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import '../nebenkosten/nebenkostenfristen.dart' show Nebenkostenterminart, Prueftermin;
import '../steuer/erklaerung.dart' show erklaerungAusKennung;

/// Termine, die höchstens so viele Tage zurückliegen, bleiben in der Liste.
const rueckschauTage = 30;

/// Bis zu dieser Zahl von Tagen gilt ein Termin als dringend („⚠“).
const dringendBisTage = 30;

/// Bis zu dieser Zahl von Tagen steht ein Termin bald an („●“).
const baldBisTage = 90;

/// Woher ein Termin stammt – in der Reihenfolge, in der das Blatt
/// „Termine & Fristen“ seine Quellen untereinander stapelt. Termine am selben
/// Tag bleiben in dieser Reihenfolge.
enum Terminquelle {
  vertraege('Verträge'),
  zaehler('Zähler'),
  kredite('Kredite'),
  sparziele('Sparziele'),
  abrechnungen('Abrechnungen'),

  /// Eigene Termine tragen einen frei gewählten Bereich.
  eigene('Sonstiges'),
  steuer('Steuer'),
  nebenkosten('Nebenkosten'),
  baufinanzierung('Baufinanzierung'),
  rente('Rente'),

  /// Fällige und endende Einnahmen und Ausgaben.
  posten('Einnahmen & Ausgaben'),

  /// Bewilligte Leistungen und was an ihrem Ende zu tun ist.
  zuschuesse('Zuschüsse');

  const Terminquelle(this.bereich);

  /// Bereich, unter dem die Termine dieser Quelle in der Liste stehen.
  final String bereich;
}

/// Welcher Art ein Termin ist – daran erkennt die App einen abgehakten Termin
/// wieder, auch wenn er umbenannt wird oder sein Datum wandert.
///
/// Der Name jeder Art steht in der Datenbank bei den erledigten Terminen; nie
/// umbenennen, neue Arten hinten anhängen.
enum Terminart {
  kuendigungsfrist(Terminquelle.vertraege, abhakbar: true),
  vertragsende(Terminquelle.vertraege),
  sonderkuendigungVertrag(Terminquelle.vertraege, abhakbar: true),
  letzteRate(Terminquelle.kredite),
  abrechnung(Terminquelle.abrechnungen, abhakbar: true),
  zaehlerablesung(Terminquelle.zaehler),
  bestandsablesung(Terminquelle.zaehler),
  ablesungZumPreiswechsel(Terminquelle.zaehler),
  sonderkuendigungZaehler(Terminquelle.zaehler, abhakbar: true),
  preisgarantie(Terminquelle.zaehler, abhakbar: true),
  nachbestellen(Terminquelle.zaehler),
  vorratAufgebraucht(Terminquelle.zaehler),
  einwendungsfrist(Terminquelle.nebenkosten, abhakbar: true),
  endeZinsbindung(Terminquelle.baufinanzierung, abhakbar: true),
  forwardDarlehen(Terminquelle.baufinanzierung, abhakbar: true),
  steuererklaerung(Terminquelle.steuer, abhakbar: true),
  sparziel(Terminquelle.sparziele),
  eigener(Terminquelle.eigene, abhakbar: true),
  beitragFaellig(Terminquelle.vertraege),
  einnahmeFaellig(Terminquelle.posten),
  ausgabeFaellig(Terminquelle.posten),
  einnahmeEndet(Terminquelle.posten),
  ausgabeEndet(Terminquelle.posten),
  bescheidPruefen(Terminquelle.steuer, abhakbar: true),
  steuernachzahlung(Terminquelle.steuer, abhakbar: true),
  steuervorauszahlung(Terminquelle.steuer, abhakbar: true),
  weiterantrag(Terminquelle.zuschuesse, abhakbar: true),
  abrechnungszugang(Terminquelle.nebenkosten, abhakbar: true, ohneRueckschau: true),
  beschlussPruefen(Terminquelle.nebenkosten, abhakbar: true),
  abrechnungsjahrEndet(Terminquelle.zaehler),
  jahresrechnungErwartet(Terminquelle.zaehler);

  const Terminart(this.quelle, {this.abhakbar = false, this.ohneRueckschau = false});

  final Terminquelle quelle;

  /// Ob sich ein Termin dieser Art von Hand abhaken lässt. Die übrigen
  /// erledigen sich durch die Eingaben in ihrem Modul von selbst.
  ///
  /// Beim Termin eines einmaligen Postens und einer Vorauszahlung steht der
  /// Haken an der Zeile selbst, nicht unter den erledigten Terminen.
  final bool abhakbar;

  /// Ob ein Termin dieser Art auch länger als [rueckschauTage] nach seinem Tag
  /// in der Liste bleibt und sich noch abhaken lässt.
  final bool ohneRueckschau;
}

/// Woran ein abgehakter Termin wiedererkannt wird: Art, Nummer der Quelle
/// (bei den Terminen der Steuer das Steuerjahr, bei zwei Erklärungen mit `/1`
/// oder `/2` dahinter) und Anlass als `JJJJ-MM-TT`; Fehlendes steht als ''.
/// Eine Vorauszahlung trägt die Nummer der Rate und keinen Anlass, ein
/// Weiterantrag die Nummer der Bewilligung und als Anlass das Ende ihres
/// Zeitraums – nie den Tag, an dem der Termin gerade steht. „Muss zugehen bis“
/// trägt Wohnung und Art, weil es die Abrechnung meist noch gar nicht gibt.
/// Records vergleichen nach Wert und taugen deshalb als Element einer Menge.
typedef Terminschluessel = ({Terminart art, String kennung, String anlass});

/// Der Tag als `JJJJ-MM-TT`, genau wie die Datenbank Tage speichert.
String anlassText(DateTime tag) =>
    '${tag.year.toString().padLeft(4, '0')}-'
    '${tag.month.toString().padLeft(2, '0')}-'
    '${tag.day.toString().padLeft(2, '0')}';

final _anlassMuster = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Der Tag zu einem Anlass aus [anlassText]; `null` bei '' und bei allem,
/// was kein echter Kalendertag ist (etwa `2027-02-30`).
DateTime? anlassTag(String anlass) {
  if (!_anlassMuster.hasMatch(anlass)) return null;
  final tag = DateTime.utc(
    int.parse(anlass.substring(0, 4)),
    int.parse(anlass.substring(5, 7)),
    int.parse(anlass.substring(8, 10)),
  );
  // DateTime rechnet einen 30. Februar still in den März um.
  return anlassText(tag) == anlass ? tag : null;
}

/// Die Terminart zu einer Art aus dem Rechenkern der Nebenkosten.
Terminart terminartVon(Nebenkostenterminart art) => switch (art) {
      Nebenkostenterminart.abrechnungszugang => Terminart.abrechnungszugang,
      Nebenkostenterminart.einwendungsfrist => Terminart.einwendungsfrist,
      Nebenkostenterminart.beschlussPruefen => Terminart.beschlussPruefen,
    };

/// Der Schlüssel, unter dem der Haken eines Prüftermins steht.
Terminschluessel terminschluessel(Prueftermin termin) => (
      art: terminartVon(termin.art),
      kennung: termin.kennung,
      anlass: anlassText(termin.anlass),
    );

/// Der Schlüssel zu einer gespeicherten Zeile; `null`, wenn [art] keine
/// bekannte Art ist – etwa aus einer Sicherung einer neueren Version.
Terminschluessel? schluesselAus({
  required String art,
  required String kennung,
  required String anlass,
}) {
  final bekannt = Terminart.values.asNameMap()[art];
  if (bekannt == null) return null;
  return (art: bekannt, kennung: kennung, anlass: anlass);
}

/// Text der Spalte „Zum Termin“ im Verlauf. Er entsteht allein aus dem
/// Schlüssel, weil es die Quelle eines alten Hakens oft nicht mehr gibt.
/// Die übrigen Arten zeigen auch mit Anlass einen Strich: Ihr Anlass ist
/// nur Teil der Kennung und sagt im Verlauf nichts Eigenes.
String zumTermin(Terminschluessel s) {
  if (s.art
      case Terminart.steuererklaerung ||
          Terminart.bescheidPruefen ||
          Terminart.steuernachzahlung) {
    final jahr = erklaerungAusKennung(s.kennung)?.steuerjahr;
    return jahr == null ? '–' : 'Steuerjahr $jahr';
  }
  final tag = anlassTag(s.anlass);
  if (tag == null) return '–';
  final text = datumText(tag);
  return switch (s.art) {
    Terminart.kuendigungsfrist => 'zum $text',
    Terminart.sonderkuendigungVertrag => 'Erhöhung ab $text',
    Terminart.forwardDarlehen => 'Zinsbindung bis $text',
    Terminart.weiterantrag => 'bewilligt bis $text',
    Terminart.beschlussPruefen => 'Beschluss vom $text',
    Terminart.eigener ||
    Terminart.sonderkuendigungZaehler ||
    Terminart.preisgarantie ||
    Terminart.einwendungsfrist ||
    Terminart.abrechnungszugang ||
    Terminart.endeZinsbindung => text,
    _ => '–',
  };
}

/// Ein Termin oder eine Frist, bevor die Liste gefiltert und sortiert wird.
class Termineintrag {
  const Termineintrag({
    required this.quelle,
    required this.datum,
    required this.bezeichnung,
    this._bereich,
    this.eigenerTerminId,
    this.art,
    this.kennung,
    this.anlasstag,
    this.toleranzTage = 0,
    this.steuerjahr,
    this.hinweis,
    this.zusatz,
    this.nachDemHaken,
    this.abrechnungId,
    this.wohnungId,
  });

  // Die Nummern der Quellen sind freiwillig, damit Aufrufe ohne sie weiter
  // übersetzen; ein Eintrag ohne Nummer hat dann die Kennung ''.

  /// Kündigungsfrist eines Vertrags; gekündigte Verträge haben keine mehr.
  /// Anlass ist das kündbare Ende, nicht „Kündigen bis“: Rückt die Frist bei
  /// einer Verlängerung weiter, ist es eine neue.
  const Termineintrag.kuendigungsfrist({
    required String vertrag,
    required bool aktiv,
    required DateTime? kuendigenBis,
    int? vertragId,
    DateTime? kuendbaresEnde,
  }) : this(
          quelle: Terminquelle.vertraege,
          datum: aktiv ? kuendigenBis : null,
          bezeichnung: 'Kündigungsfrist: $vertrag',
          art: Terminart.kuendigungsfrist,
          kennung: vertragId == null ? null : '$vertragId',
          anlasstag: kuendbaresEnde,
        );

  /// Letzter Tag eines Vertrags mit Enddatum, siehe [vertragsendetag].
  const Termineintrag.vertragsende({
    required String vertrag,
    required DateTime? datum,
    int? vertragId,
  }) : this(
          quelle: Terminquelle.vertraege,
          datum: datum,
          bezeichnung: 'Vertrag endet: $vertrag',
          art: Terminart.vertragsende,
          kennung: vertragId == null ? null : '$vertragId',
          anlasstag: datum,
        );

  /// Erinnerung an das Sonderkündigungsrecht vor einer Erhöhung durch den
  /// Anbieter, siehe [sonderkuendigungstag]. Anlass ist der Tag, ab dem die
  /// Erhöhung gilt – das Datum des Termins wandert, die Erhöhung bleibt.
  const Termineintrag.sonderkuendigungVertrag({
    required String vertrag,
    required DateTime? datum,
    int? vertragId,
    DateTime? erhoehungAb,
  }) : this(
          quelle: Terminquelle.vertraege,
          datum: datum,
          bezeichnung: 'Sonderkündigung prüfen: $vertrag',
          art: Terminart.sonderkuendigungVertrag,
          kennung: vertragId == null ? null : '$vertragId',
          anlasstag: erhoehungAb,
        );

  /// Voraussichtlich letzte Rate eines Kredits, solange er läuft.
  const Termineintrag.letzteRate({
    required String kredit,
    required bool laeuft,
    required DateTime? voraussichtlichesEnde,
    int? kreditId,
  }) : this(
          quelle: Terminquelle.kredite,
          datum: laeuft ? voraussichtlichesEnde : null,
          bezeichnung: 'Letzte Rate: $kredit',
          art: Terminart.letzteRate,
          kennung: kreditId == null ? null : '$kreditId',
        );

  /// Fälligkeit eines einmaligen Postens, der im Jahresplan berücksichtigt wird.
  const Termineintrag.abrechnung({
    required String name,
    required bool beruecksichtigen,
    required DateTime? faelligAm,
    int? abrechnungId,
  }) : this(
          quelle: Terminquelle.abrechnungen,
          datum: beruecksichtigen ? faelligAm : null,
          bezeichnung: 'Abrechnung: $name',
          art: Terminart.abrechnung,
          kennung: abrechnungId == null ? null : '$abrechnungId',
          anlasstag: faelligAm,
        );

  /// Nächste Ablesung eines Zählers: letzte Ablesung plus Ableseintervall.
  const Termineintrag.zaehlerablesung({
    required String zaehler,
    required DateTime? naechste,
    int? zaehlerId,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: naechste,
          bezeichnung: 'Zählerablesung: $zaehler',
          art: Terminart.zaehlerablesung,
          kennung: zaehlerId == null ? null : '$zaehlerId',
        );

  /// Nächste Bestandsablesung eines Vorrats.
  const Termineintrag.bestandsablesung({
    required String vorrat,
    required DateTime? naechste,
    int? zaehlerId,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: naechste,
          bezeichnung: 'Bestand ablesen: $vorrat',
          art: Terminart.bestandsablesung,
          kennung: zaehlerId == null ? null : '$zaehlerId',
        );

  /// Am Tag eines Preiswechsels fehlt noch die Ablesung – mit ihr wird der
  /// Verbrauch genau statt nach Tagen aufgeteilt.
  const Termineintrag.ablesungZumPreiswechsel({
    required String zaehler,
    required DateTime datum,
    int? zaehlerId,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Zählerstand zum Preiswechsel ablesen: $zaehler',
          art: Terminart.ablesungZumPreiswechsel,
          kennung: zaehlerId == null ? null : '$zaehlerId',
          anlasstag: datum,
        );

  /// Letzter Tag vor einer Preiserhöhung: Bis dahin lässt sich meist
  /// außerordentlich kündigen.
  const Termineintrag.sonderkuendigung({
    required String zaehler,
    required DateTime datum,
    int? zaehlerId,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Sonderkündigung wegen Preiserhöhung prüfen: $zaehler',
          art: Terminart.sonderkuendigungZaehler,
          kennung: zaehlerId == null ? null : '$zaehlerId',
          anlasstag: datum,
        );

  /// Ende der Preisgarantie des laufenden Tarifs.
  const Termineintrag.preisgarantie({
    required String zaehler,
    required DateTime datum,
    int? zaehlerId,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Preisgarantie endet: $zaehler',
          art: Terminart.preisgarantie,
          kennung: zaehlerId == null ? null : '$zaehlerId',
          anlasstag: datum,
        );

  /// Der Bestand eines Vorrats fällt voraussichtlich unter den Meldebestand.
  const Termineintrag.nachbestellen({
    required String vorrat,
    required DateTime? datum,
    int? zaehlerId,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Nachbestellen: $vorrat',
          art: Terminart.nachbestellen,
          kennung: zaehlerId == null ? null : '$zaehlerId',
        );

  /// Ein Vorrat ohne Meldebestand ist voraussichtlich aufgebraucht.
  const Termineintrag.vorratAufgebraucht({
    required String vorrat,
    required DateTime? datum,
    int? zaehlerId,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Vorrat voraussichtlich aufgebraucht: $vorrat',
          art: Terminart.vorratAufgebraucht,
          kennung: zaehlerId == null ? null : '$zaehlerId',
        );

  /// Letzter Tag des Abrechnungsjahres eines Zählers: An ihm gehört der Zähler
  /// abgelesen.
  const Termineintrag.abrechnungsjahrEndet({
    required String zaehler,
    required DateTime ende,
    required int zaehlerId,
    String? zusatz,
    String? hinweis,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: ende,
          bezeichnung: 'Abrechnungsjahr endet: $zaehler',
          art: Terminart.abrechnungsjahrEndet,
          kennung: '$zaehlerId',
          anlasstag: ende,
          zusatz: zusatz,
          hinweis: hinweis,
        );

  /// Bis wann die Rechnung zu einem vergangenen Abrechnungsjahr kommt, solange
  /// sie nicht festgehalten ist. Anlass ist das [ende] dieses Jahres.
  const Termineintrag.jahresrechnungErwartet({
    required String zaehler,
    required DateTime erwartetBis,
    required DateTime ende,
    required int zaehlerId,
    String? zusatz,
    String? hinweis,
  }) : this(
          quelle: Terminquelle.zaehler,
          datum: erwartetBis,
          bezeichnung: 'Jahresrechnung erwartet: $zaehler',
          art: Terminart.jahresrechnungErwartet,
          kennung: '$zaehlerId',
          anlasstag: ende,
          zusatz: zusatz,
          hinweis: hinweis,
        );

  /// Ende der Frist für Einwendungen gegen eine Nebenkostenabrechnung. Die erste
  /// Abrechnung trägt keine Kennung: So sind vorhandene Haken gespeichert.
  const Termineintrag.einwendungsfrist(
    DateTime? einwendungenBis, {
    String bezeichnung = 'Einwendungsfrist Nebenkostenabrechnung',
    int abrechnungId = 1,
    int? wohnungId,
    String? zusatz,
    String? hinweis,
    int toleranzTage = 0,
  }) : this(
          quelle: Terminquelle.nebenkosten,
          datum: einwendungenBis,
          bezeichnung: bezeichnung,
          art: Terminart.einwendungsfrist,
          kennung: abrechnungId == 1 ? null : '$abrechnungId',
          anlasstag: einwendungenBis,
          toleranzTage: toleranzTage,
          abrechnungId: abrechnungId,
          wohnungId: wohnungId,
          zusatz: zusatz,
          hinweis: hinweis,
        );

  /// Bis wann eine Nebenkostenabrechnung zugehen muss. Der Termin bleibt
  /// überfällig stehen, bis sie eingetragen oder er abgehakt ist. Ohne
  /// [abrechnungId] ist der Zeitraum nur erwartet.
  const Termineintrag.abrechnungszugang({
    required String bezeichnung,
    required DateTime frist,
    required String kennung,
    int? wohnungId,
    int? abrechnungId,
    String? zusatz,
    String? hinweis,
    String? nachDemHaken,
    int toleranzTage = 0,
  }) : this(
          quelle: Terminquelle.nebenkosten,
          datum: frist,
          bezeichnung: bezeichnung,
          art: Terminart.abrechnungszugang,
          kennung: kennung,
          anlasstag: frist,
          toleranzTage: toleranzTage,
          abrechnungId: abrechnungId,
          wohnungId: wohnungId,
          zusatz: zusatz,
          hinweis: hinweis,
          nachDemHaken: nachDemHaken,
        );

  /// Klagetag zu einer beschlossenen Hausgeldabrechnung. Anlass ist der
  /// Beschluss, nicht der verschobene Tag der Klage.
  const Termineintrag.beschlussPruefen({
    required String bezeichnung,
    required DateTime klageBis,
    required DateTime beschlussAm,
    required int abrechnungId,
    int? wohnungId,
    String? zusatz,
    String? hinweis,
  }) : this(
          quelle: Terminquelle.nebenkosten,
          datum: klageBis,
          bezeichnung: bezeichnung,
          art: Terminart.beschlussPruefen,
          kennung: '$abrechnungId',
          anlasstag: beschlussAm,
          abrechnungId: abrechnungId,
          wohnungId: wohnungId,
          zusatz: zusatz,
          hinweis: hinweis,
        );

  /// Ende der Zinsbindung, solange die Baufinanzierung berücksichtigt wird.
  const Termineintrag.endeZinsbindung({required bool aktiv, required DateTime? ende})
      : this(
          quelle: Terminquelle.baufinanzierung,
          datum: aktiv ? ende : null,
          bezeichnung: 'Ende Zinsbindung Baufinanzierung',
          art: Terminart.endeZinsbindung,
          anlasstag: ende,
        );

  /// Erinnerung, drei Jahre vor dem Ende der Zinsbindung Anschlussangebote
  /// zu vergleichen. Anlass ist das Ende der Zinsbindung, nicht der Tag des
  /// Vergleichs – beides hängt an derselben Zinsbindung.
  const Termineintrag.forwardDarlehen({
    required bool aktiv,
    required DateTime? vergleichAb,
    DateTime? endeZinsbindung,
  }) : this(
          quelle: Terminquelle.baufinanzierung,
          datum: aktiv ? vergleichAb : null,
          bezeichnung: 'Forward-Darlehen vergleichen',
          art: Terminart.forwardDarlehen,
          anlasstag: endeZinsbindung,
        );

  /// Abgabefrist einer Steuererklärung. [name] steht nur bei zwei Erklärungen
  /// dabei, [zusatz] nennt in Klammern, ob abgegeben werden muss. Erkannt wird
  /// der Termin allein an der [kennung], damit ein Wechsel zwischen Pflicht und
  /// freiwillig den Haken nicht verliert.
  const Termineintrag.steuererklaerung({
    required int steuerjahr,
    required String kennung,
    String? name,
    required DateTime? frist,
    required String zusatz,
  }) : this(
          quelle: Terminquelle.steuer,
          datum: frist,
          bezeichnung: 'Steuererklärung $steuerjahr'
              '${name == null ? '' : ' – $name'} ($zusatz)',
          art: Terminart.steuererklaerung,
          kennung: kennung,
        );

  /// Ende der Einspruchsfrist: Bis dahin will ein Steuerbescheid geprüft sein.
  /// Ohne [tag] gibt es keinen Termin mehr. Anlass ist das Datum des Bescheids:
  /// Ein Bescheid mit neuem Datum ist neu zu prüfen, auch wenn der alte abgehakt ist.
  const Termineintrag.bescheidPruefen({
    required int steuerjahr,
    required String kennung,
    String? name,
    required DateTime bescheidVom,
    required DateTime? tag,
  }) : this(
          quelle: Terminquelle.steuer,
          datum: tag,
          bezeichnung: 'Steuerbescheid $steuerjahr prüfen'
              '${name == null ? '' : ' – $name'}',
          art: Terminart.bescheidPruefen,
          kennung: kennung,
          anlasstag: bescheidVom,
        );

  /// Zahltag einer Nachzahlung laut Steuerbescheid. Der [betrag] steht ohne
  /// Minus da, gleich mit welchem Vorzeichen er kommt.
  Termineintrag.steuernachzahlung({
    required int steuerjahr,
    required String kennung,
    String? name,
    required DateTime bescheidVom,
    required DateTime zahltag,
    required double betrag,
  }) : this(
          quelle: Terminquelle.steuer,
          datum: zahltag,
          bezeichnung: 'Steuernachzahlung $steuerjahr'
              '${name == null ? '' : ' – $name'} (${euro(betrag.abs())})',
          art: Terminart.steuernachzahlung,
          kennung: kennung,
          anlasstag: bescheidVom,
        );

  /// Zahltag einer offenen Vorauszahlung ans Finanzamt. Die [bezeichnung]
  /// kommt fertig herein, damit Termin und Verlauf denselben Text zeigen. Das
  /// [steuerjahr] steht eigens dabei: Die Kennung ist die Nummer der Rate, und
  /// eine Nummer wie 2027 läse sich sonst als Jahr.
  const Termineintrag.steuervorauszahlung({
    required int vorauszahlungId,
    required int steuerjahr,
    required String bezeichnung,
    required DateTime? tag,
  }) : this(
          quelle: Terminquelle.steuer,
          datum: tag,
          bezeichnung: bezeichnung,
          art: Terminart.steuervorauszahlung,
          kennung: '$vorauszahlungId',
          steuerjahr: steuerjahr,
        );

  /// Was am Ende einer bewilligten Leistung zu tun ist. Der [tag] wandert von
  /// der Erinnerung zum Ende und weiter; Anlass ist deshalb [bewilligtBis] –
  /// so gilt ein Haken für alle diese Tage und nur für diesen Zeitraum.
  const Termineintrag.weiterantrag({
    required int bewilligungId,
    required String bezeichnung,
    required DateTime? tag,
    required DateTime bewilligtBis,
    String? hinweis,
  }) : this(
          quelle: Terminquelle.zuschuesse,
          datum: tag,
          bezeichnung: bezeichnung,
          art: Terminart.weiterantrag,
          kennung: '$bewilligungId',
          anlasstag: bewilligtBis,
          hinweis: hinweis,
        );

  /// Zieldatum eines Sparziels.
  const Termineintrag.sparziel({
    required String name,
    required DateTime? zieldatum,
    int? sparzielId,
  }) : this(
          quelle: Terminquelle.sparziele,
          datum: zieldatum,
          bezeichnung: 'Sparziel: $name',
          art: Terminart.sparziel,
          kennung: sparzielId == null ? null : '$sparzielId',
        );

  /// Ein selbst eingetragener Termin (tblTermine) – bei einer Wiederholung
  /// eines ihrer Vorkommen, das sein eigenes Datum als Anlass trägt.
  const Termineintrag.eigener({
    required int id,
    required DateTime datum,
    required String termin,
    required String bereich,
  }) : this(
          quelle: Terminquelle.eigene,
          datum: datum,
          bezeichnung: termin,
          bereich: bereich,
          eigenerTerminId: id,
          art: Terminart.eigener,
          kennung: '$id',
          anlasstag: datum,
        );

  /// Nächster Zahltag eines Vertrags, der nicht monatlich zahlt. Innerhalb von
  /// [toleranzTage] Tagen nach dem Zahltag gilt er als dringend, wie beim
  /// Zahlungscheck.
  Termineintrag.beitragFaellig({
    required int vertragId,
    required String vertrag,
    required double betrag,
    required DateTime datum,
    int toleranzTage = 0,
  }) : this(
          quelle: Terminquelle.vertraege,
          datum: datum,
          bezeichnung: 'Beitrag fällig: $vertrag (${euro(betrag)})',
          art: Terminart.beitragFaellig,
          kennung: '$vertragId',
          anlasstag: datum,
          toleranzTage: toleranzTage,
        );

  /// Nächster Zahltag einer Einnahme oder Ausgabe, die nicht monatlich kommt.
  Termineintrag.postenFaellig({
    required bool ausgabe,
    required int postenId,
    required String bezeichnung,
    required double betrag,
    required DateTime datum,
  }) : this(
          quelle: Terminquelle.posten,
          datum: datum,
          bezeichnung: '${ausgabe ? 'Ausgabe' : 'Einnahme'} fällig: '
              '$bezeichnung (${euro(betrag)})',
          art: ausgabe ? Terminart.ausgabeFaellig : Terminart.einnahmeFaellig,
          kennung: '$postenId',
          anlasstag: datum,
        );

  /// Letzter Tag einer Einnahme oder Ausgabe, siehe [vertragsendetag].
  Termineintrag.postenEndet({
    required bool ausgabe,
    required int postenId,
    required String bezeichnung,
    required DateTime datum,
  }) : this(
          quelle: Terminquelle.posten,
          datum: datum,
          bezeichnung: '${ausgabe ? 'Ausgabe' : 'Einnahme'} endet: $bezeichnung',
          art: ausgabe ? Terminart.ausgabeEndet : Terminart.einnahmeEndet,
          kennung: '$postenId',
          anlasstag: datum,
        );

  final Terminquelle quelle;

  /// `null`, wenn es den Termin derzeit nicht gibt.
  final DateTime? datum;
  final String bezeichnung;
  final String? _bereich;

  /// Schlüssel des eigenen Termins; nur diese lassen sich hier ändern.
  final int? eigenerTerminId;

  /// `null` bei Einträgen ohne Art; die lassen sich nie abhaken.
  final Terminart? art;

  /// Nummer der Quelle als Text, bei den Terminen der Steuer das Steuerjahr,
  /// siehe [Terminschluessel].
  final String? kennung;

  /// Tag, an dem ein abgehakter Termin wiedererkannt wird. Er ist ein Datum
  /// statt Text, weil die Konstruktoren const bleiben und dort kein Text aus
  /// einem Datum entstehen kann.
  final DateTime? anlasstag;

  /// Tage nach dem Datum, in denen der Termin noch als dringend gilt statt als
  /// überfällig – bei „Beitrag fällig“ die Toleranz des Zahlungschecks.
  final int toleranzTage;

  /// Das Steuerjahr einer Vorauszahlung, deren Kennung keines nennt; `null`
  /// bei allen anderen Terminen.
  final int? steuerjahr;

  /// Erklärung zum Termin: im Dialog „Termin erledigt“, bei Zählern und
  /// Nebenkosten auch beim Zeigen auf die Zeile; `null`: keine.
  final String? hinweis;

  /// Kleine Zeile unter der Bezeichnung in der Terminliste; `null`: keine.
  final String? zusatz;

  /// Letzter Absatz im Dialog „Termin erledigt“: was nach dem Haken gilt.
  final String? nachDemHaken;

  /// Nummer der Nebenkostenabrechnung, zu der der Termin führt.
  final int? abrechnungId;

  /// Nummer der Wohnung zu dieser Abrechnung oder zum erwarteten Zeitraum.
  final int? wohnungId;

  String get bereich => _bereich ?? quelle.bereich;

  /// Der Anlass als `JJJJ-MM-TT`, siehe [anlassText].
  String? get anlass => anlasstag == null ? null : anlassText(anlasstag!);

  /// Woran ein Haken diesen Termin wiedererkennt; `null` ohne Art.
  Terminschluessel? get schluessel =>
      art == null ? null : (art: art!, kennung: kennung ?? '', anlass: anlass ?? '');
}

/// Wie bald ein Termin ansteht.
enum Dringlichkeit {
  /// Das Datum liegt vor dem Stichtag, bei einer Toleranz um mehr als so
  /// viele Tage.
  ueberfaellig,

  /// Heute oder in höchstens [dringendBisTage] Tagen, oder verstrichen, aber
  /// noch in der Toleranz.
  dringend,

  /// In höchstens [baldBisTage] Tagen.
  bald,

  /// Später.
  geplant,
}

/// Dringlichkeit eines Termins, der in [tage] Tagen ansteht. Mit
/// [toleranzTage] bleibt ein verstrichener Termin so viele Tage dringend; eine
/// negative Toleranz zählt wie keine.
Dringlichkeit dringlichkeitFuer(int tage, {int toleranzTage = 0}) {
  if (tage < 0 && tage >= -math.max(toleranzTage, 0)) return Dringlichkeit.dringend;
  return switch (tage) {
    < 0 => Dringlichkeit.ueberfaellig,
    <= dringendBisTage => Dringlichkeit.dringend,
    <= baldBisTage => Dringlichkeit.bald,
    _ => Dringlichkeit.geplant,
  };
}

/// Ob [datum] in der Vorschau liegt: höchstens [rueckschauTage] Tage vor dem
/// Stichtag und höchstens [horizontMonate] Monate danach.
bool inVorschau(DateTime datum, {required DateTime stichtag, required int horizontMonate}) =>
    !datum.isBefore(plusTage(stichtag, -rueckschauTage)) &&
    !datum.isAfter(edate(stichtag, horizontMonate));

/// Ein Termin der Liste mit seinem Abstand zum Stichtag.
class Termin {
  const Termin({required this.eintrag, required this.datum, required this.tage});

  final Termineintrag eintrag;
  final DateTime datum;

  /// Tage bis zum Termin; negativ, wenn er zurückliegt.
  final int tage;

  Dringlichkeit get dringlichkeit =>
      dringlichkeitFuer(tage, toleranzTage: eintrag.toleranzTage);
}

/// Ob [t] länger zurückliegt, als die Vorschau zeigt. Was ohne Rückschau in der
/// Liste bleibt, vergeht nicht.
bool istVergangen(Termin t) =>
    t.tage < -rueckschauTage && !(t.eintrag.art?.ohneRueckschau ?? false);

/// Alle Termine der Vorschau, nach Datum sortiert.
class Terminliste {
  const Terminliste(this.termine);

  final List<Termin> termine;

  int anzahl(Dringlichkeit d) => termine.where((t) => t.dringlichkeit == d).length;

  /// Überfällig oder in höchstens 30 Tagen fällig – die Kennzahl
  /// `FR_Dringend`, die die Kachel „Dringend“ der Terminliste zeigt.
  int get dringend => anzahl(Dringlichkeit.ueberfaellig) + anzahl(Dringlichkeit.dringend);

  int get bald => anzahl(Dringlichkeit.bald);

  int get geplant => anzahl(Dringlichkeit.geplant);

  /// Der nächste Termin, der noch nicht verstrichen ist.
  Termin? get naechster => termine.where((t) => t.tage >= 0).firstOrNull;
}

/// Tag des Termins „Vertrag endet“: das Enddatum, bis einschließlich dieses
/// Tags. Danach ist nichts mehr zu tun, deshalb verschwindet der Termin schon
/// am Folgetag statt erst nach der üblichen Rückschau. Ebenso für das Ende
/// einer Einnahme oder Ausgabe.
DateTime? vertragsendetag({required DateTime? endetAm, required DateTime stichtag}) {
  if (endetAm == null) return null;
  final ende = nurDatum(endetAm);
  return nurDatum(stichtag).isAfter(ende) ? null : ende;
}

/// Tag des Termins „Sonderkündigung prüfen“ vor einer Erhöhung, die ab
/// [gueltigAb] gilt: erst einen Monat vorher, damit Zeit zum Kündigen bleibt;
/// ist der vorbei, der Vortag des Wirksamwerdens. Ab dann gibt es keinen
/// Termin mehr – er ist nie überfällig.
DateTime? sonderkuendigungstag({required DateTime gueltigAb, required DateTime stichtag}) {
  final ab = nurDatum(gueltigAb);
  final heute = nurDatum(stichtag);
  final monatVorher = edate(ab, -1);
  if (!heute.isAfter(monatVorher)) return monatVorher;
  if (heute.isBefore(ab)) return plusTage(ab, -1);
  return null;
}

/// Sammelt die Termine aller Quellen wie das Blatt „Termine & Fristen“:
/// Einträge ohne Datum und außerhalb der Vorschau entfallen, der Rest ist
/// nach Datum sortiert. Für [Terminart.ohneRueckschau] gilt nur die obere Grenze.
Terminliste berechneTermine({
  required DateTime stichtag,
  required int horizontMonate,
  required Iterable<Termineintrag> eintraege,
}) {
  final termine = <(int, Termin)>[];
  for (final (i, eintrag) in eintraege.indexed) {
    final datum = eintrag.datum;
    if (datum == null) continue;
    final sichtbar = eintrag.art?.ohneRueckschau ?? false
        ? !datum.isAfter(edate(stichtag, horizontMonate))
        : inVorschau(datum, stichtag: stichtag, horizontMonate: horizontMonate);
    if (!sichtbar) continue;
    termine.add((i, Termin(eintrag: eintrag, datum: datum, tage: tageZwischen(stichtag, datum))));
  }
  // Wie SORTBY in Excel: bei gleichem Datum bleibt die Reihenfolge der Quellen.
  termine.sort((a, b) {
    final nachDatum = a.$2.datum.compareTo(b.$2.datum);
    if (nachDatum != 0) return nachDatum;
    final nachQuelle = a.$2.eintrag.quelle.index.compareTo(b.$2.eintrag.quelle.index);
    return nachQuelle != 0 ? nachQuelle : a.$1.compareTo(b.$1);
  });
  return Terminliste([for (final (_, termin) in termine) termin]);
}

/// Die Liste ohne die Termine, deren Schlüssel abgehakt ist; die Reihenfolge
/// bleibt. Einträge ohne Art sind nie erledigt.
///
/// Eine Kündigungsfrist bleibt hier stehen: Ob sie erledigt ist, sagt allein
/// „Frist geprüft“ am Vertrag, und dann steht sie gar nicht erst in der Liste.
/// Ein Haken für ein früheres Ende darf eine Frist, die am Vertrag wieder
/// offen ist, nicht verbergen.
Terminliste ohneErledigte(Terminliste liste, Set<Terminschluessel> erledigt) =>
    Terminliste([
      for (final t in liste.termine)
        if (t.eintrag.art == Terminart.kuendigungsfrist ||
            !erledigt.contains(t.eintrag.schluessel))
          t,
    ]);

/// Je Reihe eines eigenen Termins das Überfällige und das nächste Vorkommen:
/// alle Vorkommen vor dem Stichtag und das erste ab dem Stichtag. Spätere
/// Vorkommen würden die Liste füllen, ohne dass jetzt etwas zu tun wäre. Alle
/// anderen Termine bleiben – ein Zähler kann mehrere Preiswechsel haben, die
/// alle zählen.
Terminliste naechsteJeReihe(Terminliste liste) {
  final gezeigt = <int>{};
  bool bleibt(Termin t) {
    final id = t.eintrag.eigenerTerminId;
    return id == null || t.tage < 0 || gezeigt.add(id);
  }

  return Terminliste([for (final t in liste.termine) if (bleibt(t)) t]);
}
