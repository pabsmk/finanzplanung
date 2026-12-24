import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../parameter/parametersatz.dart';
import '../rente/rente.dart' as rente;
import '../rente/rentenverlauf.dart';
import 'aufteilung.dart';
import 'einkommensteuer.dart';
import 'erklaerung.dart';
import 'erklaerungsschaetzung.dart';
import 'steuerbelege.dart';

/// Was eine Person für das Steuerjahr angibt: Werte der
/// Lohnsteuerbescheinigung, Wege zur Arbeit, ihre Renten und eigene
/// Kapitalerträge.
class Personenangaben {
  const Personenangaben({
    this.status = 'Arbeitnehmer',
    this.kirchenmitglied = false,
    this.regelaltersrenteAb,
    this.rentenbeginn,
    this.bruttolohn = 0,
    this.lohnsteuer = 0,
    this.solidaritaetszuschlag = 0,
    this.kirchensteuer = 0,
    this.rvArbeitnehmer = 0,
    this.rvArbeitgeber = 0,
    this.krankenversicherung = 0,
    this.pflegeversicherung = 0,
    this.arbeitslosenversicherung = 0,
    this.entfernungKm = 0,
    this.arbeitstage = 0,
    this.homeofficeTage = 0,
    this.gesetzlicheRente = 0,
    this.betriebsrente = 0,
    this.privateRente = 0,
    this.rentenanpassungen = const [],
    this.rentenfreibetragBescheid,
    this.ertragsanteil = 0,
    this.lohnVorlaeufig = false,
    this.steuerklasse,
    this.lohnersatz,
    this.mehrereArbeitgeber = false,
    this.freibetrag = false,
    this.kapitalertraege,
    this.kapitalertragsteuer,
  });

  /// Personenstatus aus den Einstellungen, z. B. „Rentner mit Job“.
  final String status;
  final bool kirchenmitglied;

  /// Beginn der Regelaltersrente; `null` ohne Geburtsdatum.
  final DateTime? regelaltersrenteAb;

  /// Angesetzter Rentenbeginn; `null` ohne Geburtsdatum.
  final DateTime? rentenbeginn;

  /// Bruttoarbeitslohn (Zeile 3 der Lohnsteuerbescheinigung).
  final double bruttolohn;

  /// Einbehaltene Lohnsteuer (Zeile 4).
  final double lohnsteuer;

  /// Einbehaltener Solidaritätszuschlag (Zeile 5).
  final double solidaritaetszuschlag;

  /// Einbehaltene Kirchensteuer (Zeile 6/7).
  final double kirchensteuer;

  /// Arbeitnehmeranteil zur Rentenversicherung (Zeile 23).
  final double rvArbeitnehmer;

  /// Arbeitgeberanteil zur Rentenversicherung (Zeile 22).
  final double rvArbeitgeber;

  /// Arbeitnehmeranteil zur Krankenversicherung (Zeile 25).
  final double krankenversicherung;

  /// Arbeitnehmeranteil zur Pflegeversicherung (Zeile 26).
  final double pflegeversicherung;

  /// Arbeitnehmeranteil zur Arbeitslosenversicherung (Zeile 27).
  final double arbeitslosenversicherung;

  /// Einfache Entfernung zur ersten Tätigkeitsstätte.
  final double entfernungKm;
  final int arbeitstage;
  final int homeofficeTage;

  /// Gesetzliche Rente pro Monat, brutto – der Stand ab dem Rentenbeginn.
  final double gesetzlicheRente;

  /// Betriebsrente oder Riester-Leistung pro Monat.
  final double betriebsrente;

  /// Private Leibrente pro Monat.
  final double privateRente;

  /// Spätere Anpassungen der Monatsrenten; jede gilt ab ihrem Monat.
  final List<Rentenanpassung> rentenanpassungen;

  /// Die Monatsrenten im Lauf der Zeit.
  Rentenverlauf get rentenverlauf => Rentenverlauf(
        ausgangswerte: Rentenbetraege(
          gesetzlich: gesetzlicheRente,
          betrieb: betriebsrente,
          privat: privateRente,
        ),
        anpassungen: rentenanpassungen,
      );

