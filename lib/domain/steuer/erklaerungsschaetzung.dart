import 'dart:math' as math;

import '../../core/excel/runden.dart';
import '../parameter/parametersatz.dart';
import 'einkommensteuer.dart';
import 'erklaerung.dart';
import 'steuerschaetzung.dart';
import 'vorauszahlungen.dart' show Ratenanteil, Steuerbetraege;

/// Die Schätzung für genau eine Steuererklärung: gemeinsam für zwei Personen
/// oder vollständig für eine.
class Erklaerungsschaetzung {
  Erklaerungsschaetzung({
    required this.schluessel,
    required this.form,
    required this.personen,
    required this.kinder,
    required this.kapitalertraege,
    required this.einbehalteneKapitalertragsteuer,
    required this.kostenHaushaltsnah,
    required this.kostenHandwerker,
    required this.zaehlt,
    required this.parameter,
    this.vorauszahlungen = const Ratenanteil(),
  });

  /// Bei einer einzigen Erklärung im Jahr „Gemeinsam“.
  final Erklaerungsschluessel schluessel;
  final Steuerform form;

  /// Die Personen, deren Angaben eingehen – eine oder zwei.
  final List<Personenergebnis> personen;

  /// Kinder mit Kindergeld im Haushalt.
  final int kinder;

  /// Der Teil der Kapitalerträge und der einbehaltenen Steuer, der in dieser
  /// Erklärung zählt.
  final double kapitalertraege;
  final double einbehalteneKapitalertragsteuer;

  /// Kosten nach § 35a EStG, die in dieser Erklärung zählen.
  final double kostenHaushaltsnah;
  final double kostenHandwerker;

  /// Ob die Erklärung in die Werte des Jahres eingeht. Bei zwei Erklärungen
  /// nur, wenn die Person eigene Angaben hat – oder keine der beiden.
  final bool zaehlt;
  final Parametersatz parameter;

  /// Was dieser Erklärung an Vorauszahlungen angerechnet wird: die eigenen Raten
  /// und ihr Anteil an gemeinsamen.
  final Ratenanteil vorauszahlungen;

  /// Dieselbe Erklärung mit anderen Vorauszahlungen. Zu versteuerndes Einkommen
  /// und Steuer hängen davon nicht ab.
  Erklaerungsschaetzung mitRaten(Ratenanteil raten) => Erklaerungsschaetzung(
        schluessel: schluessel,
        form: form,
        personen: personen,
        kinder: kinder,
        kapitalertraege: kapitalertraege,
        einbehalteneKapitalertragsteuer: einbehalteneKapitalertragsteuer,
        kostenHaushaltsnah: kostenHaushaltsnah,
        kostenHandwerker: kostenHandwerker,
        zaehlt: zaehlt,
        parameter: parameter,
        vorauszahlungen: raten,
      );

  int get koepfe => personen.length;

  bool get _zusammen => koepfe == 2;

  /// Die Höchstbeträge nach § 35a gelten je Haushalt; bei zwei Erklärungen
  /// teilt die App sie je zur Hälfte – bei Verheirateten eine vorsichtige
  /// Annahme.
  double get anteilHoechstbetrag35a => form.zweiErklaerungen ? 0.5 : 1;

  /// Summe einer Zeile über die Personen der Erklärung.
  double summe(double Function(Personenergebnis person) wert) =>
      personen.map(wert).reduce((a, b) => a + b);

  /// Der Arbeitslohn einer Person beruht noch auf dem Vorjahr.
  bool get vorlaeufig =>
      personen.any((p) => p.angaben.lohnVorlaeufig && p.angaben.bruttolohn > 0);

  /// Im Steuerjahr fließen Arbeitslohn oder Rente.
  bool get hatLohnOderRente => personen.any((p) => p.angaben.bruttolohn > 0 || p.rentenImJahr > 0);

  // 4. Kapitalerträge.
  double get sparerPauschbetrag => parameter.wert('P_SparerPB') * koepfe;

  double get steuerpflichtigeKapitalertraege => math.max(0, kapitalertraege - sparerPauschbetrag);

  /// 25 % Abgeltungsteuer, ohne Solidaritätszuschlag und Kirchensteuer.
  double get abgeltungsteuer =>
      round(steuerpflichtigeKapitalertraege * parameter.wert('P_Abgelt'), 2);

  // 5. bis 8. Einkünfte und Abzüge.
  double get summeEinkuenfte => summe((p) => p.summeEinkuenfte);

  double get sonderausgaben => summe((p) => p.sonderausgaben);

  double get aussergewoehnlicheBelastungen => summe((p) => p.aussergewoehnlicheBelastungen);

