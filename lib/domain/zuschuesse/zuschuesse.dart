import 'dart:math' as math;

import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../konten/kontostand.dart' show unterschiedAufCent;
import '../parameter/parametersatz.dart';
import '../rente/rentenplanung.dart';
import '../steuer/steuerbelege.dart';
import '../steuer/steuerschaetzung.dart';
import 'bewilligung.dart';
import 'wohngeld.dart';
import 'wohngeldregeln.dart';

/// Kategorie der Einnahmen, unter der Kindergeld steht.
const kategorieKindergeld = 'Kindergeld & Zuschüsse';

/// Das Wort, an dem die App in dieser Kategorie das Kindergeld erkennt.
const wortKindergeld = 'kindergeld';

/// Ob eine Einnahme Kindergeld ist: Die Kategorie allein genügt nicht, weil dort
/// auch Wohngeld und andere Leistungen stehen. Groß- und Kleinschreibung zählt
/// nicht.
bool istKindergeld(String kategorie, String bezeichnung) =>
    kategorie == kategorieKindergeld && bezeichnung.toLowerCase().contains(wortKindergeld);

/// Kategorien der Einnahmen, die als Nettoeinkommen der Eltern zählen (Zuschüsse!C82).
const kategorienNettoeinkommen = {'Gehalt', 'Nebeneinkommen', 'Rente', 'Kapitalerträge'};

/// Steuerkategorie der Belege, an der das Blatt einen Riester-Vertrag erkennt.
const kategorieRiester = 'Riester-Beiträge';

/// Planjahr, ab dem für einen neuen Vertrag die neue Förderung gilt; dazu ihre
/// Höchstbeträge im Jahr je Person und je Kind (§ 84, § 85 EStG ab 2027). Ein
/// Vertrag von vor 2027 behält die bisherigen Zulagen.
const riesterNeuAb = 2027;
const riesterNeuGrundzulage = 540.0;
const riesterNeuKinderzulage = 300.0;

/// Status der Personen, die für Riester-Zulage und Sparzulage zählen.
const statusArbeitnehmer = 'Arbeitnehmer';

/// Verwendung der Kredite, die nicht zum Kapitaldienst des Eigenheims gehören.
const verwendungKonsum = 'Konsum';

/// Erhöhung des Entlastungsbetrags für Alleinerziehende je weiterem Kind (§ 24b EStG).
const _entlastungJeWeiteresKind = 240.0;

/// Höchstens geförderter Betrag im Jahr für Fonds (§ 13 des 5. VermBG); der
/// Parameter P_VLMax gilt fürs Bausparen.
const _vlFondsMax = 400.0;

/// Eingaben des Blatts Zuschüsse: Haushalt, Wohnung und das Szenario.
class Zuschusseingaben {
  const Zuschusseingaben({
    this.mietenstufe = 'I',
    this.erwachsene = 2,
    this.bruttokaltmiete = 0,
    this.heizkosten = 0,
    this.alleinerziehend = false,
    this.schwerbehinderte = 0,
    this.unterhalt = 0,
    this.freibetragGrundrente = 0,
    this.wohnform = wohnformMiete,
    this.wohnflaeche = 0,
    this.zinsen = 0,
    this.tilgung = 0,
    this.grundsteuer = 0,
    this.verwaltungskosten = 0,
    this.kalteNebenkosten = 0,
    this.sonstigeEinkuenfte1 = 0,
    this.sonstigeEinkuenfte2 = 0,
    this.szenarioMitglieder = 2,
    this.szenarioWohnform = wohnformMiete,
    this.szenarioEinkommen,
  });

  /// Mietenstufe des Wohnorts, `I` bis `VII`.
  final String mietenstufe;
  final int erwachsene;

  /// Bruttokaltmiete pro Monat – nur für Mieter.
  final double bruttokaltmiete;

  /// Heiz- und Warmwasserkosten pro Monat; zählen nur für die Bedarfsprüfungen.
  final double heizkosten;
  final bool alleinerziehend;

  /// Schwerbehinderte Haushaltsmitglieder mit Freibetrag (§ 17 Nr. 1 WoGG). Bis
  /// 2026: GdB 100, oder schwerbehindert und zugleich pflegebedürftig mit
  /// häuslicher, teilstationärer oder Kurzzeitpflege. Ab 2027: GdB 100 oder
  /// mindestens Pflegegrad 3.
  final int schwerbehinderte;

  /// Gezahlter Unterhalt pro Jahr an Personen außerhalb des Haushalts.
  final double unterhalt;

  /// Freibetrag für Grundrentenzeiten pro Jahr (§ 17a WoGG).
  final double freibetragGrundrente;

  /// „Miete“ oder „Eigenheim“.
  final String wohnform;

  /// Wohnfläche des selbst genutzten Eigenheims in m².
  final double wohnflaeche;

  /// Zinsen und Tilgung der Baufinanzierung pro Monat – von Hand; sie gelten
  /// nur, solange kein laufender Kredit für das Eigenheim erfasst ist.
  final double zinsen;
  final double tilgung;

  /// Grundsteuer pro Jahr.
  final double grundsteuer;

  /// Verwaltungskosten an Dritte pro Monat.
  final double verwaltungskosten;

  /// Kalte Nebenkosten des Eigenheims pro Monat; zählen nur für die Bedarfsprüfungen.
  final double kalteNebenkosten;

  /// Sonstige Einkünfte je Person pro Jahr (erhaltener Unterhalt, Elterngeld …).
  final double sonstigeEinkuenfte1;
  final double sonstigeEinkuenfte2;

  /// Szenario: Haushaltsgröße und Wohnsituation nach eigenen Annahmen.
  final int szenarioMitglieder;
  final String szenarioWohnform;

  /// Szenario: monatliches Gesamteinkommen; `null` rechnet es aus den Renten.
  final double? szenarioEinkommen;
}

/// Was Steuerschätzung und Rentenangaben über das Einkommen einer Person
/// im Jahr wissen.
class Einkommensangaben {
  const Einkommensangaben({
    this.bruttolohn = 0,
    this.aktivrente = 0,
    this.werbungskosten = 0,
    this.renten = 0,
    this.zahltLohnsteuer = false,
    this.zahltRentenversicherung = false,
  });

  /// Aus dem Ergebnis der Steuerschätzung für eine Person.
  factory Einkommensangaben.aus(Personenergebnis person) => Einkommensangaben(
        bruttolohn: person.angaben.bruttolohn,
        aktivrente: person.aktivrente,
        werbungskosten: person.werbungskostenAngesetzt,
        renten: person.gesetzlicheRente + person.betriebsrente + person.privateRente,
        zahltLohnsteuer: person.angaben.lohnsteuer > 0,
        zahltRentenversicherung: person.angaben.rvArbeitnehmer > 0,
      );