  /// Rentenfreibetrag laut Steuerbescheid; ohne ihn wird er geschätzt.
  final double? rentenfreibetragBescheid;

  /// Ertragsanteil der privaten Rente (0..1).
  final double ertragsanteil;

  /// Die Lohnangaben sind aus dem Vorjahr übernommen und noch nicht bestätigt.
  final bool lohnVorlaeufig;

  /// „I“ bis „VI“ oder „IV mit Faktor“; `null` heißt: nicht angegeben.
  final String? steuerklasse;

  /// Lohnersatzleistungen im Jahr; `null` heißt: nicht angegeben.
  final double? lohnersatz;

  /// Arbeitslohn von mehreren Arbeitgebern gleichzeitig.
  final bool mehrereArbeitgeber;

  /// Ein Freibetrag beim Lohnsteuerabzug ist eingetragen.
  final bool freibetrag;

  /// Eigene Kapitalerträge und die davon einbehaltene Steuer; `null` heißt:
  /// Anteil am Betrag des Haushalts, 0 ist eine eigene Angabe. Beides zählt nur
  /// bei zwei Erklärungen.
  final double? kapitalertraege;
  final double? kapitalertragsteuer;

  /// Gesetzliche, Betriebs- und private Rente der Rentenmonate eines Jahres.
  double rentenImJahr(int steuerjahr) {
    final (monate: _, :abschnitte) = _rentenbezug(this, steuerjahr);
    return jahressumme(abschnitte, (b) => b.gesetzlich) +
        jahressumme(abschnitte, (b) => b.betrieb) +
        jahressumme(abschnitte, (b) => b.privat);
  }

  bool _hatEinkuenfte(int steuerjahr) =>
      bruttolohn > 0 || rentenImJahr(steuerjahr) > 0 || (lohnersatz ?? 0) > 0;

  /// Ob es für das Jahr überhaupt etwas zu dieser Person gibt – auch einen
  /// eigenen Kapitalbetrag von 0 € oder einen Beleg ohne Wirkung.
  bool hatIrgendeineAngabe(int steuerjahr, {required bool hatBeleg}) =>
      _hatEinkuenfte(steuerjahr) ||
      kapitalertraege != null ||
      kapitalertragsteuer != null ||
      hatBeleg;

  /// Ob die Person mit eigenen Angaben eine Erklärung trägt. Hälften
  /// gemeinsamer Beträge reichen dafür nicht.
  bool traegtErklaerung(int steuerjahr, {required bool hatWirksamenBeleg}) =>
      _hatEinkuenfte(steuerjahr) ||
      (kapitalertraege ?? 0) > 0 ||
      (kapitalertragsteuer ?? 0) > 0 ||
      hatWirksamenBeleg;
}

/// Die Rentenmonate eines Steuerjahres und ihre Abschnitte gleicher
/// Monatsrenten: ab dem Rentenbeginn, vorher keine.
({int monate, List<Rentenabschnitt> abschnitte}) _rentenbezug(Personenangaben a, int steuerjahr) {
  final beginn = a.rentenbeginn;
  final monate = beginn == null || beginn.isAfter(datum(steuerjahr, 12, 31))
      ? 0
      : beginn.year < steuerjahr
          ? 12
          : 13 - beginn.month;
  return (
    monate: monate,
    abschnitte: monate == 0
        ? const <Rentenabschnitt>[]
        : a.rentenverlauf.abschnitte(steuerjahr, abMonat: 13 - monate),
  );
}

/// Was für den ganzen Haushalt gilt.
class Haushaltsangaben {
  const Haushaltsangaben({
    required this.steuerjahr,
    bool zusammenveranlagung = true,
    Steuerform? form,
    this.kinder = 0,
    this.kapitalertraege = 0,
    this.einbehalteneKapitalertragsteuer = 0,
  }) : form = form ?? (zusammenveranlagung ? Steuerform.zusammen : Steuerform.unverheiratet);

  final int steuerjahr;

  /// Eine oder zwei Erklärungen. Ohne ausdrückliche Form entscheidet allein,
  /// ob zusammen veranlagt wird.
  final Steuerform form;

