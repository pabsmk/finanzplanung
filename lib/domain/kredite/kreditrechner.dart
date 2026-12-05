import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/finanzmathe.dart';
import '../../core/excel/runden.dart';

/// Eingaben eines Ratenkredits (Eingabespalten von tblKredite).
class Kredit {
  const Kredit({
    required this.name,
    required this.kreditsumme,
    required this.zinssatz,
    required this.laufzeitMonate,
    required this.ersteRate,
    this.erfasstAb,
  });

  final String name;
  final double kreditsumme;

  /// Sollzins pro Jahr als Anteil, z. B. `0.049` für 4,9 %.
  final double zinssatz;
  final int laufzeitMonate;
  final DateTime ersteRate;

  /// Ab diesem Datum werden tatsächliche Zahlungen mit dem Plan verglichen.
  /// Ohne Angabe gilt der Kredit als planmäßig bedient.
  final DateTime? erfasstAb;
}

/// Wer eine Zahlung geleistet hat (Spalte „Gezahlt von“ in tblZahlungen).
enum Zahler { person1, person2, gemeinsam }

/// Eine erfasste Zahlung auf einen Kredit (Zeile aus tblZahlungen).
class Kreditzahlung {
  const Kreditzahlung({
    required this.datum,
    required this.betrag,
    required this.sondertilgung,
    this.gezahltVon = Zahler.gemeinsam,
  });

  final DateTime datum;
  final double betrag;

  /// `true` für Zahlungsart „Sondertilgung“, `false` für „Kreditrate“.
  final bool sondertilgung;
  final Zahler gezahltVon;
}

enum KreditStatus { nochNichtGestartet, laeuft, abbezahlt }

enum Zahlungsstatus { keineErfassung, ratenFehlen, plangemaess, plangemaessMitSondertilgung }

/// Alle aus den Eingaben berechneten Spalten von tblKredite.
class KreditStand {
  const KreditStand({
    required this.monatsrate,
    required this.letzteRate,
    required this.bezahlteRaten,
    required this.offeneRaten,
    required this.restschuldPlan,
    required this.zinskostenGesamt,
    required this.status,
    required this.sollRaten,
    required this.sollBetrag,
    required this.istRaten,
    required this.sondertilgungen,
    required this.differenz,
    required this.restschuldIst,
    required this.getilgt,
    required this.voraussichtlichesEnde,
    required this.zahlungsstatus,
    required this.fehlendeRaten,
    required this.effektivzins,
    required this.zinsenNaechsteRate,
    required this.tilgungNaechsteRate,
    required this.zinsenBisher,
    required this.zinsenImPlanjahr,
    required this.tilgungImPlanjahr,
    required this.restzinsen,
  });

  final double monatsrate;
  final DateTime letzteRate;
  final int bezahlteRaten;
  final int offeneRaten;

  /// Restschuld, wenn genau nach Plan gezahlt wurde (Spalte „Restschuld“).
  final double restschuldPlan;
  final double zinskostenGesamt;
  final KreditStatus status;

  /// Seit [Kredit.erfasstAb] fällige Raten; `null` ohne Erfassung.
  final int? sollRaten;
  final double? sollBetrag;
  final double? istRaten;
  final double sondertilgungen;

  /// Gezahlte minus fällige Raten; negativ bei Rückstand.
  final double? differenz;

  /// Restschuld unter Berücksichtigung der tatsächlichen Zahlungen.
  final double restschuldIst;

  /// Getilgter Anteil der Kreditsumme (0..1).
  final double getilgt;
  final DateTime? voraussichtlichesEnde;
  final Zahlungsstatus zahlungsstatus;

  /// Anzahl rückständiger Raten bei [Zahlungsstatus.ratenFehlen], sonst 0.
  final int fehlendeRaten;
  final double effektivzins;
  final double zinsenNaechsteRate;
  final double tilgungNaechsteRate;
  final double zinsenBisher;
  final double zinsenImPlanjahr;
  final double tilgungImPlanjahr;
  final double restzinsen;
}

