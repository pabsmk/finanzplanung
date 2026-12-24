import 'dart:math' as math;

import '../../core/excel/runden.dart';
import '../parameter/parametersatz.dart';
import '../rente/rentenplanung.dart';
import '../steuer/steuerbelege.dart';
import '../steuer/steuerschaetzung.dart';
import 'wohngeld.dart';

/// Kategorie der Einnahmen, an der das Blatt erkennt, dass Kindergeld fließt.
const kategorieKindergeld = 'Kindergeld & Zuschüsse';

/// Kategorien der Einnahmen, die als Nettoeinkommen der Eltern zählen (Zuschüsse!C82).
const kategorienNettoeinkommen = {'Gehalt', 'Nebeneinkommen', 'Rente', 'Kapitalerträge'};

/// Steuerkategorie der Belege, an der das Blatt einen Riester-Vertrag erkennt.
const kategorieRiester = 'Riester-Beiträge';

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

  /// Schwerbehinderte Haushaltsmitglieder (GdB 100 oder pflegebedürftig).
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
    this.werbungskosten = 0,
    this.renten = 0,
    this.zahltLohnsteuer = false,
    this.zahltRentenversicherung = false,
  });

  /// Aus dem Ergebnis der Steuerschätzung für eine Person.
  factory Einkommensangaben.aus(Personenergebnis person) => Einkommensangaben(
        bruttolohn: person.angaben.bruttolohn,
        werbungskosten: person.werbungskostenAngesetzt,
        renten: person.gesetzlicheRente + person.betriebsrente + person.privateRente,
        zahltLohnsteuer: person.angaben.lohnsteuer > 0,
        zahltRentenversicherung: person.angaben.rvArbeitnehmer > 0,
      );

  /// Bruttoarbeitslohn einschließlich der steuerfreien Aktivrente.
  final double bruttolohn;

  /// Angesetzte Werbungskosten: mindestens der Arbeitnehmer-Pauschbetrag.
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
    required this.kindergeldBezogen,
    required this.riesterGenutzt,
    required this.nettoeinkommen,
    required this.kapitaldienst,
    required this.rentenBrutto,
    required this.rentenNetto,
  });

  /// Aus Steuerschätzung und Rentenplanung; den Rest liefern Personen,
  /// Einnahmen, Belege und Kredite. [personenstatus] nennt den Status von
  /// Person 1 und Person 2.
  factory Zuschussgrundlagen.aus({
    required Steuerschaetzung steuer,
    required Rentenplanung rente,
    required (String, String) personenstatus,
    required Iterable<({String kategorie, double monatlich})> einnahmen,
    required Iterable<String> belegkategorien,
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
      kindergeldBezogen: einnahmen.any((e) => e.kategorie == kategorieKindergeld),
      riesterGenutzt: belegkategorien.contains(kategorieRiester),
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
  final bool kindergeldBezogen;

  /// Ob es einen Steuerbeleg über Riester-Beiträge gibt.
  final bool riesterGenutzt;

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
  const Wohngeldeinkommen._(this.angaben, this.sonstige, this._werbungskostenRente, this._abzug);

  final Einkommensangaben angaben;

  /// Sonstige Einkünfte im Jahr.
  final double sonstige;
  final double _werbungskostenRente;
  final double _abzug;

  double get bruttolohn => angaben.bruttolohn;

  /// Werbungskosten zum Arbeitslohn; ohne Lohn keine.
  double get werbungskosten => bruttolohn > 0 ? angaben.werbungskosten : 0;

  double get renten => angaben.renten;

  /// Werbungskosten-Pauschbetrag zur Rente; ohne Rente keiner.
  double get werbungskostenRente => renten > 0 ? _werbungskostenRente : 0;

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

/// Eine Zeile der Check-Liste.
class Zuschusszeile {
  const Zuschusszeile(this.leistung, this.status, this.text, {this.monat, this.jahr});

  const Zuschusszeile.entfaellt(this.leistung, {this.monat, this.jahr})
      : status = Zuschussstatus.entfaellt,
        text = '–';

  final Leistung leistung;
  final Zuschussstatus status;

  /// Status in Worten, ohne das Zeichen der Mappe.
  final String text;

  /// Betrag pro Monat und pro Jahr; `null`, wo die Mappe keinen nennt oder die
  /// Leistung nicht laufend gezahlt wird.
  final double? monat;
  final double? jahr;

  /// Der Status, wie die Mappe ihn schreibt, z. B. „● möglich“.
  String get statustext => status.zeichen.isEmpty || status == Zuschussstatus.entfaellt
      ? text
      : '${status.zeichen} $text';

  /// Was pro Monat zusätzlich möglich ist.
  double get zusaetzlich => status.zusaetzlich ? (monat ?? 0) : 0;
}

/// Die Prüfung der Zuschüsse und Sozialleistungen für den Haushalt
/// (Blatt Zuschüsse): Einkommen nach WoGG, Wohngeld für heute und für ein
/// Szenario, die Check-Liste weiterer Leistungen und die Hilfsrechnung dazu.
class Zuschusspruefung {
  Zuschusspruefung.berechne({
    required this.eingaben,
    required this.grundlagen,
    required this.parameter,
  }) {
    // Rechnet beide Spalten einmal durch: Fehlt ein Parameter, fällt es hier auf.
    wohngeld;
    szenario;
    zeilen;
  }

  final Zuschusseingaben eingaben;
  final Zuschussgrundlagen grundlagen;
  final Parametersatz parameter;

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

  late final Wohngeldeinkommen person1 = Wohngeldeinkommen._(
    grundlagen.person1,
    eingaben.sonstigeEinkuenfte1,
    _p('P_WKRente'),
    _p('P_WoGAbzug'),
  );

  late final Wohngeldeinkommen person2 = Wohngeldeinkommen._(
    grundlagen.person2,
    eingaben.sonstigeEinkuenfte2,
    _p('P_WKRente'),
    _p('P_WoGAbzug'),
  );

  /// Summe eines Werts über beide Personen.
  double summe(double Function(Wohngeldeinkommen person) wert) => wert(person1) + wert(person2);

  /// Freibeträge und gezahlter Unterhalt pro Jahr (§§ 17, 17a, 18 WoGG).
  double get freibetraege =>
      eingaben.schwerbehinderte * _p('P_FBSchwerb') +
      (eingaben.alleinerziehend ? _p('P_FBAlleinerz') : 0) +
      eingaben.unterhalt +
      eingaben.freibetragGrundrente;

  /// Monatliches Gesamteinkommen (Y).
  double get gesamteinkommen =>
      math.max(0.0, summe((p) => p.jahreseinkommen) - freibetraege) / 12;

  /// Ob es Lohn, Renten oder sonstige Einkünfte gibt – ohne sie sagt die
  /// Prüfung nichts aus.
  bool get hatEinkommen => summe((p) => p.bruttolohn + p.renten + p.sonstige) > 0;

  // ---- Wohngeld (Zeilen 43–59) ----

  double _wohnkosten(String wohnform) =>
      wohnform == wohnformEigenheim ? belastung : eingaben.bruttokaltmiete;

  /// Wohngeld in der heutigen Situation.
  late final Wohngeld wohngeld = Wohngeld.berechne(
    haushaltsmitglieder: haushaltsmitglieder,
    mietenstufe: eingaben.mietenstufe,
    wohnform: eingaben.wohnform,
    miete: _wohnkosten(eingaben.wohnform),
    einkommen: gesamteinkommen,
    parameter: parameter,
  );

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

  List<Zuschusszeile> _zeilen() {
    const moeglich = Zuschussstatus.moeglich;
    const nein = Zuschussstatus.nein;
    final arbeitnehmer = grundlagen.arbeitnehmer;
    final kiz = kinderzuschlag;
    final renten = grundlagen.rentenNetto;

    final kindergeld = _p('P_KiG') * kinder;
    final riester = arbeitnehmer * _p('P_RiesterGrund') +
        (arbeitnehmer > 0 ? kinder * _p('P_RiesterKind') : 0);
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
          grundlagen.kindergeldBezogen ? Zuschussstatus.bezogen : moeglich,
          grundlagen.kindergeldBezogen ? 'wird bezogen' : 'beantragen',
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
      if (kinder == 0)
        const Zuschusszeile.entfaellt(Leistung.bildungTeilhabe)
      else if (wohngeld.betrag > 0 || kiz > 0)
        const Zuschusszeile(Leistung.bildungTeilhabe, moeglich, 'möglich')
      else
        const Zuschusszeile(Leistung.bildungTeilhabe, nein, 'nur mit Wohngeld/KiZ'),
      if (arbeitnehmer == 0)
        Zuschusszeile.entfaellt(Leistung.riester, monat: riester / 12, jahr: riester)
      else
        Zuschusszeile(
          Leistung.riester,
          grundlagen.riesterGenutzt ? Zuschussstatus.bezogen : moeglich,
          grundlagen.riesterGenutzt ? 'genutzt' : 'möglich – Vertrag nötig',
          monat: riester / 12,
          jahr: riester,
        ),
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
      if (wohngeld.betrag > 0 || kiz > 0 || grundsicherungMoeglich)
        const Zuschusszeile(Leistung.sozialtarife, moeglich, 'vor Ort prüfen')
      else
        const Zuschusszeile.entfaellt(Leistung.sozialtarife),
    ];
  }
}