  bool get zusammenveranlagung => form == Steuerform.zusammen;

  /// Kinder mit Kindergeld.
  final int kinder;

  /// Kapitalerträge im Jahr.
  final double kapitalertraege;

  /// Laut Jahressteuerbescheinigung der Bank schon einbehalten.
  final double einbehalteneKapitalertragsteuer;
}

/// Die Spalte einer Person im Blatt Steuer (Abschnitte 1 bis 8).
class Personenergebnis {
  Personenergebnis._({
    required this.angaben,
    required this.regelaltersgrenzeErreicht,
    required this.aktivrente,
    required this.entfernungspauschale,
    required this.homeofficePauschale,
    required this.weitereWerbungskosten,
    required this.werbungskostenAngesetzt,
    required this.gewerkschaft,
    required this.rentenmonate,
    required this.rentenabschnitte,
    required this.gesetzlicheRente,
    required this.betriebsrente,
    required this.privateRente,
    required this.besteuerungsanteil,
    required this.rentenfreibetrag,
    required this.steuerpflichtigePrivateRente,
    required this.werbungskostenRente,
    required this.altersvorsorge,
    required this.altersvorsorgeAbziehbar,
    required this.basisKvPv,
    required this.sonstigeVorsorge,
    required this.vorsorgeAbziehbar,
    required this.kirchensteuerGezahlt,
    required this.spenden,
    required this.kinderbetreuung,
    required this.schulgeld,
    required this.uebrigeSonderausgaben,
    required this.aussergewoehnlicheBelastungen,
  });