  /// Bruttoarbeitslohn einschließlich der steuerfreien Aktivrente.
  final double bruttolohn;

  /// Der steuerfreie Teil des Bruttolohns.
  final double aktivrente;

  double get steuerpflichtigerLohn => math.max(0.0, bruttolohn - aktivrente);

  /// In der Steuerschätzung angesetzte Werbungskosten: mindestens der
  /// Arbeitnehmer-Pauschbetrag. Das Wohngeld rechnet damit nur bis 2026.
  final double werbungskosten;

  /// Gesetzliche, Betriebs- und private Rente brutto für die Rentenmonate des Jahres.
  final double renten;
  final bool zahltLohnsteuer;
  final bool zahltRentenversicherung;
}

/// Zinsen und Tilgung der nächsten Rate aller laufenden Kredite für das Eigenheim.
typedef Kapitaldienst = ({double zinsen, double tilgung});

/// Eine Steuererklärung, soweit die Zuschüsse sie brauchen: ihr zu versteuerndes
/// Einkommen, die Personen darin und wie viele davon den Status „Arbeitnehmer“
/// haben.
typedef Einkommensgruppe = ({double zuVersteuerndesEinkommen, int koepfe, int arbeitnehmer});

/// Was die anderen Module zur Prüfung beitragen.
class Zuschussgrundlagen {
  const Zuschussgrundlagen({
    required this.kinder,
    required this.person1,
    required this.person2,
    required this.erklaerungen,
    required this.kindergeldErfasst,
    required this.riesterjahre,
    required this.nettoeinkommen,
    required this.kapitaldienst,
    required this.rentenBrutto,
    required this.rentenNetto,
  });

  /// Aus Steuerschätzung und Rentenplanung; den Rest liefern Personen,
  /// Einnahmen, Belege und Kredite. [personenstatus] nennt den Status von
  /// Person 1 und Person 2, [riesterjahre] die Steuerjahre der Belege über
  /// Riester-Beiträge.
  factory Zuschussgrundlagen.aus({
    required Steuerschaetzung steuer,
    required Rentenplanung rente,
    required (String, String) personenstatus,
    required Iterable<({String kategorie, String bezeichnung, double monatlich})> einnahmen,
    required Set<int> riesterjahre,
    required Iterable<({String verwendung, bool laeuft, double zinsen, double tilgung})> kredite,
  }) {
    final baukredite = kredite.where((k) => k.laeuft && k.verwendung != verwendungKonsum).toList();
    bool istArbeitnehmer(Belegperson person) =>
        (person == Belegperson.person1 ? personenstatus.$1 : personenstatus.$2) ==
        statusArbeitnehmer;
    return Zuschussgrundlagen(
      kinder: steuer.haushalt.kinder,
      person1: Einkommensangaben.aus(steuer.person1),
      person2: Einkommensangaben.aus(steuer.person2),
      // Auch eine Erklärung, die in der Schätzung nicht zählt: Wer keine
      // Einkünfte hat, liegt unter jeder Einkommensgrenze.
      erklaerungen: [
        for (final e in steuer.erklaerungen)
          (
            zuVersteuerndesEinkommen: e.zuVersteuerndesEinkommen,
            koepfe: e.koepfe,
            arbeitnehmer:
                e.form.rechnendeFuer(e.schluessel.person).where(istArbeitnehmer).length,
          ),
      ],
      kindergeldErfasst: einnahmen.any((e) => istKindergeld(e.kategorie, e.bezeichnung)),
      riesterjahre: riesterjahre,
      nettoeinkommen: einnahmen
          .where((e) => kategorienNettoeinkommen.contains(e.kategorie))
          .fold(0, (summe, e) => summe + e.monatlich),
      kapitaldienst: baukredite.isEmpty
          ? null
          : (
              zinsen: baukredite.fold(0, (summe, k) => summe + k.zinsen),
              tilgung: baukredite.fold(0, (summe, k) => summe + k.tilgung),
            ),
      rentenBrutto: rente.summe((p) => p.renteBrutto),
      rentenNetto: rente.renteNetto,
    );
  }

  /// Kinder mit Kindergeld.
  final int kinder;
  final Einkommensangaben person1;
  final Einkommensangaben person2;

  /// Die Steuererklärungen des Jahres: eine, oder je eine für beide Personen.
  final List<Einkommensgruppe> erklaerungen;

  /// Personen mit dem Status „Arbeitnehmer“ in allen Erklärungen.
  int get arbeitnehmer => erklaerungen.fold(0, (summe, e) => summe + e.arbeitnehmer);

  /// Ob unter den Einnahmen Kindergeld erfasst ist.
  final bool kindergeldErfasst;

  /// Die Steuerjahre, zu denen es einen Beleg über Riester-Beiträge gibt.
  final Set<int> riesterjahre;

  /// Nettoeinkommen der Eltern pro Monat laut Einnahmen, ohne Kindergeld.
  final double nettoeinkommen;

  /// Kapitaldienst aus den Krediten; `null`, solange kein Kredit für das
  /// Eigenheim läuft – dann gelten die Werte von Hand.
  final Kapitaldienst? kapitaldienst;

  /// Renten des Haushalts pro Monat, brutto und netto vor Steuern, laut Rentenplanung.
  final double rentenBrutto;
  final double rentenNetto;
}

/// Einkommen einer Person nach §§ 14–16 WoGG, pro Jahr
/// (Blatt Zuschüsse, Abschnitt 2 – eine Spalte).
class Wohngeldeinkommen {
  const Wohngeldeinkommen._(
    this.angaben,
    this.sonstige,
    this._regeln,
    this._pauschbetragRente,
    this._abzug,
  );

  final Einkommensangaben angaben;

  /// Sonstige Einkünfte im Jahr.
  final double sonstige;
  final Wohngeldregeln _regeln;
  final double _pauschbetragRente;
  final double _abzug;

  double get bruttolohn => angaben.bruttolohn;

  /// Werbungskosten zum Arbeitslohn; ohne Lohn keine. Ab 2027 höchstens der
  /// geltende Pauschbetrag – er kann von dem abweichen, mit dem die
  /// Steuerschätzung rechnet, solange deren Wert noch nicht beschlossen ist.
  double get werbungskosten => bruttolohn > 0
      ? _regeln.werbungskosten(
          angesetzt: angaben.werbungskosten,
          steuerpflichtigerLohn: angaben.steuerpflichtigerLohn,
        )
      : 0;