/// Berechnet den Stand eines Kredits zum [stichtag].
///
/// [zahlungen] sind die diesem Kredit zugeordneten Zahlungen. Die Formeln
/// folgen den berechneten Spalten von tblKredite in der Finanzmappe.
KreditStand berechneKredit(
  Kredit k, {
  required DateTime stichtag,
  required int planjahr,
  Iterable<Kreditzahlung> zahlungen = const [],
}) {
  final r = k.zinssatz / 12;
  final n = k.laufzeitMonate;
  final rate = pmt(r, n, -k.kreditsumme);
  final letzteRate = edate(k.ersteRate, n - 1);

  final bezahlt = stichtag.isBefore(k.ersteRate)
      ? 0
      : math.min(n, datedifMonate(k.ersteRate, stichtag) + 1);
  final offen = math.max(0, n - bezahlt);
  final restschuldPlan = offen == 0 ? 0.0 : -fv(r, bezahlt, -rate, k.kreditsumme);

  final status = offen == 0
      ? KreditStatus.abbezahlt
      : bezahlt == 0
          ? KreditStatus.nochNichtGestartet
          : KreditStatus.laeuft;

  final bisStichtag = zahlungen.where((z) => !z.datum.isAfter(stichtag)).toList();
  final sondertilgungen =
      bisStichtag.where((z) => z.sondertilgung).fold(0.0, (summe, z) => summe + z.betrag);

  final erfasstAb = k.erfasstAb;
  int? sollRaten;
  double? sollBetrag;
  double? istRaten;
  double? differenz;
  final double restschuldIst;

  if (erfasstAb == null) {
    restschuldIst = math.max(0.0, restschuldPlan - sondertilgungen);
  } else {
    final monat0 = monatsnummer(k.ersteRate);
    final vorErfassung = math.max(0, monatsnummer(erfasstAb) - monat0);
    sollRaten = math.max(0, bezahlt - vorErfassung);
    sollBetrag = sollRaten * rate;

    final erfasst = bisStichtag.where((z) => !z.datum.isBefore(erfasstAb)).toList();
    istRaten = erfasst.where((z) => !z.sondertilgung).fold<double>(0, (s, z) => s + z.betrag);
    differenz = round(istRaten - sollBetrag, 2);

    // Planzahlungen und tatsächliche Zahlungen seit Erfassung, jeweils auf den
    // Stichtag aufgezinst; die Differenz verändert die Restschuld.
    final plan = r == 0
        ? rate * sollRaten
        : rate * (math.pow(1 + r, sollRaten) - 1) / r;
    final ist = erfasst.fold<double>(
      0,
      (s, z) => s + z.betrag * math.pow(1 + r, bezahlt - 1 - (monatsnummer(z.datum) - monat0)),
    );
    restschuldIst = math.max(0.0, round(restschuldPlan + plan - ist, 2));
  }

  final getilgt = k.kreditsumme == 0 ? 0.0 : 1 - restschuldIst / k.kreditsumme;

  // Ist die Restschuld so weit angewachsen, dass die Rate nicht einmal mehr die
  // Zinsen deckt, gibt es kein Ende (Excel zeigt dann #ZAHL!).
  final tilgbar = restschuldIst > 0 && rate - restschuldIst * r > 0;
  final restlaufzeit = tilgbar ? nper(r, -rate, restschuldIst) : null;
  final voraussichtlichesEnde = restlaufzeit == null
      ? null
      : edate(k.ersteRate, bezahlt - 1 + roundUp(restlaufzeit).toInt());

  final Zahlungsstatus zahlungsstatus;
  var fehlendeRaten = 0;
  if (differenz == null) {
    zahlungsstatus = Zahlungsstatus.keineErfassung;
  } else if (differenz < -0.5) {
    zahlungsstatus = Zahlungsstatus.ratenFehlen;
    fehlendeRaten = round(-differenz / rate).toInt();
  } else if (sondertilgungen > 0) {
    zahlungsstatus = Zahlungsstatus.plangemaessMitSondertilgung;
  } else {
    zahlungsstatus = Zahlungsstatus.plangemaess;
  }

  final zinsenNaechste = restschuldIst <= 0 ? 0.0 : round(restschuldIst * r, 2);
  final tilgungNaechste =
      restschuldIst <= 0 ? 0.0 : math.min(restschuldIst, rate - zinsenNaechste);

  final zinsenBisher =
      (r == 0 || bezahlt == 0) ? 0.0 : -cumipmt(r, n, k.kreditsumme, 1, bezahlt);

  // Raten, die in das Planjahr fallen (1-basiert, Rate 1 = Monat der ersten Rate).
  final start = monatsnummer(k.ersteRate);
  final von = math.max(1, planjahr * 12 + 1 - start + 1);
  final bis = math.min(n, planjahr * 12 + 12 - start + 1);
  final imPlanjahr = bis >= von;
  final zinsenImPlanjahr =
      (!imPlanjahr || r == 0) ? 0.0 : -cumipmt(r, n, k.kreditsumme, von, bis);
  final tilgungImPlanjahr = !imPlanjahr
      ? 0.0
      : r == 0
          ? (bis - von + 1) * rate
          : -cumprinc(r, n, k.kreditsumme, von, bis);

  final restzinsen = (restlaufzeit == null || r == 0)
      ? 0.0
      : math.max(0.0, round(rate * restlaufzeit - restschuldIst, 2));

  return KreditStand(
    monatsrate: rate,
    letzteRate: letzteRate,
    bezahlteRaten: bezahlt,
    offeneRaten: offen,
    restschuldPlan: restschuldPlan,
    zinskostenGesamt: rate * n - k.kreditsumme,
    status: status,
    sollRaten: sollRaten,
    sollBetrag: sollBetrag,
    istRaten: istRaten,
    sondertilgungen: sondertilgungen,
    differenz: differenz,
    restschuldIst: restschuldIst,
    getilgt: getilgt,
    voraussichtlichesEnde: voraussichtlichesEnde,
    zahlungsstatus: zahlungsstatus,
    fehlendeRaten: fehlendeRaten,
    effektivzins: math.pow(1 + r, 12) - 1.0,
    zinsenNaechsteRate: zinsenNaechste,
    tilgungNaechsteRate: tilgungNaechste,
    zinsenBisher: zinsenBisher,
    zinsenImPlanjahr: zinsenImPlanjahr,
    tilgungImPlanjahr: tilgungImPlanjahr,
    restzinsen: restzinsen,
  );
}