  /// Rechnet die Spalte einer Person; [belege] liefert ihren Anteil an den
  /// Belegen eines Bereichs. [anteilKinderhoechstbetrag] ist ihr Teil der
  /// Höchstbeträge für Kinderbetreuung und Schulgeld; die Hälfte bei zwei
  /// Erklärungen ist eine Annahme der App.
  factory Personenergebnis.berechne({
    required Personenangaben angaben,
    required double Function(Steuerbereich bereich) belege,
    required Parametersatz parameter,
    required int steuerjahr,
    required int kinder,
    double anteilKinderhoechstbetrag = 0.5,
  }) {
    final a = angaben;
    final p = parameter;
    final jahresende = datum(steuerjahr, 12, 31);

    // 1. Persönliche Angaben und 2. Arbeitslohn.
    final erreicht = a.regelaltersrenteAb != null && !a.regelaltersrenteAb!.isAfter(jahresende);
    final aktivrente = a.status == rente.statusRentnerMitJob && erreicht
        ? math.min(a.bruttolohn, p.wert('P_Aktivrente'))
        : 0.0;
    final lohn = a.bruttolohn - aktivrente;
    final entfernung = a.entfernungKm * a.arbeitstage * p.wert('P_Km');
    final homeoffice = math.min(a.homeofficeTage * p.wert('P_HOTag'), p.wert('P_HOMax'));
    final weitere = belege(Steuerbereich.werbungskosten);
    final tatsaechlich = entfernung + homeoffice + weitere;
    final angesetzt =
        lohn <= 0 ? 0.0 : math.min(lohn, math.max(p.wert('P_ANPausch'), tatsaechlich));

    // 3. Renten.
    final beginn = a.rentenbeginn;
    // Jeder Rentenmonat zählt mit dem Betrag, der in ihm gilt. Ohne Anpassung
    // ist das wie in der Mappe „Monatsrente × Rentenmonate“.
    final (:monate, :abschnitte) = _rentenbezug(a, steuerjahr);
    final gesetzlich = jahressumme(abschnitte, (b) => b.gesetzlich);
    final anteil = monate == 0 ? null : rente.besteuerungsanteil(beginn!.year);
    final bescheid = a.rentenfreibetragBescheid ?? 0;
    // Der Freibetrag steht mit der Jahresrente des Jahres nach dem Rentenbeginn
    // fest (§ 22 EStG); spätere Anpassungen sind voll steuerpflichtig.
    final festjahr = beginn == null ? steuerjahr : beginn.year + 1;
    final grundlageFreibetrag = steuerjahr <= festjahr
        ? gesetzlich
        : jahressumme(a.rentenverlauf.abschnitte(festjahr), (b) => b.gesetzlich);
    final freibetrag = gesetzlich == 0
        ? 0.0
        : bescheid > 0
            ? bescheid
            : round(grundlageFreibetrag * (1 - anteil!), 0);
    final betriebsrente = jahressumme(abschnitte, (b) => b.betrieb);
    final privat = jahressumme(abschnitte, (b) => b.privat);
    final werbungskostenRente = gesetzlich + betriebsrente + privat > 0
        ? math.max(p.wert('P_WKRente'), belege(Steuerbereich.werbungskostenRente))
        : 0.0;

    // 6. Vorsorgeaufwand.
    final altersvorsorge =
        a.rvArbeitnehmer + a.rvArbeitgeber + belege(Steuerbereich.altersvorsorge);
    final beitraegeRente = jahressumme(
      abschnitte,
      (b) =>
          rente.krankenversicherungRentner(b.gesetzlich, p) +
          rente.pflegeversicherungRentner(b.gesetzlich, p, kinder: kinder),
    );
    // Vom Krankenkassenbeitrag aus Lohn zählen 96 % – ohne den Anteil für das Krankengeld.
    final basis = round(a.krankenversicherung * 0.96, 0) +
        a.pflegeversicherung -
        round(beitraegeRente, 0) +
        belege(Steuerbereich.basisKvPv);
    final sonstige = a.arbeitslosenversicherung + belege(Steuerbereich.sonstigeVorsorge);

    // 7. Weitere Sonderausgaben.
    final kirchensteuer = a.kirchensteuer + belege(Steuerbereich.kirchensteuer);
    final spenden = belege(Steuerbereich.spenden);
    final kinderbetreuung = math.min(
      belege(Steuerbereich.kinderbetreuung) * p.wert('P_KBQuote'),
      p.wert('P_KBMax') * kinder * anteilKinderhoechstbetrag,
    );
    final schulgeld = math.min(
      belege(Steuerbereich.schulgeld) * p.wert('P_SchulQuote'),
      p.wert('P_SchulMax') * kinder * anteilKinderhoechstbetrag,
    );

    return Personenergebnis._(
      angaben: a,
      regelaltersgrenzeErreicht: erreicht,
      aktivrente: aktivrente,
      entfernungspauschale: entfernung,
      homeofficePauschale: homeoffice,
      weitereWerbungskosten: weitere,
      werbungskostenAngesetzt: angesetzt,
      gewerkschaft: belege(Steuerbereich.gewerkschaft),
      rentenmonate: monate,
      rentenabschnitte: abschnitte,
      gesetzlicheRente: gesetzlich,
      betriebsrente: betriebsrente,
      privateRente: privat,
      besteuerungsanteil: anteil,
      rentenfreibetrag: freibetrag,
      steuerpflichtigePrivateRente: round(privat * a.ertragsanteil, 0),
      werbungskostenRente: werbungskostenRente,
      altersvorsorge: altersvorsorge,
      altersvorsorgeAbziehbar: math.max(
        0,
        math.min(altersvorsorge, p.wert('P_AVHoechst')) - a.rvArbeitgeber,
      ),
      basisKvPv: basis,
      sonstigeVorsorge: sonstige,
      vorsorgeAbziehbar: math.max(basis, math.min(p.wert('P_SonstVors'), basis + sonstige)),
      kirchensteuerGezahlt: kirchensteuer,
      spenden: spenden,
      kinderbetreuung: kinderbetreuung,
      schulgeld: schulgeld,
      uebrigeSonderausgaben:
          math.max(p.wert('P_SAPausch'), kirchensteuer + spenden + kinderbetreuung + schulgeld),
      aussergewoehnlicheBelastungen: belege(Steuerbereich.aussergewoehnlicheBelastung),
    );
  }

  final Personenangaben angaben;

  /// Die Regelaltersgrenze ist bis zum Ende des Steuerjahres erreicht.
  final bool regelaltersgrenzeErreicht;

  /// Steuerfreier Teil des Arbeitslohns (Aktivrente).
  final double aktivrente;
  final double entfernungspauschale;
  final double homeofficePauschale;