  double get renten => angaben.renten;

  /// Werbungskosten-Pauschbetrag zur Rente; ohne Rente keiner.
  double get werbungskostenRente => _regeln.werbungskostenRente(renten, _pauschbetragRente);

  double get summe => bruttolohn - werbungskosten + renten - werbungskostenRente + sonstige;

  /// Die drei Gründe für den pauschalen Abzug nach § 16 WoGG.
  bool get zahltSteuern => angaben.zahltLohnsteuer;
  bool get zahltKrankenversicherung => summe > 0;
  bool get zahltRentenversicherung => angaben.zahltRentenversicherung;

  /// Je Grund 10 %.
  double get pauschalabzug =>
      _abzug *
      [zahltSteuern, zahltKrankenversicherung, zahltRentenversicherung].where((ja) => ja).length;

  double get jahreseinkommen => math.max(0.0, summe) * (1 - pauschalabzug);
}

/// Wie eine Leistung für den Haushalt steht.
enum Zuschussstatus {
  /// Anspruch wahrscheinlich, aber noch nicht bezogen.
  anspruch('✔'),

  /// Wird bereits bezogen oder genutzt.
  bezogen('✔'),

  /// Möglich – prüfen oder beantragen.
  moeglich('●'),

  /// Kein Anspruch.
  nein('✖'),

  /// Betrifft den Haushalt nicht.
  entfaellt('–'),

  /// Wird ohne Antrag geprüft.
  automatisch('');

  const Zuschussstatus(this.zeichen);

  /// Zeichen, mit dem die Mappe den Status beginnt.
  final String zeichen;

  /// Ob der Betrag als „zusätzlich möglich“ zählt (Mappe: Status ● oder „✔ Anspruch“).
  bool get zusaetzlich => this == anspruch || this == moeglich;
}

/// Die Leistungen der Check-Liste (Zuschüsse!B62:B75).
enum Leistung {
  wohngeld('Wohngeld / Lastenzuschuss'),
  kindergeld('Kindergeld'),
  kinderzuschlag('Kinderzuschlag (KiZ)'),
  bildungTeilhabe('Bildung & Teilhabe / Kita-Gebührenbefreiung'),
  riester('Riester-Zulagen'),
  sparzulage('Arbeitnehmersparzulage (VL)'),
  wohnungsbaupraemie('Wohnungsbauprämie'),
  entlastungsbetrag('Entlastungsbetrag Alleinerziehende (Steuer)'),
  grundsicherung('Grundsicherung im Alter'),
  grundrentenzuschlag('Grundrentenzuschlag'),
  rundfunkbeitrag('Rundfunkbeitrag-Befreiung'),
  heizungstausch('Zuschüsse Heizungstausch / Effizienzmaßnahmen (KfW, BAFA)'),
  sanierung('Steuerbonus energetische Sanierung (§ 35c EStG)'),
  sozialtarife('Sozialtarife (Sozialticket, Stromspar-Check, Kultur)');

  const Leistung(this.bezeichnung);
  final String bezeichnung;
}

/// Warum eine Zeile neben einer anderen Leistung nicht oder nur eine von beiden
/// zählt. Treffen mehrere zu, gilt der erste: laufend vor künftig,
/// Grundsicherungsgeld vor Grundsicherung im Alter.
enum Zeilenhinweis {
  grundsicherungsgeldLaeuft,
  grundsicherungLaeuft,
  wohngeldLaeuft,

  /// Die andere Leistung ist erst bewilligt; der Beginn steht in
  /// [Zuschusszeile.hinweisAb].
  grundsicherungsgeldKuenftig,
  grundsicherungKuenftig,
  wohngeldKuenftig,

  /// Wohngeld und Grundsicherung im Alter wären beide möglich: Es zählt nur die
  /// höhere.
  entwederOderGezaehlt,
  entwederOderNichtGezaehlt,

  /// Beide sind gleich hoch; gezählt ist das Wohngeld.
  entwederOderGleich,
}

/// Wie es für die Check-Liste um Antrag und Bescheid einer Leistung steht.
enum Bescheidstand {
  laeuft,
  kuenftig,
  beantragt,

  /// Der Bescheid endet, bevor das Planjahr beginnt; für dieses gibt es keinen.
  endetVorher,
  abgelaufen,
  ohneZeitraum,
}

/// Antrag oder Bescheid zu einer Zeile der Check-Liste.
class Zeilenbescheid {
  const Zeilenbescheid({
    required this.stand,
    this.monat,
    this.datum,
    this.anzahl = 1,
    this.vor2027 = false,
  });

  final Bescheidstand stand;

  /// Bewilligt im Monat, alle Bescheide zusammen; `null`, wenn ein Betrag fehlt,
  /// und in jedem Stand außer „läuft“ und „künftig“.
  final double? monat;

  /// Das Ende, der Beginn, der Tag des Antrags oder des Bescheids, je nach
  /// [stand].
  final DateTime? datum;
  final int anzahl;

  /// Ob ein Bescheid zum Wohngeld nachweislich aus der Zeit vor 2027 stammt und
  /// darüber hinaus gilt.
  final bool vor2027;

  /// Ob die Leistung schon bewilligt ist und deshalb nicht mehr zählt.
  bool get bewilligt => stand == Bescheidstand.laeuft || stand == Bescheidstand.kuenftig;

  /// Der Stand in Worten, z. B. „bewilligt bis 31.12.2027“.
  String get text {
    final tag = datum == null ? '' : datumText(datum!);
    final mehrere = anzahl > 1 ? ' ($anzahl Bescheide)' : '';
    return switch (stand) {
      Bescheidstand.laeuft => 'bewilligt bis $tag$mehrere',
      Bescheidstand.kuenftig => 'bewilligt ab $tag$mehrere',
      Bescheidstand.beantragt => 'beantragt am $tag',
      Bescheidstand.endetVorher => 'bewilligt bis $tag',
      Bescheidstand.abgelaufen => 'abgelaufen am $tag',
      Bescheidstand.ohneZeitraum =>
        datum == null ? 'Zeitraum nicht eingetragen' : 'Bescheid vom $tag',
    };
  }
}

