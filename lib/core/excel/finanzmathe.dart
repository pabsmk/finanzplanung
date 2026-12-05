/// Finanzmathematische Funktionen mit Vorzeichen und Ergebnis wie in Excel.
///
/// Wie in Excel sind Auszahlungen negativ und Einzahlungen positiv. Alle
/// Funktionen rechnen nachschüssig (Excel-Argument `type = 0`), so wie die
/// Finanzmappe sie verwendet.
library;

import 'dart:math' as math;

/// `PMT(rate; nper; pv; [fv])` – gleichbleibende Rate eines Annuitätendarlehens.
double pmt(double rate, num nper, double pv, [double fv = 0]) {
  if (nper == 0) throw ArgumentError('PMT: nper darf nicht 0 sein');
  if (rate == 0) return -(pv + fv) / nper;
  final f = math.pow(1 + rate, nper).toDouble();
  return -(pv * f + fv) * rate / (f - 1);
}

/// `FV(rate; nper; pmt; [pv])` – Endwert nach `nper` Perioden.
double fv(double rate, num nper, double pmt, [double pv = 0]) {
  if (rate == 0) return -(pv + pmt * nper);
  final f = math.pow(1 + rate, nper).toDouble();
  return -(pv * f + pmt * (f - 1) / rate);
}

/// `PV(rate; nper; pmt; [fv])` – Barwert einer Zahlungsreihe.
double pv(double rate, num nper, double pmt, [double fv = 0]) {
  if (rate == 0) return -(fv + pmt * nper);
  final f = math.pow(1 + rate, nper).toDouble();
  return -(fv + pmt * (f - 1) / rate) / f;
}

/// `NPER(rate; pmt; pv)` – Anzahl der Perioden bis zur vollständigen Tilgung.
double nper(double rate, double pmt, double pv) {
  if (rate == 0) {
    if (pmt == 0) throw ArgumentError('NPER: pmt darf nicht 0 sein');
    return -pv / pmt;
  }
  final zaehler = -pmt;
  final nenner = -pmt - pv * rate;
  if (nenner <= 0 || zaehler <= 0) {
    throw ArgumentError('NPER: mit dieser Rate wird der Betrag nie getilgt');
  }
  return math.log(zaehler / nenner) / math.log(1 + rate);
}

/// Läuft den Tilgungsplan durch und summiert Zins- bzw. Tilgungsanteile der
/// Perioden `von`..`bis` (1-basiert, einschließlich).
double _kumuliert(double rate, int nper, double pv, int von, int bis, {required bool zinsen}) {
  if (rate <= 0 || nper <= 0 || pv <= 0 || von < 1 || bis < von || bis > nper) {
    throw ArgumentError('Ungültige Argumente (rate=$rate, nper=$nper, pv=$pv, von=$von, bis=$bis)');
  }
  final zahlung = pmt(rate, nper, pv);
  var rest = pv;
  var summe = 0.0;
  for (var periode = 1; periode <= bis; periode++) {
    final zins = rest * rate;
    final tilgung = -zahlung - zins;
    if (periode >= von) summe += zinsen ? zins : tilgung;
    rest -= tilgung;
  }
  return -summe;
}

/// `CUMIPMT(rate; nper; pv; von; bis; 0)` – kumulierte Zinsen (negativ).
double cumipmt(double rate, int nper, double pv, int von, int bis) =>
    _kumuliert(rate, nper, pv, von, bis, zinsen: true);

/// `CUMPRINC(rate; nper; pv; von; bis; 0)` – kumulierte Tilgung (negativ).
double cumprinc(double rate, int nper, double pv, int von, int bis) =>
    _kumuliert(rate, nper, pv, von, bis, zinsen: false);
