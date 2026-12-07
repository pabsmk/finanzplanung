import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';

/// Bewertung der Zahlungen eines Vertrags (Spalte „Zahlungscheck“ in tblVertraege).
enum Zahlungscheck {
  /// Vertrag ist gekündigt – Zahlungen werden nicht mehr geprüft.
  nichtAktiv,

  /// Für den Vertrag ist noch keine Zahlung erfasst.
  keineZahlung,

  /// Die nächste Zahlung ist länger überfällig als die Toleranz erlaubt.
  ueberfaellig,

  /// Die letzte Zahlung weicht vom vereinbarten Betrag ab.
  betragWeichtAb,

  ok,
}

/// Eine erfasste Zahlung auf einen Vertrag (tblZahlungen, Art „Vertragszahlung“).
typedef Vertragszahlung = ({DateTime datum, double betrag});

/// Aus den erfassten Zahlungen abgeleitete Spalten von tblVertraege.
class Zahlungsstand {
  const Zahlungsstand({
    required this.letzteZahlung,
    required this.letzterBetrag,
    required this.abweichung,
    required this.gezahltImPlanjahr,
    required this.naechsteFaelligkeit,
    required this.check,
  });

  final DateTime? letzteZahlung;

  /// Summe aller Zahlungen am Tag der letzten Zahlung.
  final double? letzterBetrag;

  /// Letzter Betrag minus dem vereinbarten Betrag, auf Cent gerundet; bei
  /// Beitragsänderungen nach `Vertragslauf.abweichungFuerZahlung`.
  final double? abweichung;
  final double gezahltImPlanjahr;

  /// Letzte Zahlung plus ein Zahlungsintervall; `null` ohne Zahlung, bei
  /// gekündigtem oder schon beendetem Vertrag, bei unbekanntem Intervall und
  /// wenn sie nach dem Ende des Vertrags läge.
  final DateTime? naechsteFaelligkeit;
  final Zahlungscheck check;
}

/// Prüft die [zahlungen] eines Vertrags gegen Betrag und Intervall.
///
/// Überfällig ist ein Vertrag, wenn die nächste Fälligkeit mehr als
/// [toleranzTage] vor dem [stichtag] liegt. Nach seinem [ende] gilt ein
/// Vertrag als nicht mehr aktiv. Die Abweichung der letzten Zahlung nennt
/// [abweichungFuerZahlung] (ohne: der Unterschied zu [betrag]); sie weicht ab,
/// wenn der Unterschied die [betragstoleranz] übersteigt.
Zahlungsstand berechneZahlungsstand({
  required double betrag,
  required int? zahlungenProJahr,
  required bool aktiv,
  required Iterable<Vertragszahlung> zahlungen,
  required DateTime stichtag,
  required int planjahr,
  required int toleranzTage,
  DateTime? ende,
  double Function(double betrag, DateTime zahlungstag)? abweichungFuerZahlung,
  double? betragstoleranz,
}) {
  final laeuft = aktiv && (ende == null || !nurDatum(stichtag).isAfter(nurDatum(ende)));

  DateTime? letzte;
  for (final z in zahlungen) {
    if (letzte == null || z.datum.isAfter(letzte)) letzte = z.datum;
  }

  double? letzterBetrag;
  double? abweichung;
  if (letzte != null) {
    letzterBetrag = zahlungen
        .where((z) => z.datum == letzte)
        .fold<double>(0, (summe, z) => summe + z.betrag);
    abweichung = abweichungFuerZahlung?.call(letzterBetrag, letzte) ??
        round(letzterBetrag - betrag, 2);
  }

  final gezahltImPlanjahr = zahlungen
      .where((z) => z.datum.year == planjahr)
      .fold<double>(0, (summe, z) => summe + z.betrag);

  // Excel: EDATE(Letzte Zahlung; 12 / Zahlungen pro Jahr) – EDATE schneidet
  // Nachkommastellen der Monatszahl ab.
  final faellig = (letzte == null || !laeuft || zahlungenProJahr == null || zahlungenProJahr <= 0)
      ? null
      : edate(letzte, 12 ~/ zahlungenProJahr);
  // Nach dem Ende ist nichts mehr fällig – und damit auch nichts überfällig.
  final naechste =
      faellig != null && ende != null && nurDatum(faellig).isAfter(nurDatum(ende)) ? null : faellig;

  final Zahlungscheck check;
  if (!laeuft) {
    check = Zahlungscheck.nichtAktiv;
  } else if (letzte == null) {
    check = Zahlungscheck.keineZahlung;
  } else if (naechste != null && naechste.isBefore(plusTage(stichtag, -toleranzTage))) {
    check = Zahlungscheck.ueberfaellig;
  } else if (weichtAb(abweichung!, toleranz: betragstoleranz)) {
    check = Zahlungscheck.betragWeichtAb;
  } else {
    check = Zahlungscheck.ok;
  }

  return Zahlungsstand(
    letzteZahlung: letzte,
    letzterBetrag: letzterBetrag,
    abweichung: abweichung,
    gezahltImPlanjahr: gezahltImPlanjahr,
    naechsteFaelligkeit: naechste,
    check: check,
  );
}

/// Ob eine [abweichung] vom vereinbarten Betrag zählt: wenn sie die
/// [toleranz] um mehr als einen Rundungsrest übersteigt. Ohne Toleranz oder
/// mit einer negativen zählt jeder volle Cent.
bool weichtAb(double abweichung, {double? toleranz}) =>
    abweichung.abs() > math.max(toleranz ?? 0, 0) + 0.009;