/// Wie es im Planjahr [jahr] um die Leistung [art] steht; `null` ohne Antrag und
/// Bescheid.
///
/// Was am [stichtag] läuft oder bevorsteht, aber vor dem Planjahr endet, zählt
/// nicht mit. Bleibt danach nichts, was läuft, bevorsteht oder beantragt ist,
/// nennt der Stand das späteste dieser Enden.
Zeilenbescheid? zeilenbescheid(
  Iterable<Bewilligung> bewilligungen,
  Bewilligungsart art, {
  required DateTime stichtag,
  required int jahr,
}) {
  final vorher = <int>{};
  DateTime? spaetestesEnde;
  for (final b in bewilligungen) {
    final ende = b.zeitraum?.bis;
    if (b.art != art || ende == null || ende.year >= jahr) continue;
    if (b.lageAm(stichtag) == Bewilligungslage.abgelaufen) continue;
    vorher.add(b.id);
    if (spaetestesEnde == null || ende.isAfter(spaetestesEnde)) spaetestesEnde = ende;
  }
  final lage = leistungslage(bewilligungen, art, stichtag: stichtag, ohne: vorher);
  final stand = switch (lage?.lage) {
    Bewilligungslage.laeuft => Bescheidstand.laeuft,
    Bewilligungslage.kuenftig => Bescheidstand.kuenftig,
    Bewilligungslage.beantragt => Bescheidstand.beantragt,
    _ when spaetestesEnde != null => Bescheidstand.endetVorher,
    Bewilligungslage.abgelaufen => Bescheidstand.abgelaufen,
    Bewilligungslage.ohneZeitraum => Bescheidstand.ohneZeitraum,
    null => null,
  };
  if (stand == null) return null;
  if (stand == Bescheidstand.endetVorher) {
    return Zeilenbescheid(stand: stand, datum: spaetestesEnde, anzahl: vorher.length);
  }
  return Zeilenbescheid(
    stand: stand,
    monat: lage!.betrag,
    datum: lage.tag,
    anzahl: lage.anzahl,
    vor2027: lage.bescheide.any((b) => bescheidVorNeuemRecht(b, stichtag: stichtag)),
  );
}

/// Ob sich zwei Leistungen nebeneinander beziehen lassen.
enum Paarwirkung {
  /// In der Regel gibt es nur eine von beiden.
  ausgeschlossen,

  /// Beide werden nebeneinander gezahlt und addiert.
  nebeneinander,

  /// Die App leitet nichts daraus ab.
  ohneRegel,
}

/// Wie [a] und [b] zueinander stehen (§§ 7, 8 WoGG, § 6a BKGG, § 12a SGB II);
/// die Reihenfolge spielt keine Rolle.
Paarwirkung paarwirkung(Bewilligungsart a, Bewilligungsart b) {
  if (a.index > b.index) return paarwirkung(b, a);
  return switch ((a, b)) {
    (Bewilligungsart.wohngeld, Bewilligungsart.grundsicherungsgeld) ||
    (Bewilligungsart.wohngeld, Bewilligungsart.grundsicherungAlter) ||
    (Bewilligungsart.kinderzuschlag, Bewilligungsart.grundsicherungsgeld) =>
      Paarwirkung.ausgeschlossen,
    (Bewilligungsart.wohngeld, Bewilligungsart.kinderzuschlag) => Paarwirkung.nebeneinander,
    _ => Paarwirkung.ohneRegel,
  };
}

/// Eine Zeile der Check-Liste.
class Zuschusszeile {
  const Zuschusszeile(
    this.leistung,
    this.status,
    this.text, {
    this.monat,
    this.jahr,
    this.zaehlt = true,
    this.hinweis,
    this.hinweisAb,
    this.bescheid,
    this.schaetzung,
  });

  const Zuschusszeile.entfaellt(this.leistung, {this.monat, this.jahr})
      : status = Zuschussstatus.entfaellt,
        text = '–',
        zaehlt = true,
        hinweis = null,
        hinweisAb = null,
        bescheid = null,
        schaetzung = null;

  final Leistung leistung;
  final Zuschussstatus status;

  /// Status in Worten, ohne das Zeichen der Mappe.
  final String text;

  /// Betrag pro Monat und pro Jahr; `null`, wo die Mappe keinen nennt oder die
  /// Leistung nicht laufend gezahlt wird.
  final double? monat;
  final double? jahr;

  /// `false`, wenn die Leistung zwar möglich ist, aber eine andere an ihrer
  /// Stelle zählt.
  final bool zaehlt;

  /// Was eine andere Leistung für diese bedeutet, und ab wann, wenn sie erst
  /// bevorsteht.
  final Zeilenhinweis? hinweis;
  final DateTime? hinweisAb;

  /// Antrag oder Bescheid zu dieser Leistung.
  final Zeilenbescheid? bescheid;

  /// Die Zeile, wie die App sie ohne Bescheide und ohne die übrigen Leistungen
  /// schätzt; `null`, wenn das diese Zeile selbst ist.
  final Zuschusszeile? schaetzung;

  /// Der Status, wie die Mappe ihn schreibt, z. B. „● möglich“.
  String get statustext => status.zeichen.isEmpty || status == Zuschussstatus.entfaellt
      ? text
      : '${status.zeichen} $text';

  /// Was pro Monat zusätzlich möglich ist.
  double get zusaetzlich => status.zusaetzlich && zaehlt ? (monat ?? 0) : 0;

  /// Ob die Leistung möglich ist, aber nur einen Betrag im Jahr nennt. Sie fehlt
  /// deshalb in jeder Monatssumme.
  bool get nurJahresbetrag =>
      status.zusaetzlich && zaehlt && monat == null && (jahr ?? 0) > 0;
}

/// Das Wohngeld mit dem geplanten [pauschbetrag], der noch nicht beschlossen ist.
typedef VorlaeufigesWohngeld = ({double betrag, double pauschbetrag});

/// Die Prüfung der Zuschüsse und Sozialleistungen für den Haushalt
/// (Blatt Zuschüsse): Einkommen nach WoGG, Wohngeld für heute und für ein
/// Szenario, die Check-Liste weiterer Leistungen und die Hilfsrechnung dazu.
class Zuschusspruefung {
  /// [zuletztBeschlossenerPauschbetrag] ist der jüngste feststehende
  /// Arbeitnehmer-Pauschbetrag, wenn der in [parameter] noch vorläufig ist.
  /// [bescheide] nennt je Leistung, was beantragt oder bewilligt ist.
  Zuschusspruefung.berechne({
    required this.eingaben,
    required this.grundlagen,
    required this.parameter,
    double? zuletztBeschlossenerPauschbetrag,
    this.bescheide = const {},
  }) : regeln = Wohngeldregeln.fuer(
          parameter,
          zuletztBeschlossenerPauschbetrag: zuletztBeschlossenerPauschbetrag,
        ) {
    // Rechnet beide Spalten einmal durch: Fehlt ein Parameter, fällt es hier auf.
    wohngeld;
    szenario;
    vorlaeufigesWohngeld;
    zeilen;
  }

