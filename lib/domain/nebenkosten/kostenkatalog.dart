import '../../core/excel/datum.dart';
import '../konten/kontostand.dart' show centVon, istGueltigerBetrag;
import 'nebenkostenbegriffe.dart';

/// Die Kostenarten zur Auswahl, geordnet nach der Betriebskostenverordnung;
/// dahinter zwei, die dort nicht stehen. § 35a und Heizkosten sind Vorgaben für
/// neue Positionen.
enum Katalogwert {
  nr1('nr1', 'Grundsteuer und andere öffentliche Lasten', '§ 2 Nr. 1'),
  nr2('nr2', 'Wasser', '§ 2 Nr. 2'),
  nr3('nr3', 'Entwässerung', '§ 2 Nr. 3'),
  nr2Und3('nr2_3', 'Wasser und Entwässerung zusammen', '§ 2 Nr. 2/3'),
  nr4('nr4', 'Heizung', '§ 2 Nr. 4', heizkosten: true),
  nr4Wartung('nr4_wartung', 'Wartung der Heizung', '§ 2 Nr. 4',
      art35a: Paragraf35a.handwerker, heizkosten: true),
  nr4Ablesung('nr4_ablesung', 'Ablesedienst und Heizkostenabrechnung', '§ 2 Nr. 4',
      heizkosten: true),
  nr5('nr5', 'Warmwasser', '§ 2 Nr. 5', heizkosten: true),
  nr6('nr6', 'Heizung und Warmwasser verbunden', '§ 2 Nr. 6', heizkosten: true),
  nr7('nr7', 'Aufzug', '§ 2 Nr. 7', zusatz: 'Wartung kann zählen, der Notruf nicht'),
  nr8('nr8', 'Straßenreinigung und Müllbeseitigung', '§ 2 Nr. 8'),
  nr9('nr9', 'Gebäudereinigung', '§ 2 Nr. 9', art35a: Paragraf35a.haushaltsnah),
  nr9Ungeziefer('nr9_ungeziefer', 'Ungezieferbekämpfung', '§ 2 Nr. 9'),
  nr10('nr10', 'Gartenpflege', '§ 2 Nr. 10', art35a: Paragraf35a.haushaltsnah),
  nr11('nr11', 'Beleuchtung', '§ 2 Nr. 11'),
  nr12('nr12', 'Schornsteinreinigung', '§ 2 Nr. 12', art35a: Paragraf35a.handwerker),
  nr13('nr13', 'Sach- und Haftpflichtversicherung', '§ 2 Nr. 13'),
  nr14('nr14', 'Hauswart', '§ 2 Nr. 14', art35a: Paragraf35a.haushaltsnah),
  nr15('nr15', 'Antenne, Breitband, Glasfaser', '§ 2 Nr. 15'),
  kabelGrundgebuehr('kabel_grundgebuehr', 'Grundgebühr Kabelanschluss', ''),
  glasfaser('glasfaser', 'Glasfaser-Bereitstellungsentgelt', '§ 2 Nr. 15'),
  nr16('nr16', 'Wäschepflege', '§ 2 Nr. 16'),
  nr17('nr17', 'Sonstige Betriebskosten', '§ 2 Nr. 17'),
  verwaltung('verwaltung', 'Verwaltung', ''),
  instandhaltung('instandhaltung', 'Instandhaltung', '', art35a: Paragraf35a.handwerker);

  const Katalogwert(
    this.wert,
    this.bezeichnung,
    this.fundstelle, {
    this.art35a = Paragraf35a.keine,
    this.heizkosten = false,
    this.zusatz,
  });

  /// So steht es in der Datenbank.
  final String wert;
  final String bezeichnung;

  /// Fundstelle in der Betriebskostenverordnung; leer, wenn es keine gibt.
  final String fundstelle;
  final Paragraf35a art35a;
  final bool heizkosten;

  /// Ein Satz an der Auswahl.
  final String? zusatz;

  /// Ob die Position einen eigenen, genauen Namen braucht.
  bool get brauchtBezeichnung => this == nr17;

  /// Leeres und Unbekanntes ist `null`.
  static Katalogwert? von(String? wert) => values.where((k) => k.wert == wert).firstOrNull;
}

