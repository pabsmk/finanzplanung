import '../../core/excel/datum.dart';
import '../haushaltsbuch/istsummen.dart';
import '../posten/monatswert.dart';

/// Wiederkehrende Einnahme oder Ausgabe mit ihrem Monatswert.
typedef PlanPosten = ({double monatlich, DateTime? beginn, DateTime? ende});

/// Vertrag mit Monatswert; gekündigte Verträge tragen den Monatswert 0.
typedef PlanVertrag = ({double monatlich, DateTime? beginn, DateTime? ende});

/// Kredit mit vereinbarter Rate und planmäßiger Laufzeit.
typedef PlanKredit = ({double monatsrate, DateTime ersteRate, DateTime letzteRate});

/// Einmalige Abrechnung (tblAbrechnungen): Guthaben positiv, Nachzahlung negativ.
typedef Abrechnung = ({DateTime? faelligAm, double betrag, bool beruecksichtigen});

/// Zahlung auf einen Vertrag oder Kredit (tblZahlungen).
typedef Zahlung = ({DateTime datum, double betrag});

/// Eine Monatsspalte des Jahresplans.
class JahresplanMonat {
  const JahresplanMonat({
    required this.monat,
    required this.einnahmen,
    required this.laufendeAusgaben,
    required this.vertraege,
    required this.kreditraten,
    required this.abrechnungen,
    required this.kontostand,
    required this.istEinnahmen,
    required this.istAusgaben,
    required this.abweichungEinnahmen,
    required this.abweichungAusgaben,
  });

  /// Erster Tag des Monats.
  final DateTime monat;
  final double einnahmen;
  final double laufendeAusgaben;
  final double vertraege;
  final double kreditraten;

  /// Guthaben (+) und Nachzahlungen (–), die in diesem Monat fällig sind.
  final double abrechnungen;

  /// Anfangssaldo plus alle Salden bis einschließlich dieses Monats.
  final double kontostand;
  final double istEinnahmen;

  /// Buchungen des Haushaltsbuchs plus Zahlungen auf Verträge und Kredite.
  final double istAusgaben;

  /// Ist-Einnahmen minus geplante Einnahmen; `null` in Monaten ohne Buchungen.
  final double? abweichungEinnahmen;

  /// Ist-Ausgaben minus geplante Ausgaben; `null` in Monaten ohne Buchung im
  /// Haushaltsbuch, weil der Vergleich dort nichts aussagt.
  final double? abweichungAusgaben;

  double get ausgabenGesamt => laufendeAusgaben + vertraege + kreditraten;

  /// Frei verfügbar: Einnahmen minus Ausgaben plus Abrechnungen.
  double get saldo => einnahmen - ausgabenGesamt + abrechnungen;
  double get istSaldo => istEinnahmen - istAusgaben;
}

/// 12-Monats-Cashflow eines Planjahres, Plan und Ist (Blatt Jahresplan).
class Jahresplan {
  const Jahresplan({required this.jahr, required this.anfangssaldo, required this.monate});

  final int jahr;
  final double anfangssaldo;

  /// Januar bis Dezember.
  final List<JahresplanMonat> monate;

  /// Jahressumme einer Zeile, z. B. `summe((m) => m.einnahmen)`.
  double summe(double Function(JahresplanMonat monat) wert) =>
      monate.fold(0, (summe, m) => summe + wert(m));

  double get kontostandJahresende => monate.last.kontostand;

  /// Anteil des Saldos an den Einnahmen (Dashboard: „Sparquote“).
  double get sparquote {
    final einnahmen = summe((m) => m.einnahmen);
    return einnahmen == 0 ? 0 : summe((m) => m.saldo) / einnahmen;
  }

  /// Summe der Monatswerte, die nicht `null` sind; `null`, wenn kein Monat
  /// einen Wert hat. Summiert werden die ungerundeten Werte.
  double? get abweichungEinnahmen {
    final werte = [for (final m in monate) ?m.abweichungEinnahmen];
    return werte.isEmpty ? null : werte.fold<double>(0, (summe, w) => summe + w);
  }

  /// Summe der Abweichungen aller Monate mit Buchungen; `null`, wenn es
  /// keinen solchen Monat gibt.
  double? get abweichungAusgaben {
    final werte = [for (final m in monate) ?m.abweichungAusgaben];
    return werte.isEmpty ? null : werte.fold<double>(0, (summe, w) => summe + w);
  }
}

