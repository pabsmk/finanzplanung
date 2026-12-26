import 'dart:math' as math;

import '../../core/excel/runden.dart';
import '../../data/seed/wohngeldtabellen.dart';
import '../parameter/parametersatz.dart';
import 'wohngeldregeln.dart';

/// Wohnsituationen (tblWohnform).
const wohnformMiete = 'Miete';
const wohnformEigenheim = 'Eigenheim';
const wohnformen = [wohnformMiete, wohnformEigenheim];

/// Ergebnis der Wohngeldprüfung (Zuschüsse!C59).
enum Wohngeldstatus {
  anspruch('Anspruch wahrscheinlich'),
  knapp('knapp darüber – Antrag prüfen'),
  zuHoch('Einkommen zu hoch'),

  /// Ohne Miete oder Belastung gibt es nichts zu bezuschussen. Die Mappe
  /// rechnet auch dann – allein aus der Heizkostenentlastung.
  ohneWohnkosten('Wohnkosten fehlen');

  const Wohngeldstatus(this.bezeichnung);
  final String bezeichnung;
}

/// Wohngeld bzw. Lastenzuschuss nach § 19 WoGG für einen Haushalt
/// (Blatt Zuschüsse, Abschnitt 3 – eine Spalte „Aktuell“ oder „Szenario“).
class Wohngeld {
  const Wohngeld._({
    required this.haushaltsmitglieder,
    required this.mietenstufe,
    required this.wohnform,
    required this.miete,
    required this.einkommen,
    required this.hoechstbetrag,
    required this.klimakomponente,
    required this.heizkosten,
    required this.m,
    required this.y,
    required this.a,
    required this.b,
    required this.c,
    required this.ungerundet,
    required this.betrag,
    required this.einkommensgrenze,
  });

  /// Rechnet das Wohngeld aus [miete] (Bruttokaltmiete, beim Eigenheim die
  /// Belastung) und [einkommen] (monatliches Gesamteinkommen nach WoGG).
  /// [regeln] sagt, ob die Obergrenze ab 2027 gilt.
  factory Wohngeld.berechne({
    required int haushaltsmitglieder,
    required String mietenstufe,
    required String wohnform,
    required double miete,
    required double einkommen,
    required Parametersatz parameter,
    required Wohngeldregeln regeln,
  }) {
    final n = math.max(1, haushaltsmitglieder);
    final stufe = math.max(0, mietenstufen.indexOf(mietenstufe));
    // Höchstbetrag, Klima und Heizkosten kennen die Tabellen bis 5 Personen,
    // die Rechenwerte bis 12; darüber gilt die jeweils letzte Zeile.
    final bis5 = wohngeldwerte[math.min(n, 5) - 1];
    final werte = wohngeldwerte[math.min(n, wohngeldwerte.length) - 1];
    final weitere = math.max(0, n - 5);

    final hoechstbetrag = wohngeldHoechstbetraege[math.min(n, 5) - 1][stufe] +
        weitere * wohngeldHoechstbetraege.last[stufe];
    final klima = bis5.klima! + weitere * parameter.wert('P_WoGKlimaMehr');
    final heizkosten = bis5.heizkosten! + weitere * parameter.wert('P_WoGHeizMehr');
    final mVorAnhebung = math.min(miete, hoechstbetrag + klima) + heizkosten;
    final m = math.max(werte.mMin, mVorAnhebung);
    final y = math.max(werte.yMin, einkommen);

    final faktor = parameter.wert('P_WoGFaktor');
    final minimum = parameter.wert('P_WoGMin');
    final ungerundet = faktor * (m - (werte.a + werte.b * m + werte.c * y) * y);
    final gerundet = round(regeln.begrenzt(ungerundet, mVorAnhebung), 0);
    // Bis zu diesem Einkommen ergibt die Formel noch den Mindestbetrag.
    final ab = werte.a + werte.b * m;
    final grenze =
        (-ab + math.sqrt(ab * ab + 4 * werte.c * (m - minimum / faktor))) / (2 * werte.c);

    return Wohngeld._(
      haushaltsmitglieder: n,
      mietenstufe: mietenstufen[stufe],
      wohnform: wohnform,
      miete: miete,
      einkommen: einkommen,
      hoechstbetrag: hoechstbetrag,
      klimakomponente: klima,
      heizkosten: heizkosten,
      m: m,
      y: y,
      a: werte.a,
      b: werte.b,
      c: werte.c,
      ungerundet: ungerundet,
      betrag: miete <= 0 || gerundet < minimum ? 0 : gerundet,
      einkommensgrenze: grenze,
    );
  }

  final int haushaltsmitglieder;
  final String mietenstufe;

  /// „Miete“ oder „Eigenheim“ (Lastenzuschuss).
  final String wohnform;

  /// Bruttokaltmiete bzw. Belastung pro Monat, wie eingegeben.
  final double miete;

  /// Monatliches Gesamteinkommen nach WoGG, wie ermittelt.
  final double einkommen;

  /// Höchstbetrag für Miete und Belastung (Anlage 1 WoGG).
  final double hoechstbetrag;

  /// Klimakomponente (bis 2026 § 12 Abs. 7 WoGG, ab 2027 Anlage 1 zu § 12 Abs. 1
  /// WoGG).
  final double klimakomponente;

  /// Entlastung bei den Heizkosten (§ 12 Abs. 6 WoGG).
  final double heizkosten;

  /// Zu berücksichtigende Miete oder Belastung.
  final double m;

  /// Angesetztes Einkommen: mindestens der Wert nach Anlage 3 WoGG.
  final double y;

  /// Rechenwerte nach Anlage 2 WoGG.
  final double a;
  final double b;
  final double c;

  /// `1,15 × (M − (a + b·M + c·Y) · Y)` vor Obergrenze, Rundung und
  /// Mindestbetrag.
  final double ungerundet;

  /// Wohngeld pro Monat; 0 unter dem Mindestbetrag (§ 21 WoGG).
  final double betrag;

  /// Höchstes monatliches Gesamteinkommen, bei dem es noch Wohngeld gibt.
  final double einkommensgrenze;

  bool get eigenheim => wohnform == wohnformEigenheim;

  Wohngeldstatus get status {
    if (miete <= 0) return Wohngeldstatus.ohneWohnkosten;
    if (betrag > 0) return Wohngeldstatus.anspruch;
    return y <= einkommensgrenze * 1.1 ? Wohngeldstatus.knapp : Wohngeldstatus.zuHoch;
  }
}