  /// Werbungskosten aus den Belegen.
  final double weitereWerbungskosten;

  /// Mindestens der Arbeitnehmer-Pauschbetrag, höchstens der Arbeitslohn.
  final double werbungskostenAngesetzt;

  /// Gewerkschaftsbeiträge, zusätzlich zum Pauschbetrag.
  final double gewerkschaft;

  final int rentenmonate;

  /// Die Rentenmonate des Steuerjahres, zusammengefasst nach den Monatsrenten,
  /// die in ihnen gelten – mehr als ein Abschnitt nur bei einer Anpassung.
  final List<Rentenabschnitt> rentenabschnitte;

  /// Gesetzliche Rente des Steuerjahres, brutto.
  final double gesetzlicheRente;

  /// Betriebsrente des Steuerjahres, voll steuerpflichtig.
  final double betriebsrente;

  /// Private Rente des Steuerjahres.
  final double privateRente;

  /// Alle Renten des Steuerjahres, brutto.
  double get rentenImJahr => gesetzlicheRente + betriebsrente + privateRente;

  /// `null`, solange im Steuerjahr keine Rente fließt.
  final double? besteuerungsanteil;

  /// Laut Steuerbescheid oder aus dem Besteuerungsanteil geschätzt.
  final double rentenfreibetrag;
  final double steuerpflichtigePrivateRente;

  /// Mindestens der Pauschbetrag, sobald eine Rente fließt.
  final double werbungskostenRente;

  /// Beiträge zur Altersvorsorge: Arbeitnehmer- und Arbeitgeberanteil, Rürup.
  final double altersvorsorge;
  final double altersvorsorgeAbziehbar;
  final double basisKvPv;
  final double sonstigeVorsorge;
  final double vorsorgeAbziehbar;
  final double kirchensteuerGezahlt;
  final double spenden;
  final double kinderbetreuung;
  final double schulgeld;

  /// Mindestens der Sonderausgaben-Pauschbetrag.
  final double uebrigeSonderausgaben;
  final double aussergewoehnlicheBelastungen;

  double get steuerpflichtigerLohn => angaben.bruttolohn - aktivrente;

  double get werbungskostenTatsaechlich =>
      entfernungspauschale + homeofficePauschale + weitereWerbungskosten;

  double get einkuenfteLohn => steuerpflichtigerLohn <= 0
      ? 0
      : steuerpflichtigerLohn - werbungskostenAngesetzt - gewerkschaft;

  double get steuerpflichtigeRente => gesetzlicheRente - rentenfreibetrag;

  double get einkuenfteRente => math.max(
        0,
        steuerpflichtigeRente + betriebsrente + steuerpflichtigePrivateRente - werbungskostenRente,
      );

  /// Ohne Kapitalerträge – für sie gilt die Abgeltungsteuer.
  double get summeEinkuenfte => einkuenfteLohn + einkuenfteRente;

  double get sonderausgaben =>
      altersvorsorgeAbziehbar + vorsorgeAbziehbar + uebrigeSonderausgaben;

  /// Lohnsteuer, Solidaritätszuschlag und Kirchensteuer vom Lohn.
  double get bereitsGezahlt =>
      angaben.lohnsteuer + angaben.solidaritaetszuschlag + angaben.kirchensteuer;
}

/// Grobe Schätzung der Einkommensteuer eines Jahres nach dem Blatt „Steuer“
/// der Finanzmappe. Ersetzt keine Steuerberatung.
///
/// Das Jahr besteht aus einer oder zwei Erklärungen, jede für sich gerechnet.
/// Die Werte des Jahres reicht eine einzige Erklärung unverändert durch; bei
/// zweien sind sie die Summe der auf den Cent gerundeten Werte der zählenden.
class Steuerschaetzung {
  Steuerschaetzung._({
    required this.haushalt,
    required this.parameter,
    required this.person1,
    required this.person2,
    required this.belege,
    required this.erklaerungen,
  });

