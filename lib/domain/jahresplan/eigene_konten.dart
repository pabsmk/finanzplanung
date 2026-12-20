/// Welche geplanten Ausgaben auf eigenen Konten liegen bleiben.
///
/// Eine Ausgabe oder ein Vertrag kann ein Zielkonto nennen, etwa die Sparrate
/// aufs Tagesgeld. Sie bleibt Ausgabe in Saldo, Budget und Sparquote, senkt
/// den Kontostand des Plans aber nicht, denn das Geld bleibt in der Summe der
/// Konten. Die Datei hängt weder von drift noch von der Datenbank ab.
library;

import '../../core/excel/datum.dart';
import '../konten/kontostand.dart';
import 'jahresplan.dart';

/// Was der Plan von einem geführten Konto als Zielkonto braucht: [anfang] ist
/// `null`, solange Anfangsstand oder Anfangsdatum fehlen.
typedef Planzielkonto = ({int id, Kontoanfang? anfang, DateTime? geschlossenAm});

/// Die Abschnitte einer Ausgabe oder eines Vertrags mit ihrem Zielkonto;
/// [zielkontoId] ist `null` ohne Zielkonto.
typedef Zielkontoabschnitte = ({int? zielkontoId, Iterable<PlanPosten> abschnitte});

/// Die Abschnitte aus [posten] und [vertraege], deren Geld auf einem der
/// [konten] bleibt – für `aufEigeneKonten` in `berechneJahresplan`. Zuerst die
/// Abschnitte der Posten, dann die der Verträge, je in ihrer Reihenfolge.
///
/// Ein Abschnitt zählt nur in Monaten, an deren Ende sein Zielkonto zur Summe
/// der Konten gehört. Sonst rechnete der Plan Geld in einen Kontostand ein, zu
/// dem das Konto gar nicht gehört, und jeder Abschluss zeigte es als
/// Abweichung. Deshalb gilt:
/// - Ohne Zielkonto, mit einem unbekannten Zielkonto oder mit einem Konto ohne
///   Anfangsstand liefert ein Eintrag nichts.
/// - Der Beginn rückt auf den ersten Monat vor, an dessen Ende das Konto
///   zählt ([kontozustandAm]). Der Anfangsstand ist schon der Stand am Ende
///   des Vortags; bei einem Anfangsdatum am Monatsersten zählt darum schon der
///   Vormonat.
/// - Ist das Konto geschlossen, endet der Abschnitt spätestens am letzten
///   Monatsende, das nicht nach dem Schließtag liegt. Der Monat des Schließens
///   zählt also nur mit, wenn am Monatsletzten geschlossen wurde.
/// - Was danach nicht übrig bleibt, fällt weg.
///
/// Die Kontoart wird nicht geprüft: Wird ein Sparkonto später zum Girokonto,
/// bleibt das Geld trotzdem auf einem eigenen Konto.
List<PlanPosten> abschnitteAufEigeneKonten({
  Iterable<Zielkontoabschnitte> posten = const [],
  Iterable<Zielkontoabschnitte> vertraege = const [],
  required Iterable<Planzielkonto> konten,
}) {
  final nachId = {for (final k in konten) k.id: k};
  final ergebnis = <PlanPosten>[];
  for (final eintrag in [...posten, ...vertraege]) {
    final id = eintrag.zielkontoId;
    final konto = id == null ? null : nachId[id];
    final anfang = konto?.anfang;
    if (konto == null || anfang == null) continue;

    final ab = _ersterMonat(anfang);
    final geschlossen = konto.geschlossenAm;
    final bis = geschlossen == null ? null : _letztesMonatsende(geschlossen);
    for (final a in eintrag.abschnitte) {
      final beginn = a.beginn;
      final ende = a.ende;
      final neuBeginn = beginn == null || beginn.isBefore(ab) ? ab : beginn;
      final neuEnde = bis != null && (ende == null || ende.isAfter(bis)) ? bis : ende;
      if (neuEnde != null && neuEnde.isBefore(neuBeginn)) continue;
      ergebnis.add((monatlich: a.monatlich, beginn: neuBeginn, ende: neuEnde));
    }
  }
  return ergebnis;
}

/// Der erste Tag des ersten Monats, an dessen Ende das Konto zählt: der Monat
/// des Anfangsdatums oder, wenn das Konto schon am Ende des Vormonats zählt,
/// dieser.
DateTime _ersterMonat(Kontoanfang anfang) {
  final monat = monatsanfang(anfang.am);
  final vormonat = edate(monat, -1);
  return kontozustandAm(anfang, eomonth(vormonat)) == Kontozustand.zaehlt ? vormonat : monat;
}

/// Das letzte Monatsende, das nicht nach [geschlossenAm] liegt.
DateTime _letztesMonatsende(DateTime geschlossenAm) {
  final tag = nurDatum(geschlossenAm);
  return tag == eomonth(tag) ? tag : plusTage(monatsanfang(tag), -1);
}