  /// Der Teil der Belastungen, der selbst zu tragen ist – gestaffelt nach
  /// Einkünften, Familienstand und Kinderzahl (§ 33 EStG).
  double get zumutbareBelastung {
    final einkuenfte = math.max(0.0, summeEinkuenfte);
    final saetze = kinder >= 3
        ? const [1, 1, 2]
        : kinder >= 1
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

  /// Splittingtarif bei der gemeinsamen Erklärung, sonst Grundtarif.
  int get einkommensteuerTarif =>
      einkommensteuer(zuVersteuerndesEinkommen, parameter, zusammenveranlagung: _zusammen);

  /// Ermäßigung für haushaltsnahe Dienstleistungen und Handwerkerleistungen.
  double get ermaessigung35a => round(
        math.min(
              kostenHaushaltsnah * parameter.wert('P_HHQuote'),
              parameter.wert('P_HHMax') * anteilHoechstbetrag35a,
            ) +
            math.min(
              kostenHandwerker * parameter.wert('P_HWQuote'),
              parameter.wert('P_HWMax') * anteilHoechstbetrag35a,
            ),
        0,
      );

  double get festzusetzendeSteuer => math.max(0, einkommensteuerTarif - ermaessigung35a);

  /// Null bis zur Freigrenze, darüber die Milderungszone.
  double get solidaritaetszuschlag {
    final steuer = festzusetzendeSteuer;
    final freigrenze = parameter.wert('P_SoliFG') * koepfe;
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
  double get lohnabzug => summe((p) => p.bereitsGezahlt);

  /// Was je Steuerart nach Lohnabzug und [eigeneRaten] noch zu zahlen ist, nie
  /// unter 0 und auf den Cent; ohne Kapitalerträge.
  Steuerbetraege restschuld(Steuerbetraege eigeneRaten) {
    double rest(double steuer, double Function(Personenangaben a) abzug, double raten) =>
        round(math.max(0.0, steuer - summe((p) => abzug(p.angaben)) - raten), 2);
    return (
      einkommensteuer:
          rest(festzusetzendeSteuer, (a) => a.lohnsteuer, eigeneRaten.einkommensteuer),
      soli: rest(solidaritaetszuschlag, (a) => a.solidaritaetszuschlag, eigeneRaten.soli),
      kirchensteuer: rest(kirchensteuer, (a) => a.kirchensteuer, eigeneRaten.kirchensteuer),
    );
  }

  /// [lohnabzug] und die Vorauszahlungen, bezahlte wie geplante.
  double get bereitsGezahlt =>
      vorauszahlungen.leer ? lohnabzug : lohnabzug + vorauszahlungen.summe;

  double get ergebnisEinkommensteuer => bereitsGezahlt - steuerGesamt;

  double get ergebnisKapital => einbehalteneKapitalertragsteuer - abgeltungsteuer;

  /// Voraussichtliche Erstattung (+) oder Nachzahlung (–).
  double get erstattung => ergebnisEinkommensteuer + ergebnisKapital;

  double get durchschnittssteuersatz =>
      zuVersteuerndesEinkommen == 0 ? 0 : festzusetzendeSteuer / zuVersteuerndesEinkommen;
}

/// Ob keiner der neun Lohnbeträge eingetragen ist.
bool ohneLohnbetraege(Personenangaben angaben) => [
      angaben.bruttolohn,
      angaben.lohnsteuer,
      angaben.solidaritaetszuschlag,
      angaben.kirchensteuer,
      angaben.rvArbeitnehmer,
      angaben.rvArbeitgeber,
      angaben.krankenversicherung,
      angaben.pflegeversicherung,
      angaben.arbeitslosenversicherung,
    ].every((betrag) => betrag == 0);

/// Ob der Lohn des Vorjahres als vorläufiger Lohn angeboten wird: Im Steuerjahr
/// ist noch keiner der neun Lohnbeträge eingetragen, und das Vorjahr hat Lohn,
/// der nicht selbst schon vorläufig ist.
bool lohnUebernehmbar({required Personenangaben jahr, required Personenangaben? vorjahr}) =>
    vorjahr != null &&
    vorjahr.bruttolohn > 0 &&
    !vorjahr.lohnVorlaeufig &&
    ohneLohnbetraege(jahr);

/// Ob mit dem vorläufigen Lohn auch die Wege zur Arbeit aus dem Vorjahr kommen
/// dürfen: nur, wenn im Steuerjahr noch keine Angabe dazu steht.
bool wegeUebernehmbar(Personenangaben jahr) =>
    jahr.entfernungKm == 0 && jahr.arbeitstage == 0 && jahr.homeofficeTage == 0;