  factory Steuerschaetzung.berechne({
    required Haushaltsangaben haushalt,
    required Personenangaben person1,
    required Personenangaben person2,
    required Iterable<Steuerbeleg> belege,
    required Parametersatz parameter,
  }) {
    final jahr = haushalt.steuerjahr;
    final form = haushalt.form;
    final auswertung = Belegauswertung(belege, jahr);
    Personenergebnis rechne(Personenangaben angaben, Belegperson wer) => Personenergebnis.berechne(
          angaben: angaben,
          belege: belegeFuer(auswertung, wer, form),
          parameter: parameter,
          steuerjahr: jahr,
          kinder: haushalt.kinder,
          anteilKinderhoechstbetrag: form == Steuerform.allein ? 1 : 0.5,
        );
    final ergebnis1 = rechne(person1, Belegperson.person1);
    final ergebnis2 = rechne(person2, Belegperson.person2);

    Erklaerungsschaetzung erklaerung(
      Belegperson wem, {
      required double kapitalertraege,
      required double kapitalertragsteuer,
      required double Function(Steuerbereich bereich) kosten,
      required bool zaehlt,
    }) =>
        Erklaerungsschaetzung(
          schluessel: (steuerjahr: jahr, person: wem),
          form: form,
          personen: [
            for (final wer in form.rechnendeFuer(wem))
              wer == Belegperson.person1 ? ergebnis1 : ergebnis2,
          ],
          kinder: haushalt.kinder,
          kapitalertraege: kapitalertraege,
          einbehalteneKapitalertragsteuer: kapitalertragsteuer,
          kostenHaushaltsnah: kosten(Steuerbereich.haushaltsnah),
          kostenHandwerker: kosten(Steuerbereich.handwerker),
          zaehlt: zaehlt,
          parameter: parameter,
        );

    final List<Erklaerungsschaetzung> erklaerungen;
    if (form.zweiErklaerungen) {
      final (ertraege1, ertraege2) = kapitalAufteilen(
        haushalt: haushalt.kapitalertraege,
        person1: person1.kapitalertraege,
        person2: person2.kapitalertraege,
      );
      final (steuer1, steuer2) = kapitalAufteilen(
        haushalt: haushalt.einbehalteneKapitalertragsteuer,
        person1: person1.kapitalertragsteuer,
        person2: person2.kapitalertragsteuer,
      );
      bool traegt(Personenangaben angaben, Belegperson wer) => angaben.traegtErklaerung(
            jahr,
            hatWirksamenBeleg: auswertung.hatWirksamenBeleg(wer),
          );
      final traegt1 = traegt(person1, Belegperson.person1);
      final traegt2 = traegt(person2, Belegperson.person2);
      // Hat keine Person eigene Angaben, zählen beide.
      final keine = !traegt1 && !traegt2;
      erklaerungen = [
        erklaerung(
          Belegperson.person1,
          kapitalertraege: ertraege1,
          kapitalertragsteuer: steuer1,
          kosten: belegeFuer(auswertung, Belegperson.person1, form),
          zaehlt: traegt1 || keine,
        ),
        erklaerung(
          Belegperson.person2,
          kapitalertraege: ertraege2,
          kapitalertragsteuer: steuer2,
          kosten: belegeFuer(auswertung, Belegperson.person2, form),
          zaehlt: traegt2 || keine,
        ),
      ];
    } else {
      erklaerungen = [
        erklaerung(
          Belegperson.gemeinsam,
          kapitalertraege: haushalt.kapitalertraege,
          kapitalertragsteuer: haushalt.einbehalteneKapitalertragsteuer,
          // Die gemeinsame Erklärung rechnet mit der Summe aller Belege, nicht
          // mit wieder addierten Hälften.
          kosten: form == Steuerform.zusammen
              ? auswertung.summe
              : belegeFuer(auswertung, Belegperson.person1, form),
          zaehlt: true,
        ),
      ];
    }
    return Steuerschaetzung._(
      haushalt: haushalt,
      parameter: parameter,
      person1: ergebnis1,
      person2: ergebnis2,
      belege: auswertung,
      erklaerungen: List.unmodifiable(erklaerungen),
    );
  }

  final Haushaltsangaben haushalt;
  final Parametersatz parameter;
  final Personenergebnis person1;
  final Personenergebnis person2;

