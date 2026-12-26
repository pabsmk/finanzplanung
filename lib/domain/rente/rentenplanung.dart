import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/finanzmathe.dart';
import '../../core/excel/runden.dart';
import '../parameter/parametersatz.dart';
import 'rente.dart' as rente;

/// Annahmen für die Versorgungslücke, solange nichts anderes eingetragen ist.
const vorgabeRentendauerJahre = 25;
const vorgabeRendite = 0.03;

/// Eingaben einer Person für die Rentenplanung: Geburtsdatum und Status aus
/// tblPersonen, alles Weitere aus den blauen Zellen des Blatts Rente.
class Renteneingaben {
  const Renteneingaben({
    this.geburtsdatum,
    this.elterneigenschaft,
    this.status = 'Arbeitnehmer',
    this.abweichenderRentenbeginn,
    this.gesetzlicheRente = 0,
    this.betriebsrente = 0,
    this.privateRente = 0,
    this.wunscheinkommen = 0,
    this.rentendauerJahre = vorgabeRentendauerJahre,
    this.rendite = vorgabeRendite,
    this.angespart = 0,
  });

  final DateTime? geburtsdatum;

  /// Ob die Person Kinder hat oder hatte; `null` heißt: nicht angegeben.
  final bool? elterneigenschaft;
  final String status;

  /// Z. B. Rente mit 63; `null`: Beginn der Regelaltersrente (Rente!C13).
  final DateTime? abweichenderRentenbeginn;

  /// Monatsrenten, brutto (Rente!C18:C20).
  final double gesetzlicheRente;
  final double betriebsrente;
  final double privateRente;

  /// Gewünschtes Einkommen im Alter pro Monat (Rente!C30).
  final double wunscheinkommen;

  /// Planungshorizont der Rente in Jahren (Rente!C32).
  final int rentendauerJahre;

  /// Rendite pro Jahr in der Anspar- und Entnahmephase, 0,03 = 3 % (Rente!C33).
  final double rendite;

  /// Bereits für die Rente angespart, Wert heute (Rente!C35).
  final double angespart;

  /// Ob für die Person eine Rente, ein Wunscheinkommen oder Erspartes
  /// eingetragen ist.
  bool get hatAngaben =>
      gesetzlicheRente > 0 ||
      betriebsrente > 0 ||
      privateRente > 0 ||
      wunscheinkommen > 0 ||
      angespart > 0;
}

/// Was die Aktivrente für eine Person bedeutet (Rente!C39).
enum Aktivrentenstand {
  /// Regelaltersgrenze erreicht und als „Rentner mit Job“ beschäftigt: Der
  /// Arbeitslohn bleibt bis zur Grenze steuerfrei.
  genutzt,

  /// Regelaltersgrenze erreicht, aber ohne Beschäftigung.
  moeglich,

  /// Die Regelaltersgrenze ist noch nicht erreicht.
  spaeter,
}

/// Die Rentenplanung einer Person zum Stichtag (Blatt Rente, Spalte C oder D).
class Rentenperson {
  const Rentenperson(
    this.angaben, {
    required this.stichtag,
    required this.kinder,
    required this.parameter,
  });

  final Renteneingaben angaben;
  final DateTime stichtag;

  /// Kinder mit Kindergeld. Für den Pflegebeitrag zählen sie nur, solange die
  /// Person nichts dazu angegeben hat.
  final int kinder;
  final Parametersatz parameter;

  /// Regelaltersgrenze in Monaten (Rente!C10); `null` ohne Geburtsdatum.
  int? get regelaltersgrenze {
    final geburtsdatum = angaben.geburtsdatum;
    return geburtsdatum == null ? null : rente.regelaltersgrenzeMonate(geburtsdatum);
  }

  /// Beginn der Regelaltersrente (Rente!C12).
  DateTime? get regelaltersrente {
    final geburtsdatum = angaben.geburtsdatum;
    return geburtsdatum == null ? null : rente.regelaltersrenteAb(geburtsdatum);
  }

  /// Der angesetzte Rentenbeginn (Rente!C14): der abweichende, sonst der der
  /// Regelaltersrente.
  DateTime? get rentenbeginn => angaben.abweichenderRentenbeginn ?? regelaltersrente;

