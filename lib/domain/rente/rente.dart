import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../data/seed/steuerlisten.dart';
import '../parameter/parametersatz.dart';

/// Status einer Person, mit dem Arbeitslohn ab der Regelaltersgrenze als
/// Aktivrente steuerfrei bleiben kann (tblPersonStatus).
const statusRentnerMitJob = 'Rentner mit Job';

/// Regelaltersgrenze in Monaten nach dem Geburtsjahr (Rente!C10): 65 Jahre bis
/// Jahrgang 1946, 67 Jahre ab Jahrgang 1964, dazwischen die Übergangsregel.
int regelaltersgrenzeMonate(DateTime geburtsdatum) {
  final jahr = geburtsdatum.year;
  if (jahr >= 1964) return 804;
  if (jahr <= 1946) return 780;
  return 780 + (jahr <= 1958 ? jahr - 1946 : 12 + (jahr - 1958) * 2);
}

/// Beginn der Regelaltersrente (Rente!C12): der Monatserste nach dem Monat,
/// in dem die Regelaltersgrenze erreicht wird.
DateTime regelaltersrenteAb(DateTime geburtsdatum) =>
    plusTage(eomonth(edate(geburtsdatum, regelaltersgrenzeMonate(geburtsdatum))), 1);

/// Besteuerungsanteil der gesetzlichen Rente nach dem Jahr des Rentenbeginns
/// (Rente!C26); vor 2005 gilt der Wert von 2005, nach 2058 der von 2058.
double besteuerungsanteil(int jahrRentenbeginn) {
  final jahre = besteuerungsanteile.keys;
  final fruehestes = jahre.reduce((a, b) => a < b ? a : b);
  final spaetestes = jahre.reduce((a, b) => a > b ? a : b);
  return besteuerungsanteile[jahrRentenbeginn.clamp(fruehestes, spaetestes)]!;
}

/// Beitrag zur Krankenversicherung auf eine gesetzliche Monatsrente
/// (Rente!C21): der halbe allgemeine Satz und der halbe Zusatzbeitrag, als
/// Abzug negativ.
double krankenversicherungRentner(double monatsrente, Parametersatz p) =>
    -round(monatsrente * (p.wert('P_KV') + p.wert('P_KVZusatz')) / 2, 2);

/// Beitrag zur Pflegeversicherung auf eine gesetzliche Monatsrente
/// (Rente!C22); Rentner zahlen ihn voll, Kinderlose den höheren Satz.
double pflegeversicherungRentner(double monatsrente, Parametersatz p, {required int kinder}) =>
    -round(monatsrente * p.wert(kinder > 0 ? 'P_PV' : 'P_PVKinderlos'), 2);
