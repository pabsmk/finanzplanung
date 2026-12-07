import '../haushaltsbuch/istsummen.dart';
import '../jahresplan/jahresplan.dart';
import 'jahresabschluss.dart';

/// Woraus Einnahmen und Ausgaben eines archivierten Jahres stammen.
enum Archivquelle {
  plan('plan', 'Plan'),
  ist('ist', 'Ist'),
  istPlusPlan('ist_plus_plan', 'Ist + Plan');

  const Archivquelle(this.schluessel, this.bezeichnung);

  /// Der Wert in der Spalte `quelle` der Mehrjahresübersicht.
  final String schluessel;

  /// Der Name in der Oberfläche.
  final String bezeichnung;
}

/// Die Quelle zum gespeicherten [schluessel]; `null` für NULL und für
/// unbekannten Text – etwa aus einer späteren Version.
Archivquelle? archivquelleAus(String? schluessel) {
  for (final q in Archivquelle.values) {
    if (q.schluessel == schluessel) return q;
  }
  return null;
}

/// Zahl der Monate in [maske] (gesetzte Bits 0–11, Bit 0 = Januar).
int monateInMaske(int maske) {
  var anzahl = 0;
  for (var bit = 0; bit < 12; bit++) {
    if (maske & (1 << bit) != 0) anzahl++;
  }
  return anzahl;
}

/// Was ein Monat an Ist-Daten hat.
enum Monatsdaten {
  /// Buchungen im Haushaltsbuch – auch eine über 0 €.
  buchungen,

  /// Keine Buchung, aber Zahlungen auf Verträge oder Kredite.
  nurZahlungen,

  /// Weder Buchungen noch Zahlungen.
  keine,
}

/// Je Monat des [plan]s, Januar zuerst, was er an Ist-Daten hat.
List<Monatsdaten> monatsdatenAus(Jahresplan plan) => [
      for (final m in plan.monate)
        if (m.abweichungAusgaben != null)
          Monatsdaten.buchungen
        else if (m.istAusgaben != 0)
          Monatsdaten.nurZahlungen
        else
          Monatsdaten.keine,
    ];

/// Die Quelle, die der Abschluss vorschlägt: das Ist, sobald alle zwölf
/// Monate Ist-Daten haben, sonst der Plan.
Archivquelle vorgabequelle(int istMonate) =>
    istMonate >= istMonateVollstaendig ? Archivquelle.ist : Archivquelle.plan;

/// Einnahmen und Ausgaben eines Jahres und die Monate, die aus dem Ist
/// kommen (Bit 0 = Januar).
typedef Quellenwerte = ({double einnahmen, double ausgaben, int istMaske});

/// Einnahmen und Ausgaben des [plan]s nach [quelle].
///
/// Beim Plan zählen die Abrechnungen zu den Einnahmen. Bei „Ist + Plan“
/// kommen nur Monate mit Buchungen aus dem Ist – ein Monat mit nur einer
/// Kreditrate wäre als Ist fast leer; Abrechnungen zählen dort nur in den
/// Monaten aus dem Plan, in den anderen stecken sie in den Buchungen.
Quellenwerte werteNachQuelle(Archivquelle quelle, Jahresplan plan) {
  switch (quelle) {
    case Archivquelle.plan:
      // Dieselbe Rechnung wie die Zeile des Planjahres im Jahresabschluss.
      return (
        einnahmen: plan.summe((m) => m.einnahmen) + plan.summe((m) => m.abrechnungen),
        ausgaben: plan.summe((m) => m.ausgabenGesamt),
        istMaske: 0,
      );
    case Archivquelle.ist:
      return (
        einnahmen: plan.summe((m) => m.istEinnahmen),
        ausgaben: plan.summe((m) => m.istAusgaben),
        istMaske: _alleMonate,
      );
    case Archivquelle.istPlusPlan:
      final daten = monatsdatenAus(plan);
      var einnahmen = 0.0;
      var ausgaben = 0.0;
      var maske = 0;
      for (final (i, m) in plan.monate.indexed) {
        if (daten[i] == Monatsdaten.buchungen) {
          einnahmen += m.istEinnahmen;
          ausgaben += m.istAusgaben;
          maske |= 1 << i;
        } else {
          einnahmen += m.einnahmen + m.abrechnungen;
          ausgaben += m.ausgabenGesamt;
        }
      }
      return (einnahmen: einnahmen, ausgaben: ausgaben, istMaske: maske);
  }
}

/// Alle zwölf Monate in der Maske.
const _alleMonate = 4095;

/// Das Ist eines beliebigen Jahres aus Buchungen und Zahlungen.
class Istjahr {
  const Istjahr({
    required this.jahr,
    required this.monate,
    required this.einnahmen,
    required this.ausgaben,
    required this.istMonate,
  });

  final int jahr;

  /// Je Monat, Januar zuerst, was er an Ist-Daten hat.
  final List<Monatsdaten> monate;

  /// Summe der Ist-Einnahmen aller zwölf Monate.
  final double einnahmen;

  /// Summe der Ist-Ausgaben – Buchungen und Zahlungen – aller zwölf Monate.
  final double ausgaben;

  /// Monate mit Ist-Daten nach der Regel des Abschlusses (Ist-Einnahmen und
  /// Ist-Ausgaben zusammen über 0).
  final int istMonate;
}

/// Das Ist des Jahres [jahr]. Gerechnet wie das Ist des Jahresplans – für
/// das Planjahr kommt also genau dasselbe heraus.
Istjahr istjahr(
  int jahr, {
  Iterable<Buchung> buchungen = const [],
  Iterable<Zahlung> zahlungen = const [],
}) {
  final plan = berechneJahresplan(
    planjahr: jahr,
    anfangssaldo: 0,
    buchungen: buchungen,
    zahlungen: zahlungen,
  );
  return Istjahr(
    jahr: jahr,
    monate: monatsdatenAus(plan),
    einnahmen: plan.summe((m) => m.istEinnahmen),
    ausgaben: plan.summe((m) => m.istAusgaben),
    istMonate: plan.monate.where((m) => m.istEinnahmen + m.istAusgaben > 0).length,
  );
}