/// Berechnet den Jahresplan für [planjahr].
///
/// Der Plan verteilt jährliche und vierteljährliche Beträge gleichmäßig auf
/// die Monate (Monatswerte). Abrechnungen zählen im Monat ihrer Fälligkeit –
/// in jedem Monat; die Finanzmappe wertet sie wegen eines Formelfehlers nur
/// im Januar, Juni und November aus.
Jahresplan berechneJahresplan({
  required int planjahr,
  required double anfangssaldo,
  Iterable<PlanPosten> einnahmen = const [],
  Iterable<PlanPosten> ausgaben = const [],
  Iterable<PlanVertrag> vertraege = const [],
  Iterable<PlanKredit> kredite = const [],
  Iterable<Abrechnung> abrechnungen = const [],
  Iterable<Buchung> buchungen = const [],
  Iterable<Zahlung> zahlungen = const [],
}) {
  double postenImMonat(Iterable<PlanPosten> posten, DateTime monat) => posten
      .where((p) => aktivImMonat(beginn: p.beginn, ende: p.ende, monat: monat))
      .fold(0, (summe, p) => summe + p.monatlich);

  final monate = <JahresplanMonat>[];
  var kontostand = anfangssaldo;
  for (var m = 1; m <= 12; m++) {
    final erster = DateTime.utc(planjahr, m);
    final letzter = eomonth(erster);

    // Verträge zählen vom Monat ihres Beginns bis zum Monat ihres Endes; fehlt
    // eines davon, nach dieser Seite unbegrenzt.
    final vertragssumme = vertraege
        .where((v) => aktivImMonat(beginn: v.beginn, ende: v.ende, monat: erster))
        .fold<double>(0, (summe, v) => summe + v.monatlich);
    // Kreditraten zählen von der ersten bis zur planmäßig letzten Rate.
    final kreditsumme = kredite
        .where((k) => !k.ersteRate.isAfter(letzter) && !k.letzteRate.isBefore(erster))
        .fold<double>(0, (summe, k) => summe + k.monatsrate);
    final abrechnungssumme = abrechnungen
        .where((a) => a.beruecksichtigen && a.faelligAm != null && imMonat(a.faelligAm!, erster))
        .fold<double>(0, (summe, a) => summe + a.betrag);

    final buchungenImMonat = buchungen.where((b) => imMonat(b.datum, erster)).toList();
    final ist = istSumme(
      buchungenImMonat,
      weitereAusgaben: zahlungen.where((z) => imMonat(z.datum, erster)).map((z) => z.betrag),
    );

    final planEinnahmen = postenImMonat(einnahmen, erster);
    final planAusgaben = postenImMonat(ausgaben, erster);
    final ausgabenGesamt = planAusgaben + vertragssumme + kreditsumme;
    kontostand += planEinnahmen - ausgabenGesamt + abrechnungssumme;

    monate.add(JahresplanMonat(
      monat: erster,
      einnahmen: planEinnahmen,
      laufendeAusgaben: planAusgaben,
      vertraege: vertragssumme,
      kreditraten: kreditsumme,
      abrechnungen: abrechnungssumme,
      kontostand: kontostand,
      istEinnahmen: ist.einnahmen,
      istAusgaben: ist.ausgaben,
      abweichungEinnahmen: buchungenImMonat.isEmpty ? null : ist.einnahmen - planEinnahmen,
      abweichungAusgaben: buchungenImMonat.isEmpty ? null : ist.ausgaben - ausgabenGesamt,
    ));
  }
  return Jahresplan(jahr: planjahr, anfangssaldo: anfangssaldo, monate: monate);
}

/// Vorschau auf das Jahr nach [plan]: beginnt mit dessen geplantem Kontostand
/// am 31.12. und rechnet nur den Plan – Buchungen und Zahlungen gehören zu
/// einem Jahr, das noch nicht geplant wird.
Jahresplan berechneFolgejahr({
  required Jahresplan plan,
  Iterable<PlanPosten> einnahmen = const [],
  Iterable<PlanPosten> ausgaben = const [],
  Iterable<PlanVertrag> vertraege = const [],
  Iterable<PlanKredit> kredite = const [],
  Iterable<Abrechnung> abrechnungen = const [],
}) =>
    berechneJahresplan(
      planjahr: plan.jahr + 1,
      anfangssaldo: plan.kontostandJahresende,
      einnahmen: einnahmen,
      ausgaben: ausgaben,
      vertraege: vertraege,
      kredite: kredite,
      abrechnungen: abrechnungen,
    );