  /// Die Belege des Steuerjahres.
  final Belegauswertung belege;

  /// Die Erklärungen des Jahres: eine, oder je eine für Person 1 und Person 2.
  final List<Erklaerungsschaetzung> erklaerungen;

  /// Die Erklärungen, aus denen die Werte des Jahres bestehen.
  List<Erklaerungsschaetzung> get zaehlende => [
        for (final e in erklaerungen)
          if (e.zaehlt) e,
      ];

  int get steuerjahr => haushalt.steuerjahr;

  Steuerform get form => haushalt.form;

  bool get _zusammen => haushalt.zusammenveranlagung;

  /// Die Erklärung, die dieser [person] gehört. Eine einzige Erklärung gehört
  /// „Gemeinsam“, für Person 1 und Person 2 gibt es dann keine eigene.
  Erklaerungsschaetzung? erklaerungVon(Belegperson person) {
    for (final e in erklaerungen) {
      if (e.schluessel.person == person) return e;
    }
    return null;
  }

  /// Die Erklärung, in die die Angaben dieser Person eingehen.
  Erklaerungsschaetzung? _erklaerungMit(Personenergebnis person) {
    for (final e in erklaerungen) {
      if (e.personen.any((p) => identical(p, person))) return e;
    }
    return null;
  }

  /// Irgendeine rechnende Person hat im Jahr Lohn, Rente oder Lohnersatz.
  bool get jahrHatEinkuenfte =>
      erklaerungen.any((e) => e.personen.any((p) => p.angaben._hatEinkuenfte(steuerjahr)));

  /// Eine zählende Erklärung beruht auf vorläufigem Lohn.
  bool get vorlaeufig => zaehlende.any((e) => e.vorlaeufig);

  /// Was wegfällt, weil genau eine von zwei Erklärungen nicht zählt; `null`,
  /// wenn beide zählen oder es nichts zu teilen gibt.
  VerfallendeBetraege? get verfallend {
    for (final e in erklaerungen) {
      if (e.zaehlt) continue;
      final person = e.schluessel.person;
      // Eigene wirksame Belege hat sie nicht, sonst würde ihre Erklärung zählen.
      final anteilBelege =
          summeAufCent(Steuerbereich.wirksame.map(belegeFuer(belege, person, form)));
      if (anteilBelege == 0 && e.kapitalertraege == 0 && e.einbehalteneKapitalertragsteuer == 0) {
        return null;
      }
      return (
        person: person,
        belege: anteilBelege,
        kapitalertraege: e.kapitalertraege,
        kapitalertragsteuer: e.einbehalteneKapitalertragsteuer,
      );
    }
    return null;
  }

  /// Für Person 2 gibt es Angaben, die nicht zählen, weil nur eine Person eine
  /// Erklärung abgibt.
  bool get person2Uebergangen =>
      form == Steuerform.allein &&
      person2.angaben.hatIrgendeineAngabe(
        steuerjahr,
        hatBeleg: belege.hatBeleg(Belegperson.person2),
      );

  /// Die eigenen Belege von Person 2, die deshalb nicht zählen; ohne die reinen
  /// Info-Kategorien, die auch sonst nirgends eingehen.
  double get uebergangeneBelege => form != Steuerform.allein
      ? 0
      : summeAufCent([
          for (final bereich in Steuerbereich.wirksame)
            belege.summeVon(bereich, Belegperson.person2),
        ]);

  /// Ein Geldwert des Jahres aus seinen Erklärungen.
  double _jahreswert(double Function(Erklaerungsschaetzung erklaerung) wert) =>
      form.zweiErklaerungen ? summeAufCent(zaehlende.map(wert)) : wert(erklaerungen.single);

  /// Summe einer Zeile über die Personen der zählenden Erklärungen (Spalte
  /// „Haushalt“).
  double summe(double Function(Personenergebnis person) wert) =>
      zaehlende.map((e) => e.summe(wert)).reduce((a, b) => a + b);

  // 4. Kapitalerträge.