  final Zuschusseingaben eingaben;
  final Zuschussgrundlagen grundlagen;
  final Parametersatz parameter;
  final Map<Bewilligungsart, Zeilenbescheid> bescheide;

  /// Die Wohngeldregeln des Planjahres, auch der geltende und der geplante
  /// Pauschbetrag.
  final Wohngeldregeln regeln;

  double _p(String schluessel) => parameter.wert(schluessel);

  /// Höchstens geförderter Betrag im Jahr für Fonds, für die Voraussetzung der
  /// Sparzulage.
  double get fondsHoechstbetrag => _vlFondsMax;

  int get kinder => grundlagen.kinder;

  int get haushaltsmitglieder => eingaben.erwachsene + kinder;

  bool get eigenheim => eingaben.wohnform == wohnformEigenheim;

  // ---- Eigenheim (Zeilen 18–24) ----

  /// Ob Zinsen und Tilgung aus den Krediten stammen.
  bool get kapitaldienstAusKrediten => grundlagen.kapitaldienst != null;

  double get zinsen => grundlagen.kapitaldienst?.zinsen ?? eingaben.zinsen;

  double get tilgung => grundlagen.kapitaldienst?.tilgung ?? eingaben.tilgung;

  /// Pauschale für Instandhaltung und Betriebskosten pro Monat (§ 13 WoGV).
  double get pauschale => eingaben.wohnflaeche * _p('P_WoGBewirt') / 12;

  /// Belastung pro Monat – ersetzt beim Lastenzuschuss die Miete.
  double get belastung =>
      zinsen + tilgung + eingaben.grundsteuer / 12 + eingaben.verwaltungskosten + pauschale;

  // ---- Einkommen nach WoGG (Zeilen 27–39) ----

  late final _einkommen = _einkommenNach(regeln);

  Wohngeldeinkommen get person1 => _einkommen.person1;

  Wohngeldeinkommen get person2 => _einkommen.person2;

  /// Das Einkommen beider Personen und das monatliche Gesamteinkommen nach
  /// [regeln] – für das Ergebnis und für die Angabe mit dem geplanten
  /// Pauschbetrag derselbe Weg.
  ({Wohngeldeinkommen person1, Wohngeldeinkommen person2, double gesamt}) _einkommenNach(
    Wohngeldregeln regeln,
  ) {
    Wohngeldeinkommen person(Einkommensangaben angaben, double sonstige) =>
        Wohngeldeinkommen._(angaben, sonstige, regeln, _p('P_WKRente'), _p('P_WoGAbzug'));
    final person1 = person(grundlagen.person1, eingaben.sonstigeEinkuenfte1);
    final person2 = person(grundlagen.person2, eingaben.sonstigeEinkuenfte2);
    return (
      person1: person1,
      person2: person2,
      gesamt:
          math.max(0.0, person1.jahreseinkommen + person2.jahreseinkommen - freibetraege) / 12,
    );
  }

  /// Summe eines Werts über beide Personen.
  double summe(double Function(Wohngeldeinkommen person) wert) => wert(person1) + wert(person2);

  /// Freibeträge und gezahlter Unterhalt pro Jahr (§§ 17, 17a, 18 WoGG).
  double get freibetraege =>
      eingaben.schwerbehinderte * _p('P_FBSchwerb') +
      (eingaben.alleinerziehend ? _p('P_FBAlleinerz') : 0) +
      eingaben.unterhalt +
      eingaben.freibetragGrundrente;

  /// Monatliches Gesamteinkommen (Y).
  double get gesamteinkommen => _einkommen.gesamt;

  /// Ob es Lohn, Renten oder sonstige Einkünfte gibt – ohne sie sagt die
  /// Prüfung nichts aus.
  bool get hatEinkommen => summe((p) => p.bruttolohn + p.renten + p.sonstige) > 0;

  // ---- Wohngeld (Zeilen 43–59) ----

  double _wohnkosten(String wohnform) =>
      wohnform == wohnformEigenheim ? belastung : eingaben.bruttokaltmiete;

  /// Wohngeld in der heutigen Situation.
  late final Wohngeld wohngeld = _wohngeldNach(regeln, gesamteinkommen);

  Wohngeld _wohngeldNach(Wohngeldregeln regeln, double einkommen) => Wohngeld.berechne(
        haushaltsmitglieder: haushaltsmitglieder,
        mietenstufe: eingaben.mietenstufe,
        wohnform: eingaben.wohnform,
        miete: _wohnkosten(eingaben.wohnform),
        einkommen: einkommen,
        parameter: parameter,
        regeln: regeln,
      );

  /// Das Wohngeld der heutigen Situation mit dem geplanten Pauschbetrag; `null`,
  /// wenn es keinen gibt oder derselbe Betrag herauskommt. Nur eine Angabe
  /// daneben: Check-Liste und Summen rechnen mit [wohngeld].
  late final VorlaeufigesWohngeld? vorlaeufigesWohngeld = _vorlaeufigesWohngeld();

  VorlaeufigesWohngeld? _vorlaeufigesWohngeld() {
    final geplant = regeln.mitVorlaeufigem;
    if (geplant == null) return null;
    final betrag = _wohngeldNach(geplant, _einkommenNach(geplant).gesamt).betrag;
    return betrag == wohngeld.betrag
        ? null
        : (betrag: betrag, pauschbetrag: geplant.pauschbetrag);
  }

  /// Ob der Pauschbetrag beim Wohngeld für eine Person ein anderer ist als in
  /// der Steuerschätzung: nur mit einem steuerpflichtigen Lohn über dem
  /// geltenden Betrag, sonst zieht die Rechnung ohnehin nur den Lohn ab.
  bool get pauschbetragWeichtAb =>
      regeln.vorlaeufigerPauschbetrag != null &&
      [person1, person2].any((p) => p.angaben.steuerpflichtigerLohn > regeln.pauschbetrag);

  /// Ob das Einkommen des Szenarios aus den Renten gerechnet ist.
  bool get szenarioAusRenten => eingaben.szenarioEinkommen == null;