  /// Ob die Rente am Stichtag läuft (Rente!C15, „in Rente“).
  bool get inRente {
    final beginn = rentenbeginn;
    return beginn != null && !beginn.isAfter(stichtag);
  }

  /// Jahre bis zum Rentenbeginn auf eine Nachkommastelle (Rente!C15); `null`
  /// ohne Rentenbeginn und sobald die Rente läuft.
  double? get jahreBisRentenbeginn {
    final beginn = rentenbeginn;
    return beginn == null || inRente ? null : round(yearfrac(stichtag, beginn), 1);
  }

  /// Volle Monate bis zum Rentenbeginn (Rente!C16); 0, sobald die Rente
  /// läuft, und ohne Rentenbeginn.
  int get monateBisRentenbeginn {
    final beginn = rentenbeginn;
    return beginn == null || inRente ? 0 : datedifMonate(stichtag, beginn);
  }

  /// Summe der drei Monatsrenten, brutto.
  double get renteBrutto => angaben.gesetzlicheRente + angaben.betriebsrente + angaben.privateRente;

  /// Beitrag zur Krankenversicherung auf die gesetzliche Rente, negativ
  /// (Rente!C21).
  double get krankenversicherung =>
      rente.krankenversicherungRentner(angaben.gesetzlicheRente, parameter);

  /// Warum der Pflegebeitrag mit oder ohne Zuschlag für Kinderlose rechnet.
  rente.Pflegebeitragsgrund get pflegebeitragsgrund => rente.pflegebeitragsgrund(
        elterneigenschaft: angaben.elterneigenschaft,
        kinder: kinder,
        geburtsdatum: angaben.geburtsdatum,
      );

  /// Satz der Pflegeversicherung, der für die Person gilt, 0,036 = 3,6 %.
  double get pflegebeitragssatz => rente.pflegebeitragssatz(pflegebeitragsgrund, parameter);

  /// Beitrag zur Pflegeversicherung auf die gesetzliche Rente, negativ
  /// (Rente!C22).
  double get pflegeversicherung =>
      rente.pflegebeitragRentner(angaben.gesetzlicheRente, parameter, pflegebeitragsgrund);

  /// Rente netto vor Steuern (Rente!C23). Beiträge auf die Betriebsrente
  /// bleiben wie in der Mappe unberücksichtigt.
  double get renteNetto => renteBrutto + krankenversicherung + pflegeversicherung;

  /// Jahr des Rentenbeginns (Rente!C25).
  int? get jahrRentenbeginn => rentenbeginn?.year;

  /// Besteuerungsanteil der gesetzlichen Rente (Rente!C26); gilt lebenslang
  /// ab dem Rentenbeginn.
  double? get besteuerungsanteil {
    final jahr = jahrRentenbeginn;
    return jahr == null ? null : rente.besteuerungsanteil(jahr);
  }

  /// Steuerpflichtiger Teil der gesetzlichen Rente pro Jahr (Rente!C27).
  double get steuerpflichtigerTeil {
    final anteil = besteuerungsanteil;
    return anteil == null ? 0 : round(angaben.gesetzlicheRente * 12 * anteil);
  }

  /// Rentenfreibetrag pro Jahr (Rente!C28); er bleibt fest, spätere
  /// Rentenerhöhungen sind voll steuerpflichtig.
  double get rentenfreibetrag => angaben.gesetzlicheRente * 12 - steuerpflichtigerTeil;

  /// Was der Netto-Rente zum Wunscheinkommen fehlt, pro Monat (Rente!C31).
  double get luecke => math.max(0.0, angaben.wunscheinkommen - renteNetto);

  /// Teil des Wunscheinkommens, den die Netto-Rente deckt, pro Monat.
  double get gedeckt => angaben.wunscheinkommen - luecke;

  /// Anteil des Wunscheinkommens, den die Netto-Rente deckt, höchstens 1;
  /// `null` ohne Wunscheinkommen.
  double? get deckung => angaben.wunscheinkommen <= 0
      ? null
      : (renteNetto / angaben.wunscheinkommen).clamp(0, 1).toDouble();