  /// Die eingerechneten Kapitalerträge. Bei zwei Erklärungen können sie vom
  /// Betrag des Haushalts abweichen.
  double get kapitalertraege => _jahreswert((e) => e.kapitalertraege);

  /// Die eingerechnete, schon einbehaltene Kapitalertragsteuer.
  double get einbehalteneKapitalertragsteuer =>
      _jahreswert((e) => e.einbehalteneKapitalertragsteuer);

  double get sparerPauschbetrag => _jahreswert((e) => e.sparerPauschbetrag);

  double get steuerpflichtigeKapitalertraege =>
      _jahreswert((e) => e.steuerpflichtigeKapitalertraege);

  /// 25 % Abgeltungsteuer, ohne Solidaritätszuschlag und Kirchensteuer.
  double get abgeltungsteuer => _jahreswert((e) => e.abgeltungsteuer);

  // 5. bis 8. Einkünfte und Abzüge.
  double get summeEinkuenfte => _jahreswert((e) => e.summeEinkuenfte);

  double get sonderausgaben => _jahreswert((e) => e.sonderausgaben);

  double get aussergewoehnlicheBelastungen => _jahreswert((e) => e.aussergewoehnlicheBelastungen);

  /// Der Teil der Belastungen, der selbst zu tragen ist – gestaffelt nach
  /// Einkünften, Familienstand und Kinderzahl (§ 33 EStG).
  double get zumutbareBelastung => _jahreswert((e) => e.zumutbareBelastung);

  double get abziehbareBelastungen => _jahreswert((e) => e.abziehbareBelastungen);

  // 9. Steuerberechnung.
  double get zuVersteuerndesEinkommen => _jahreswert((e) => e.zuVersteuerndesEinkommen);

  /// Zu versteuerndes Einkommen einer Person: das ihrer Erklärung, 0 ohne
  /// Erklärung. Bei der gemeinsamen Erklärung ein Teilwert wie in der
  /// Finanzmappe, mit der Hälfte der abziehbaren Belastungen.
  double zuVersteuerndesEinkommenVon(Personenergebnis person) => _zusammen
      ? math.max(0, person.summeEinkuenfte - person.sonderausgaben - abziehbareBelastungen / 2)
      : _erklaerungMit(person)?.zuVersteuerndesEinkommen ?? 0;

  /// Einkommensteuer einer Person nach dem Grundtarif.
  int einkommensteuerVon(Personenergebnis person) =>
      einkommensteuerGrundtarif(zuVersteuerndesEinkommenVon(person), parameter);

  /// Splittingtarif bei Zusammenveranlagung, sonst Grundtarif je Erklärung.
  int get einkommensteuerTarif =>
      zaehlende.map((e) => e.einkommensteuerTarif).reduce((a, b) => a + b);

  /// Ermäßigung für haushaltsnahe Dienstleistungen und Handwerkerleistungen.
  double get ermaessigung35a => _jahreswert((e) => e.ermaessigung35a);

  double get festzusetzendeSteuer => _jahreswert((e) => e.festzusetzendeSteuer);

  /// Null bis zur Freigrenze, darüber die Milderungszone.
  double get solidaritaetszuschlag => _jahreswert((e) => e.solidaritaetszuschlag);

  /// Vereinfacht nach dem Anteil der Kirchenmitglieder an den Einkünften einer
  /// Erklärung.
  double get kirchensteuer => _jahreswert((e) => e.kirchensteuer);

  double get steuerGesamt => _jahreswert((e) => e.steuerGesamt);

  /// Lohnsteuer, Solidaritätszuschlag und Kirchensteuer vom Lohn.
  double get bereitsGezahlt => _jahreswert((e) => e.bereitsGezahlt);

  double get ergebnisEinkommensteuer => _jahreswert((e) => e.ergebnisEinkommensteuer);

  double get ergebnisKapital => _jahreswert((e) => e.ergebnisKapital);

  /// Voraussichtliche Erstattung (+) oder Nachzahlung (–).
  double get erstattung => _jahreswert((e) => e.erstattung);

  double get durchschnittssteuersatz =>
      zuVersteuerndesEinkommen == 0 ? 0 : festzusetzendeSteuer / zuVersteuerndesEinkommen;
}