  /// Gesamteinkommen aus den Renten allein: beide Renten mit 10 % Abzug für
  /// Kranken- und Pflegeversicherung.
  double get szenarioEinkommenAusRenten => math.max(
        0.0,
        round(
          (grundlagen.rentenBrutto * 12 - 2 * _p('P_WKRente')) * (1 - _p('P_WoGAbzug')) / 12,
          2,
        ),
      );

  /// Gesamteinkommen des Szenarios: der eigene Wert, sonst das aus den Renten.
  double get szenarioEinkommen => eingaben.szenarioEinkommen ?? szenarioEinkommenAusRenten;

  /// Wohngeld nach eigenen Annahmen, z. B. im Ruhestand.
  late final Wohngeld szenario = Wohngeld.berechne(
    haushaltsmitglieder: eingaben.szenarioMitglieder,
    mietenstufe: eingaben.mietenstufe,
    wohnform: eingaben.szenarioWohnform,
    miete: _wohnkosten(eingaben.szenarioWohnform),
    einkommen: szenarioEinkommen,
    parameter: parameter,
    regeln: regeln,
  );

  // ---- Hilfsrechnung Kinderzuschlag und Grundsicherung (Zeilen 80–87) ----

  /// Unterkunftskosten kalt pro Monat: Miete, beim Eigenheim Zinsen,
  /// Grundsteuer und Nebenkosten ohne Tilgung.
  double get unterkunftskosten => eigenheim
      ? zinsen + eingaben.grundsteuer / 12 + eingaben.verwaltungskosten + eingaben.kalteNebenkosten
      : eingaben.bruttokaltmiete;

  /// Erwerbseinkommen der Eltern brutto pro Monat.
  double get erwerbseinkommen => summe((p) => p.bruttolohn) / 12;

  double get _regelbedarf => eingaben.erwachsene >= 2 ? 2 * _p('P_RBPaar') : _p('P_RBSingle');

  /// Bedarf der Eltern: Regelbedarf und ihr Anteil an den Wohnkosten nach Köpfen.
  double get elternbedarf =>
      _regelbedarf +
      (haushaltsmitglieder <= 0
          ? 0
          : (unterkunftskosten + eingaben.heizkosten) * eingaben.erwachsene / haushaltsmitglieder);

  /// Geschätzter Kinderzuschlag pro Monat.
  double get kinderzuschlag => kinder == 0
      ? 0
      : math.max(
          0.0,
          _p('P_KiZMax') * kinder -
              _p('P_KiZAnr') * math.max(0.0, grundlagen.nettoeinkommen - elternbedarf),
        );

  /// Ob das Mindesteinkommen für den Kinderzuschlag erreicht ist.
  bool get mindesteinkommenErreicht =>
      erwerbseinkommen >= _p(eingaben.alleinerziehend ? 'P_KiZMinAllein' : 'P_KiZMinPaar');

  /// Bedarf der Grundsicherung im Alter pro Monat.
  double get bedarfGrundsicherung => _regelbedarf + unterkunftskosten + eingaben.heizkosten;

  // ---- Check-Liste (Zeilen 62–76) ----

  /// Die Check-Liste aller Leistungen.
  late final List<Zuschusszeile> zeilen = _zeilen();

  /// Die Zeile einer Leistung.
  Zuschusszeile zeile(Leistung leistung) => zeilen.firstWhere((z) => z.leistung == leistung);

  /// Was pro Monat zusätzlich möglich ist (Zuschüsse!G76).
  double get zusaetzlichMoeglich => zeilen.fold(0, (summe, z) => summe + z.zusaetzlich);

  /// Leistungen, die möglich sind, aber nur einen Betrag im Jahr nennen.
  List<Zuschusszeile> get jahresleistungen => [
        for (final z in zeilen)
          if (z.nurJahresbetrag) z,
      ];

  /// Ob Wohngeld und Grundsicherung im Alter beide möglich wären und nur eine
  /// von beiden zählt.
  bool get entwederOder => zeilen.any((z) => !z.zaehlt);

  /// Die Leistungen, die laut Bescheid gerade laufen, in fester Reihenfolge –
  /// auch Grundsicherungsgeld, das keine Zeile hat.
  List<(Bewilligungsart, Zeilenbescheid)> get laufende => [
        for (final art in Bewilligungsart.values)
          if (bescheide[art] case final b? when b.stand == Bescheidstand.laeuft) (art, b),
      ];

  bool _laeuft(Bewilligungsart art) => bescheide[art]?.stand == Bescheidstand.laeuft;

  /// Status, Text und Betrag im Jahr einer Leistung mit Einkommensgrenze, die
  /// jede Erklärung für sich bekommt. Erfüllt keine die [grenze] je Person,
  /// steht der Betrag aller da.
  ({Zuschussstatus status, String text, double jahr}) _jeErklaerung(
    List<Einkommensgruppe> gruppen, {
    required double grenze,
    required double Function(Einkommensgruppe gruppe) betrag,
  }) {
    final erfuellt = [
      for (final g in gruppen)
        if (g.zuVersteuerndesEinkommen <= grenze * g.koepfe) g,
    ];
    double summe(List<Einkommensgruppe> teile) => teile.fold(0, (s, g) => s + betrag(g));
    if (erfuellt.isEmpty) {
      return (status: Zuschussstatus.nein, text: 'Einkommen zu hoch', jahr: summe(gruppen));
    }
    return (
      status: Zuschussstatus.moeglich,
      text: erfuellt.length < gruppen.length ? 'möglich für eine Person' : 'möglich',
      jahr: summe(erfuellt),
    );
  }

  /// Die Check-Liste entsteht in drei Schritten: Schätzung, eigene Bescheide,
  /// Wirkung der Leistungen aufeinander.
  List<Zuschusszeile> _zeilen() => _mitEntwederOder([
        for (final z in _geschaetzt()) _mitBescheiden(z),
      ]);

  static Bewilligungsart? _artVon(Leistung leistung) => switch (leistung) {
        Leistung.wohngeld => Bewilligungsart.wohngeld,
        Leistung.kinderzuschlag => Bewilligungsart.kinderzuschlag,
        Leistung.grundsicherung => Bewilligungsart.grundsicherungAlter,
        _ => null,
      };

