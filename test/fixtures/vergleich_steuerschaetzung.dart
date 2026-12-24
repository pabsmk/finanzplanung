// Eingefrorene Rechnung für den Vergleich; nicht anpassen.
import 'dart:math' as math;

import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/excel/runden.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rente.dart' as rente;
import 'package:finanzplanung/domain/rente/rentenverlauf.dart';
import 'vergleich_einkommensteuer.dart';
import 'vergleich_steuerbelege.dart';

/// Was eine Person für das Steuerjahr angibt: Werte der
/// Lohnsteuerbescheinigung, Wege zur Arbeit und ihre Renten.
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
}

/// Was für den ganzen Haushalt gilt.
class Haushaltsangaben {
  const Haushaltsangaben({
    required this.steuerjahr,
    this.zusammenveranlagung = true,
    this.kinder = 0,
    this.kapitalertraege = 0,
    this.einbehalteneKapitalertragsteuer = 0,
  });

  final int steuerjahr;
  final bool zusammenveranlagung;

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
  /// Belegen eines Bereichs.
  factory Personenergebnis.berechne({
    required Personenangaben angaben,
    required double Function(Steuerbereich bereich) belege,
    required Parametersatz parameter,
    required int steuerjahr,
    required int kinder,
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
    final monate = beginn == null || beginn.isAfter(jahresende)
        ? 0
        : beginn.year < steuerjahr
            ? 12
            : 13 - beginn.month;
    // Jeder Rentenmonat zählt mit dem Betrag, der in ihm gilt. Ohne Anpassung
    // ist das wie in der Mappe „Monatsrente × Rentenmonate“.
    final verlauf = a.rentenverlauf;
    final abschnitte = monate == 0
        ? const <Rentenabschnitt>[]
        : verlauf.abschnitte(steuerjahr, abMonat: 13 - monate);
    final gesetzlich = jahressumme(abschnitte, (b) => b.gesetzlich);
    final anteil = monate == 0 ? null : rente.besteuerungsanteil(beginn!.year);
    final bescheid = a.rentenfreibetragBescheid ?? 0;
    // Der Freibetrag steht mit der Jahresrente des Jahres nach dem Rentenbeginn
    // fest (§ 22 EStG); spätere Anpassungen sind voll steuerpflichtig.
    final festjahr = beginn == null ? steuerjahr : beginn.year + 1;
    final grundlageFreibetrag = steuerjahr <= festjahr
        ? gesetzlich
        : jahressumme(verlauf.abschnitte(festjahr), (b) => b.gesetzlich);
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
      p.wert('P_KBMax') * kinder / 2,
    );
    final schulgeld = math.min(
      belege(Steuerbereich.schulgeld) * p.wert('P_SchulQuote'),
      p.wert('P_SchulMax') * kinder / 2,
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
class Steuerschaetzung {
  Steuerschaetzung._({
    required this.haushalt,
    required this.parameter,
    required this.person1,
    required this.person2,
    required this.belege,
  });

  factory Steuerschaetzung.berechne({
    required Haushaltsangaben haushalt,
    required Personenangaben person1,
    required Personenangaben person2,
    required Iterable<Steuerbeleg> belege,
    required Parametersatz parameter,
  }) {
    final auswertung = Belegauswertung(belege, haushalt.steuerjahr);
    Personenergebnis person(Personenangaben angaben, Belegperson wer) => Personenergebnis.berechne(
          angaben: angaben,
          belege: (bereich) => auswertung.anteil(bereich, wer),
          parameter: parameter,
          steuerjahr: haushalt.steuerjahr,
          kinder: haushalt.kinder,
        );
    return Steuerschaetzung._(
      haushalt: haushalt,
      parameter: parameter,
      person1: person(person1, Belegperson.person1),
      person2: person(person2, Belegperson.person2),
      belege: auswertung,
    );
  }

  final Haushaltsangaben haushalt;
  final Parametersatz parameter;
  final Personenergebnis person1;
  final Personenergebnis person2;

  /// Die Belege des Steuerjahres.
  final Belegauswertung belege;

  int get steuerjahr => haushalt.steuerjahr;

  bool get _zusammen => haushalt.zusammenveranlagung;

  /// Zwei Personen bei Zusammenveranlagung, sonst eine.
  int get _koepfe => _zusammen ? 2 : 1;

  /// Summe einer Zeile über beide Personen (Spalte „Haushalt“).
  double summe(double Function(Personenergebnis person) wert) => wert(person1) + wert(person2);

  // 4. Kapitalerträge.
  double get sparerPauschbetrag => parameter.wert('P_SparerPB') * _koepfe;

  double get steuerpflichtigeKapitalertraege =>
      math.max(0, haushalt.kapitalertraege - sparerPauschbetrag);

  /// 25 % Abgeltungsteuer, ohne Solidaritätszuschlag und Kirchensteuer.
  double get abgeltungsteuer =>
      round(steuerpflichtigeKapitalertraege * parameter.wert('P_Abgelt'), 2);

  // 5. bis 8. Einkünfte und Abzüge.
  double get summeEinkuenfte => summe((p) => p.summeEinkuenfte);

  double get sonderausgaben => summe((p) => p.sonderausgaben);

  double get aussergewoehnlicheBelastungen => summe((p) => p.aussergewoehnlicheBelastungen);

  /// Der Teil der Belastungen, den der Haushalt selbst tragen muss –
  /// gestaffelt nach Einkünften, Familienstand und Kinderzahl (§ 33 EStG).
  double get zumutbareBelastung {
    final einkuenfte = math.max(0.0, summeEinkuenfte);
    final saetze = haushalt.kinder >= 3
        ? const [1, 1, 2]
        : haushalt.kinder >= 1
            ? const [2, 3, 4]
            : _zusammen
                ? const [4, 5, 6]
                : const [5, 6, 7];
    final grenze1 = parameter.wert('P_ZB1');
    final grenze2 = parameter.wert('P_ZB2');
    return round(
      math.min(einkuenfte, grenze1) * saetze[0] / 100 +
          math.max(0, math.min(einkuenfte, grenze2) - grenze1) * saetze[1] / 100 +
          math.max(0, einkuenfte - grenze2) * saetze[2] / 100,
      0,
    );
  }

  double get abziehbareBelastungen =>
      math.max(0, aussergewoehnlicheBelastungen - zumutbareBelastung);

  // 9. Steuerberechnung.
  double get zuVersteuerndesEinkommen =>
      math.max(0, summeEinkuenfte - sonderausgaben - abziehbareBelastungen);

  /// Zu versteuerndes Einkommen einer Person – von Belang nur bei
  /// Einzelveranlagung; die Belastungen zählen je zur Hälfte.
  double zuVersteuerndesEinkommenVon(Personenergebnis person) =>
      math.max(0, person.summeEinkuenfte - person.sonderausgaben - abziehbareBelastungen / 2);

  /// Einkommensteuer einer Person nach dem Grundtarif.
  int einkommensteuerVon(Personenergebnis person) =>
      einkommensteuerGrundtarif(zuVersteuerndesEinkommenVon(person), parameter);

  /// Splittingtarif bei Zusammenveranlagung, sonst die Summe beider Personen.
  int get einkommensteuerTarif => _zusammen
      ? einkommensteuer(zuVersteuerndesEinkommen, parameter, zusammenveranlagung: true)
      : einkommensteuerVon(person1) + einkommensteuerVon(person2);

  /// Ermäßigung für haushaltsnahe Dienstleistungen und Handwerkerleistungen.
  double get ermaessigung35a => round(
        math.min(
              belege.summe(Steuerbereich.haushaltsnah) * parameter.wert('P_HHQuote'),
              parameter.wert('P_HHMax'),
            ) +
            math.min(
              belege.summe(Steuerbereich.handwerker) * parameter.wert('P_HWQuote'),
              parameter.wert('P_HWMax'),
            ),
        0,
      );

  double get festzusetzendeSteuer => math.max(0, einkommensteuerTarif - ermaessigung35a);

  /// Null bis zur Freigrenze, darüber die Milderungszone.
  double get solidaritaetszuschlag {
    final steuer = festzusetzendeSteuer;
    final freigrenze = parameter.wert('P_SoliFG') * _koepfe;
    if (steuer <= freigrenze) return 0;
    return round(
      math.min(
        steuer * parameter.wert('P_SoliSatz'),
        (steuer - freigrenze) * parameter.wert('P_SoliMild'),
      ),
      2,
    );
  }

  /// Vereinfacht nach dem Anteil der Kirchenmitglieder an den Einkünften.
  double get kirchensteuer {
    final einkuenfte = summeEinkuenfte;
    if (einkuenfte == 0) return 0;
    final mitglieder = summe((p) => p.angaben.kirchenmitglied ? p.summeEinkuenfte : 0);
    return round(festzusetzendeSteuer * parameter.wert('P_KiSt') * mitglieder / einkuenfte, 2);
  }

  double get steuerGesamt => festzusetzendeSteuer + solidaritaetszuschlag + kirchensteuer;

  /// Lohnsteuer, Solidaritätszuschlag und Kirchensteuer vom Lohn.
  double get bereitsGezahlt => summe((p) => p.bereitsGezahlt);

  double get ergebnisEinkommensteuer => bereitsGezahlt - steuerGesamt;

  double get ergebnisKapital => haushalt.einbehalteneKapitalertragsteuer - abgeltungsteuer;

  /// Voraussichtliche Erstattung (+) oder Nachzahlung (–).
  double get erstattung => ergebnisEinkommensteuer + ergebnisKapital;

  double get durchschnittssteuersatz =>
      zuVersteuerndesEinkommen == 0 ? 0 : festzusetzendeSteuer / zuVersteuerndesEinkommen;

  /// Pflicht zur Abgabe: bei Lohn und Renteneinkünften über 410 € oder ohne
  /// Lohn bei einem Einkommen über dem Grundfreibetrag.
  bool get pflichtveranlagung {
    final lohn = summe((p) => p.steuerpflichtigerLohn);
    return lohn > 0 && summe((p) => p.einkuenfteRente) > 410 ||
        lohn == 0 && zuVersteuerndesEinkommen > parameter.wert('P_GFB') * _koepfe;
  }

  /// Bei Pflicht der 31.07. des Folgejahres, freiwillig vier Jahre Zeit.
  DateTime get abgabefrist =>
      pflichtveranlagung ? datum(steuerjahr + 1, 7, 31) : datum(steuerjahr + 4, 12, 31);
}