/// Womit eine neue Position beginnt.
typedef Kostenvorgabe = ({
  String fundstelle,
  Paragraf35a art35a,

  /// Immer 0: Den Anteil der Arbeitskosten nennt nur die Abrechnung.
  double anteil35a,
  bool heizkosten,
  bool mitzaehlen,
});

/// Die Vorgaben zu [wert]. Ob die Kabelgrundgebühr mitzählt, hängt am Beginn
/// des Zeitraums; ohne Beginn zählt sie nicht.
Kostenvorgabe kostenvorgabe(
  Katalogwert wert, {
  required Wohnform nutzung,
  required DateTime? zeitraumVon,
}) =>
    (
      fundstelle: wert.fundstelle,
      art35a: wert.art35a,
      anteil35a: 0,
      heizkosten: wert.heizkosten,
      mitzaehlen: nutzung.istEigentum ||
          switch (wert) {
            Katalogwert.verwaltung || Katalogwert.instandhaltung => false,
            Katalogwert.kabelGrundgebuehr =>
              zeitraumVon != null && nurDatum(zeitraumVon).isBefore(kabelStichtag),
            _ => true,
          },
    );

/// Der Katalogwert einer üblichen Kostenart; `null`, wenn der Name keine ist.
Katalogwert? katalogwertZuName(String kostenart) => switch (kostenart) {
      'Grundsteuer' => Katalogwert.nr1,
      'Wasser & Abwasser' => Katalogwert.nr2Und3,
      'Niederschlagswasser' => Katalogwert.nr3,
      'Müllbeseitigung' || 'Straßenreinigung' => Katalogwert.nr8,
      'Hausreinigung' => Katalogwert.nr9,
      'Gartenpflege' => Katalogwert.nr10,
      'Allgemeinstrom' => Katalogwert.nr11,
      'Schornsteinfeger' => Katalogwert.nr12,
      'Gebäudeversicherung' => Katalogwert.nr13,
      'Hauswart' => Katalogwert.nr14,
      'Kabel-TV (Sammelvertrag)' => Katalogwert.kabelGrundgebuehr,
      'Verwaltungskosten' => Katalogwert.verwaltung,
      'Heizkosten (Heizkostenabrechnung)' => Katalogwert.nr4,
      'Warmwasser' => Katalogwert.nr5,
      'Wartung Heizung & Messdienst' => Katalogwert.nr4Wartung,
      _ => null,
    };

/// Der Schlüssel, mit dem eine neue Position beginnt: der übliche der
/// Kostenart; in der Eigentumswohnung die Miteigentumsanteile, außer bei
/// Kosten nach Verbrauch.
Umlageschluessel vorgabeschluessel(Wohnform nutzung, [Umlageschluessel? ueblich]) =>
    nutzung == Wohnform.eigentumswohnung && ueblich != Umlageschluessel.direkt
        ? Umlageschluessel.miteigentumsanteile
        : ueblich ?? Umlageschluessel.wohnflaeche;

/// Ab diesem Tag stehen Grundgebühren für den Kabelanschluss nicht mehr im
/// Katalog.
final kabelStichtag = datum(2024, 7, 1);

/// Euro im Jahr, über denen am Glasfaserentgelt ein Hinweis steht.
const glasfaserJahresgrenze = 60.0;

enum Kataloghinweis { nichtImKatalog, kabel, glasfaser }

/// Der Hinweis zu einer Position der gemieteten Wohnung.
Kataloghinweis? kataloghinweis(
  Katalogwert? wert, {
  required Wohnform nutzung,
  required DateTime? bis,
  required double anteil,
}) {
  if (nutzung != Wohnform.miete) return null;
  return switch (wert) {
    Katalogwert.verwaltung || Katalogwert.instandhaltung => Kataloghinweis.nichtImKatalog,
    Katalogwert.kabelGrundgebuehr when bis != null && !nurDatum(bis).isBefore(kabelStichtag) =>
      Kataloghinweis.kabel,
    Katalogwert.glasfaser
        when istGueltigerBetrag(anteil) && centVon(anteil) > centVon(glasfaserJahresgrenze) =>
      Kataloghinweis.glasfaser,
    _ => null,
  };
}