  /// Die geschätzte Zeile [z] mit dem, was zu ihr und zu den Leistungen, die sie
  /// ausschließen, eingetragen ist.
  Zuschusszeile _mitBescheiden(Zuschusszeile z) {
    final art = _artVon(z.leistung);
    if (art == null) return z;
    final eigener = bescheide[art];
    if (eigener != null && eigener.bewilligt) {
      return Zuschusszeile(
        z.leistung,
        Zuschussstatus.bezogen,
        eigener.text,
        monat: eigener.monat,
        bescheid: eigener,
        schaetzung: z,
      );
    }
    final andere = z.status.zusaetzlich ? _ausschliessender(art) : null;
    if (eigener == null && andere == null) return z;
    return Zuschusszeile(
      z.leistung,
      andere != null && andere.laeuft ? Zuschussstatus.nein : z.status,
      eigener?.text ??
          (andere != null && andere.laeuft ? 'in der Regel nicht neben ${andere.name}' : z.text),
      monat: z.monat,
      jahr: z.jahr,
      hinweis: andere?.hinweis,
      hinweisAb: andere?.ab,
      bescheid: eigener,
      schaetzung: z,
    );
  }

  /// Die bewilligte Leistung, neben der es [art] in der Regel nicht gibt. Nur
  /// eine laufende streicht sie, eine künftige wird genannt.
  ({Zeilenhinweis hinweis, bool laeuft, String name, DateTime? ab})? _ausschliessender(
    Bewilligungsart art,
  ) {
    for (final laeuft in [true, false]) {
      final stand = laeuft ? Bescheidstand.laeuft : Bescheidstand.kuenftig;
      for (final (andere, laufend, kuenftig, name) in const [
        (
          Bewilligungsart.grundsicherungsgeld,
          Zeilenhinweis.grundsicherungsgeldLaeuft,
          Zeilenhinweis.grundsicherungsgeldKuenftig,
          'Grundsicherung',
        ),
        (
          Bewilligungsart.grundsicherungAlter,
          Zeilenhinweis.grundsicherungLaeuft,
          Zeilenhinweis.grundsicherungKuenftig,
          'Grundsicherung',
        ),
        (
          Bewilligungsart.wohngeld,
          Zeilenhinweis.wohngeldLaeuft,
          Zeilenhinweis.wohngeldKuenftig,
          'Wohngeld',
        ),
      ]) {
        final bescheid = bescheide[andere];
        if (bescheid?.stand != stand || paarwirkung(art, andere) != Paarwirkung.ausgeschlossen) {
          continue;
        }
        return (
          hinweis: laeuft ? laufend : kuenftig,
          laeuft: laeuft,
          name: name,
          ab: laeuft ? null : bescheid!.datum,
        );
      }
    }
    return null;
  }

  /// Sind Wohngeld und Grundsicherung im Alter beide möglich und keine von
  /// beiden bewilligt, zählt nur die höhere, bei gleichem Betrag das Wohngeld.
  List<Zuschusszeile> _mitEntwederOder(List<Zuschusszeile> zeilen) {
    final wohngeld = zeilen.firstWhere((z) => z.leistung == Leistung.wohngeld);
    final grundsicherung = zeilen.firstWhere((z) => z.leistung == Leistung.grundsicherung);
    if (wohngeld.zusaetzlich <= 0 ||
        grundsicherung.zusaetzlich <= 0 ||
        (bescheide[Bewilligungsart.wohngeld]?.bewilligt ?? false) ||
        (bescheide[Bewilligungsart.grundsicherungAlter]?.bewilligt ?? false)) {
      return zeilen;
    }
    final unterschied = unterschiedAufCent(wohngeld.zusaetzlich, grundsicherung.zusaetzlich);
    Zuschusszeile eineVonBeiden(Zuschusszeile z, {required bool zaehlt, required String andere}) =>
        Zuschusszeile(
          z.leistung,
          z.status,
          z.bescheid?.text ?? 'entweder – oder mit $andere',
          monat: z.monat,
          jahr: z.jahr,
          zaehlt: zaehlt,
          // Eine künftige andere Leistung geht vor: Ihr Beginn stünde sonst
          // nirgends.
          hinweis: z.hinweis ??
              (unterschied == 0
                  ? Zeilenhinweis.entwederOderGleich
                  : zaehlt
                      ? Zeilenhinweis.entwederOderGezaehlt
                      : Zeilenhinweis.entwederOderNichtGezaehlt),
          hinweisAb: z.hinweisAb,
          bescheid: z.bescheid,
          schaetzung: z.schaetzung ?? z,
        );
    return [
      for (final z in zeilen)
        if (identical(z, wohngeld))
          eineVonBeiden(z, zaehlt: unterschied >= 0, andere: 'Grundsicherung')
        else if (identical(z, grundsicherung))
          eineVonBeiden(z, zaehlt: unterschied < 0, andere: 'Wohngeld')
        else
          z,
    ];
  }

  /// Die Zeile „Riester-Zulagen“. Welche Förderung gilt, hängt ab 2027 am Alter
  /// des Vertrags; die App erkennt es nur an den Jahren der Belege.
  Zuschusszeile _riester() {
    final arbeitnehmer = grundlagen.arbeitnehmer;
    final bisher = arbeitnehmer * _p('P_RiesterGrund') +
        (arbeitnehmer > 0 ? kinder * _p('P_RiesterKind') : 0);
    if (arbeitnehmer == 0) {
      return Zuschusszeile.entfaellt(Leistung.riester, monat: bisher / 12, jahr: bisher);
    }
    final jahre = grundlagen.riesterjahre;
    if (parameter.jahr < riesterNeuAb || jahre.any((jahr) => jahr < riesterNeuAb)) {
      return Zuschusszeile(
        Leistung.riester,
        jahre.isEmpty ? Zuschussstatus.moeglich : Zuschussstatus.bezogen,
        jahre.isEmpty ? 'möglich – Vertrag nötig' : 'genutzt',
        monat: bisher / 12,
        jahr: bisher,
      );
    }
    if (jahre.isNotEmpty) {
      return const Zuschusszeile(Leistung.riester, Zuschussstatus.bezogen, 'genutzt');
    }
    // Ein Höchstbetrag, der vom Eigenbeitrag abhängt – deshalb kein Monatsbetrag.
    return Zuschusszeile(
      Leistung.riester,
      Zuschussstatus.moeglich,
      'möglich – Vertrag nötig',
      jahr: arbeitnehmer * riesterNeuGrundzulage + kinder * riesterNeuKinderzulage,
    );
  }