  /// Kapital, das zum Rentenbeginn die Lücke über die Rentendauer schließt
  /// (Rente!C34): der Barwert der Lücke.
  double get kapitalbedarf => luecke == 0
      ? 0
      : pv(angaben.rendite / 12, angaben.rentendauerJahre * 12, -luecke);

  /// Sparrate pro Monat, mit der das Ersparte bis zum Rentenbeginn auf den
  /// Kapitalbedarf wächst (Rente!C36); `null`, sobald die Rente läuft – dann
  /// lässt sich nichts mehr ansparen.
  double? get sparrate {
    final monate = monateBisRentenbeginn;
    if (monate == 0) return null;
    return math.max(0.0, -pmt(angaben.rendite / 12, monate, -angaben.angespart, kapitalbedarf));
  }

  /// Ob die Regelaltersgrenze am Stichtag erreicht ist (Rente!C38); `null`
  /// ohne Geburtsdatum.
  bool? get regelaltersgrenzeErreicht {
    final ab = regelaltersrente;
    return ab == null ? null : !ab.isAfter(stichtag);
  }

  /// Stand der Aktivrente (Rente!C39); `null` ohne Geburtsdatum.
  Aktivrentenstand? get aktivrente => switch (regelaltersgrenzeErreicht) {
        null => null,
        false => Aktivrentenstand.spaeter,
        true => angaben.status == rente.statusRentnerMitJob
            ? Aktivrentenstand.genutzt
            : Aktivrentenstand.moeglich,
      };
}

/// Die Rentenplanung des Haushalts (Blatt Rente).
class Rentenplanung {
  const Rentenplanung({required this.person1, required this.person2});

  factory Rentenplanung.berechne({
    required Renteneingaben person1,
    required Renteneingaben person2,
    required DateTime stichtag,
    required int kinder,
    required Parametersatz parameter,
  }) =>
      Rentenplanung(
        person1: Rentenperson(person1, stichtag: stichtag, kinder: kinder, parameter: parameter),
        person2: Rentenperson(person2, stichtag: stichtag, kinder: kinder, parameter: parameter),
      );

  final Rentenperson person1;
  final Rentenperson person2;

  DateTime get stichtag => person1.stichtag;
  Parametersatz get parameter => person1.parameter;

  /// Summe eines Werts über beide Personen (Spalte „Haushalt“).
  double summe(double Function(Rentenperson person) wert) => wert(person1) + wert(person2);

  /// Rente netto vor Steuern, pro Monat (Rente!E23).
  double get renteNetto => summe((p) => p.renteNetto);

  /// Gewünschtes Einkommen im Alter, pro Monat (Rente!E30).
  double get wunscheinkommen => summe((p) => p.angaben.wunscheinkommen);

  /// Versorgungslücke pro Monat (Rente!E31). Jede Person zählt für sich: Ein
  /// Überschuss der einen gleicht die Lücke der anderen nicht aus.
  double get luecke => summe((p) => p.luecke);

  /// Teil des Wunscheinkommens, den die Netto-Renten decken, pro Monat. Wie
  /// bei der Lücke zählt jede Person für sich.
  double get gedeckt => wunscheinkommen - luecke;

  /// Anteil des Wunscheinkommens, den die Netto-Renten decken; `null` ohne
  /// Wunscheinkommen.
  double? get deckung => wunscheinkommen <= 0 ? null : gedeckt / wunscheinkommen;

  /// Kapitalbedarf zum Rentenbeginn (Rente!E34).
  double get kapitalbedarf => summe((p) => p.kapitalbedarf);

  /// Bereits für die Rente angespart (Rente!E35).
  double get angespart => summe((p) => p.angaben.angespart);

  /// Nötige Sparrate pro Monat (Rente!E36); wer in Rente ist, zählt nicht.
  double get sparrate => summe((p) => p.sparrate ?? 0);

  /// Arbeitslohn, der mit der Aktivrente pro Monat steuerfrei bleibt.
  double get aktivrenteMonat => parameter.wert('P_Aktivrente') / 12;

  /// Ob für eine der Personen etwas eingetragen ist – ohne Angaben sagt die
  /// Planung nichts aus.
  bool get hatAngaben => person1.angaben.hatAngaben || person2.angaben.hatAngaben;
}
