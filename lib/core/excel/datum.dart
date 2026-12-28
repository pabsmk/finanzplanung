/// Datumsfunktionen mit dem Verhalten der gleichnamigen Excel-Funktionen.
///
/// Alle Datumswerte der App sind reine Kalendertage und werden als
/// `DateTime.utc(jahr, monat, tag)` geführt. So bleiben Tagesdifferenzen auch
/// über die Zeitumstellung hinweg ganzzahlig.
library;

import 'dart:math' as math;

/// Kalendertag ohne Uhrzeit.
DateTime datum(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Schneidet Uhrzeit und Zeitzone ab; der Kalendertag bleibt erhalten.
DateTime nurDatum(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int tageImMonat(int jahr, int monat) => DateTime.utc(jahr, monat + 1, 0).day;

/// `EDATE(start; monate)` – gleicher Tag `monate` Monate später oder früher;
/// gibt es den Tag im Zielmonat nicht, der Monatsletzte.
DateTime edate(DateTime start, int monate) {
  final index = start.year * 12 + (start.month - 1) + monate;
  final jahr = (index / 12).floor();
  final monat = index - jahr * 12 + 1;
  return DateTime.utc(jahr, monat, math.min(start.day, tageImMonat(jahr, monat)));
}

/// `EOMONTH(start; monate)` – letzter Tag des Monats `monate` Monate entfernt.
DateTime eomonth(DateTime start, [int monate = 0]) {
  final ziel = edate(DateTime.utc(start.year, start.month, 1), monate);
  return DateTime.utc(ziel.year, ziel.month, tageImMonat(ziel.year, ziel.month));
}

/// Zwölf Monate weiter; ein Monatsletzter bleibt Monatsletzter.
DateTime zwoelfMonateWeiter(DateTime tag) =>
    tag.day == tageImMonat(tag.year, tag.month) ? eomonth(tag, 12) : edate(tag, 12);

/// Erster Tag des Monats (Excel: `DATE(YEAR(d); MONTH(d); 1)`).
DateTime monatsanfang(DateTime d) => DateTime.utc(d.year, d.month, 1);

/// `DATEDIF(start; ende; "m")` – Anzahl vollständiger Monate.
int datedifMonate(DateTime start, DateTime ende) {
  if (ende.isBefore(start)) {
    throw ArgumentError('DATEDIF: Ende ($ende) liegt vor Start ($start)');
  }
  var monate = (ende.year - start.year) * 12 + ende.month - start.month;
  if (ende.day < start.day) monate--;
  return monate;
}

/// `YEARFRAC(start; ende)` – Abstand in Jahren nach der Zählweise 30/360 (US),
/// der Vorgabe von Excel: Jeder Monat zählt 30 Tage, das Jahr 360.
double yearfrac(DateTime start, DateTime ende) {
  if (ende.isBefore(start)) return yearfrac(ende, start);
  bool letzterFebruartag(DateTime d) => d.month == 2 && d.day == tageImMonat(d.year, 2);
  var tag1 = start.day;
  var tag2 = ende.day;
  if (letzterFebruartag(start)) {
    if (letzterFebruartag(ende)) tag2 = 30;
    tag1 = 30;
  }
  if (tag2 == 31 && tag1 >= 30) tag2 = 30;
  if (tag1 == 31) tag1 = 30;
  return ((ende.year - start.year) * 360 + (ende.month - start.month) * 30 + (tag2 - tag1)) / 360;
}

/// `bis - von` in Tagen.
int tageZwischen(DateTime von, DateTime bis) => nurDatum(bis).difference(nurDatum(von)).inDays;

/// `YEAR(d) * 12 + MONTH(d)` – fortlaufende Monatsnummer.
int monatsnummer(DateTime d) => d.year * 12 + d.month;

/// Verschiebt ein Datum um ganze Tage (Excel: `d + tage`).
DateTime plusTage(DateTime d, int tage) => DateTime.utc(d.year, d.month, d.day + tage);