  List<Zuschusszeile> _geschaetzt() {
    const moeglich = Zuschussstatus.moeglich;
    const nein = Zuschussstatus.nein;
    final arbeitnehmer = grundlagen.arbeitnehmer;
    final kiz = kinderzuschlag;
    final renten = grundlagen.rentenNetto;

    final kindergeld = _p('P_KiG') * kinder;
    // Je Vertrag auf volle Euro aufgerundet. Ausgezahlt wird meist erst nach der
    // Sperrfrist, deshalb nennt die Zeile keinen Monatsbetrag.
    final zulageJeArbeitnehmer =
        roundUp(_vlFondsMax * _p('P_VLFonds')) + roundUp(_p('P_VLMax') * _p('P_VLBau'));
    final sparzulage = _jeErklaerung(
      [
        for (final g in grundlagen.erklaerungen)
          if (g.arbeitnehmer > 0) g,
      ],
      grenze: _p('P_VLGrenze'),
      betrag: (g) => g.arbeitnehmer * zulageJeArbeitnehmer,
    );
    final praemie = _jeErklaerung(
      grundlagen.erklaerungen,
      grenze: _p('P_WoPGrenze'),
      betrag: (g) => _p('P_WoPMax') * _p('P_WoPSatz') * g.koepfe,
    );
    final entlastung = eingaben.alleinerziehend
        ? _p('P_EntlAllein') + _entlastungJeWeiteresKind * math.max(0, kinder - 1)
        : 0.0;
    final grundsicherung = math.max(0.0, bedarfGrundsicherung - renten);
    final grundsicherungMoeglich = renten != 0 && renten < bedarfGrundsicherung;
    // Was daran hängt, richtet sich nach der Schätzung oder dem laufenden
    // Bescheid; dass sich zwei Leistungen ausschließen, nimmt hier nichts weg.
    final kizLaeuft = _laeuft(Bewilligungsart.kinderzuschlag);
    final wohngeldOderKiz = wohngeld.betrag > 0 ||
        kiz > 0 ||
        kizLaeuft ||
        _laeuft(Bewilligungsart.wohngeld);

    return [
      Zuschusszeile(
        Leistung.wohngeld,
        switch (wohngeld.status) {
          Wohngeldstatus.anspruch => Zuschussstatus.anspruch,
          Wohngeldstatus.knapp => moeglich,
          Wohngeldstatus.zuHoch => nein,
          Wohngeldstatus.ohneWohnkosten => Zuschussstatus.entfaellt,
        },
        wohngeld.status.bezeichnung,
        monat: wohngeld.betrag,
        jahr: wohngeld.betrag * 12,
      ),
      if (kinder == 0)
        Zuschusszeile.entfaellt(Leistung.kindergeld, monat: kindergeld, jahr: kindergeld * 12)
      else
        Zuschusszeile(
          Leistung.kindergeld,
          grundlagen.kindergeldErfasst ? Zuschussstatus.bezogen : moeglich,
          grundlagen.kindergeldErfasst
              ? 'in den Einnahmen erfasst'
              : 'nicht erfasst – bitte prüfen',
          monat: kindergeld,
          jahr: kindergeld * 12,
        ),
      if (kinder == 0)
        Zuschusszeile.entfaellt(Leistung.kinderzuschlag, monat: kiz, jahr: kiz * 12)
      else
        Zuschusszeile(
          Leistung.kinderzuschlag,
          mindesteinkommenErreicht && kiz > 0 ? moeglich : nein,
          !mindesteinkommenErreicht
              ? 'Mindesteinkommen nicht erreicht'
              : (kiz > 0 ? 'möglich – KiZ-Lotse prüfen' : 'Einkommen zu hoch'),
          monat: kiz,
          jahr: kiz * 12,
        ),
      // Ein laufender Kinderzuschlag setzt ein Kind voraus, auch wenn in der
      // Steuer keines steht.
      if (kinder == 0 && !kizLaeuft)
        const Zuschusszeile.entfaellt(Leistung.bildungTeilhabe)
      else if (wohngeldOderKiz)
        const Zuschusszeile(Leistung.bildungTeilhabe, moeglich, 'möglich')
      else
        const Zuschusszeile(Leistung.bildungTeilhabe, nein, 'nur mit Wohngeld/KiZ'),
      _riester(),
      if (arbeitnehmer == 0)
        Zuschusszeile.entfaellt(Leistung.sparzulage, jahr: sparzulage.jahr)
      else
        Zuschusszeile(
          Leistung.sparzulage,
          sparzulage.status,
          sparzulage.text,
          jahr: sparzulage.jahr,
        ),
      Zuschusszeile(
        Leistung.wohnungsbaupraemie,
        praemie.status,
        praemie.text,
        monat: praemie.jahr / 12,
        jahr: praemie.jahr,
      ),
      if (eingaben.alleinerziehend)
        Zuschusszeile(
          Leistung.entlastungsbetrag,
          Zuschussstatus.bezogen,
          'in Steuerklasse II / Erklärung',
          jahr: entlastung,
        )
      else
        Zuschusszeile.entfaellt(Leistung.entlastungsbetrag, jahr: entlastung),
      if (renten == 0)
        Zuschusszeile.entfaellt(
          Leistung.grundsicherung,
          monat: grundsicherung,
          jahr: grundsicherung * 12,
        )
      else
        Zuschusszeile(
          Leistung.grundsicherung,
          grundsicherungMoeglich ? moeglich : nein,
          grundsicherungMoeglich ? 'prüfen – Sozialamt' : 'Bedarf gedeckt',
          monat: grundsicherung,
          jahr: grundsicherung * 12,
        ),
      if (renten == 0)
        const Zuschusszeile.entfaellt(Leistung.grundrentenzuschlag)
      else
        const Zuschusszeile(
          Leistung.grundrentenzuschlag,
          Zuschussstatus.automatisch,
          'automatisch',
        ),
      if (grundsicherungMoeglich)
        const Zuschusszeile(Leistung.rundfunkbeitrag, moeglich, 'bei Grundsicherung möglich')
      else
        const Zuschusszeile(Leistung.rundfunkbeitrag, nein, 'nur bei Sozialleistungen'),
      if (eigenheim)
        const Zuschusszeile(
          Leistung.heizungstausch,
          moeglich,
          'prüfen – vor Auftragsvergabe beantragen',
        )
      else
        const Zuschusszeile.entfaellt(Leistung.heizungstausch),
      if (eigenheim)
        const Zuschusszeile(Leistung.sanierung, moeglich, 'möglich bei Sanierung')
      else
        const Zuschusszeile.entfaellt(Leistung.sanierung),
      if (wohngeldOderKiz || grundsicherungMoeglich)
        const Zuschusszeile(Leistung.sozialtarife, moeglich, 'vor Ort prüfen')
      else
        const Zuschusszeile.entfaellt(Leistung.sozialtarife),
    ];
  }
}
