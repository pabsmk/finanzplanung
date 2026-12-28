import 'dart:math' as math;

import '../../core/excel/datum.dart';

/// Monatswert eines wiederkehrenden Postens: `Betrag × Zahlungen p. a. / 12`
/// (Spalte „Monatlich“ in tblEinnahmen, tblAusgaben und tblVertraege).
///
/// Ein unbekanntes Intervall ergibt wie in Excel (`IFERROR(…; 0)`) den Wert 0.
double monatswert(double betrag, int? zahlungenProJahr) =>
    zahlungenProJahr == null ? 0 : betrag * zahlungenProJahr / 12;

/// Wo ein wiederkehrender Posten am Stichtag steht.
enum Postenstatus {
  /// Beginnt erst nach dem Stichtag.
  zukuenftig,
  aktiv,

  /// Endete vor dem Stichtag.
  beendet,
}

/// Status eines Postens am [tag]. Aktiv ist er wie im Dashboard der
/// Finanzmappe, wenn er spätestens am Tag begonnen hat und frühestens am Tag
/// endet; fehlt Beginn oder Ende, gilt er nach dieser Seite unbegrenzt.
Postenstatus postenstatus({DateTime? beginn, DateTime? ende, required DateTime tag}) {
  if (beginn != null && beginn.isAfter(tag)) return Postenstatus.zukuenftig;
  if (ende != null && ende.isBefore(tag)) return Postenstatus.beendet;
  return Postenstatus.aktiv;
}

/// Ob ein Posten im Monat von [monat] zählt (Jahresplan!C6): Er hat spätestens
/// am Monatsletzten begonnen und endet frühestens am Monatsersten. Fehlt
/// Beginn oder Ende, gilt der Posten nach dieser Seite unbegrenzt.
bool aktivImMonat({DateTime? beginn, DateTime? ende, required DateTime monat}) {
  final erster = monatsanfang(monat);
  final letzter = eomonth(monat);
  final begonnen = beginn == null || !beginn.isAfter(letzter);
  final nichtBeendet = ende == null || !ende.isBefore(erster);
  return begonnen && nichtBeendet;
}

/// In wie vielen Monaten von [jahr] ein Posten zählt (0 bis 12) – Monat für
/// Monat wie im Jahresplan, siehe [aktivImMonat].
int monateImJahr({DateTime? beginn, DateTime? ende, required int jahr}) {
  var monate = 0;
  for (var m = 1; m <= 12; m++) {
    if (aktivImMonat(beginn: beginn, ende: ende, monat: DateTime.utc(jahr, m))) monate++;
  }
  return monate;
}

/// Abstand der Zahlungen in ganzen Monaten (3, 6, 12); null, wenn der Betrag
/// nicht an einzelnen Zahltagen im Rhythmus kommt (monatlich, unbekannt).
int? rhythmusMonate(int? zahlungenProJahr) {
  final n = zahlungenProJahr;
  if (n == null || n < 1 || n >= 12 || 12 % n != 0) return null;
  return 12 ~/ n;
}

/// Der erste Zahltag im Rhythmus von [anker] aus, der nicht vor [ab] liegt:
/// das kleinste `edate(anker, k × abstandMonate)` mit `k >= ersterSchritt`.
///
/// Jeder Tag wird vom Anker aus gerechnet und nicht vom vorigen Zahltag, damit
/// ein Monatsende (31.01.) nicht über einen kurzen Monat auf Dauer zum 28.
/// wird. Ein Ende prüft der Aufrufer.
DateTime zahltagImRhythmus({
  required DateTime anker,
  required int abstandMonate,
  required DateTime ab,
  int ersterSchritt = 0,
}) {
  if (abstandMonate < 1) {
    throw ArgumentError.value(abstandMonate, 'abstandMonate', 'mindestens ein Monat');
  }
  final grenze = nurDatum(ab);
  // Jeder Tag mit k × abstand unter der Monatsdifferenz liegt in einem
  // früheren Monat als die Grenze; erst ab dort lohnt das Zählen.
  final monate = monatsnummer(grenze) - monatsnummer(anker);
  var k = math.max(ersterSchritt, (monate / abstandMonate).floor());
  var tag = edate(anker, k * abstandMonate);
  while (tag.isBefore(grenze)) {
    k++;
    tag = edate(anker, k * abstandMonate);
  }
  return tag;
}

/// Was ein wiederkehrender Posten mit [betrag] je Zahlung in [jahr] einbringt.
///
/// Kommt er seltener als monatlich und im Abstand ganzer Monate (jährlich,
/// halbjährlich, vierteljährlich …), zählen die ganzen Zahlungen, die im
/// Rhythmus des Intervalls ab dem Beginn ins Jahr fallen und nicht nach dem
/// Ende liegen – eine Jahreszahlung im Dezember fällt ganz in dieses Jahr und
/// nicht zu einem Zwölftel. Ohne Beginn kennt die App keinen Zahltermin; dann
/// zählt der Posten nach Monaten wie alle übrigen: Monatswert × Monate, in
/// denen er im Jahr läuft ([monateImJahr]). Läuft er das ganze Jahr, ist das
/// der volle Jahreswert. Monatliche Posten und alle übrigen Intervalle zählen
/// ebenso nach Monaten.
///
/// Das ist der Fall eines Postens ohne Vorgänger und Nachfolger, siehe
/// [betraegeImJahr].
double betragImJahr({
  required double betrag,
  required int? zahlungenProJahr,
  DateTime? beginn,
  DateTime? ende,
  required int jahr,
}) =>
    betraegeImJahr([
      (
        posten: null,
        bezeichnung: '',
        intervall: '',
        zahlungenProJahr: zahlungenProJahr,
        betrag: betrag,
        beginn: beginn,
        ende: ende,
      ),
    ], jahr: jahr)
        .single;

/// Ein wiederkehrender Posten, wie [betraegeImJahr] ihn braucht. [betrag] ist
/// der Betrag je Zahlung, [zahlungenProJahr] gehört zu [intervall].
typedef Zahlungsposten = ({
  /// Die Nummer des Eintrags, aus dem der Abschnitt stammt; null: unbekannt.
  int? posten,
  String bezeichnung,
  String intervall,
  int? zahlungenProJahr,
  double betrag,
  DateTime? beginn,
  DateTime? ende,
});

/// Je Posten aus [posten] der Betrag, der in [jahr] anfällt – in derselben
/// Reihenfolge wie [posten].
///
/// Ketten aus einem Vorgänger, der am Vortag endet, und einem Nachfolger mit
/// gleicher Bezeichnung und gleichem Intervall sind die Abschnitte eines
/// Betragsverlaufs und früher mit „Betrag ändern ab …“ geteilte Einträge. Der
/// Beginn des Nachfolgers ist kein Zahltermin. Posten, bei denen der Beginn
/// des einen auf den Tag nach dem Ende des anderen fällt, zählen deshalb als
/// eine Kette ([postenketten]): Den Rhythmus gibt der Beginn des ersten
/// Glieds vor, an jedem Zahltermin zählt der Betrag des Glieds, das an diesem
/// Tag läuft, und nach dem Ende des letzten Glieds zählt nichts mehr. Hat das
/// erste Glied keinen Beginn oder ist das Intervall monatlich oder ohne ganze
/// Monate, zählt jedes Glied für sich nach [betragImJahr].
///
/// Die Abschnitte desselben Eintrags gehören auch dann zusammen, wenn ein
/// zweiter gleich heißt. Kommen für ein Glied trotzdem zwei Nachfolger oder
/// zwei Vorgänger in Frage, rät die Funktion nicht: Dort reißt die Kette, und
/// jede Seite zählt für sich.
List<double> betraegeImJahr(List<Zahlungsposten> posten, {required int jahr}) {
  final ergebnis = List<double>.filled(posten.length, 0);

  void rechne(List<int> kette) {
    final erstes = posten[kette.first];
    final abstand = rhythmusMonate(erstes.zahlungenProJahr);
    final beginn = erstes.beginn;
    if (beginn == null || abstand == null) {
      for (final g in kette) {
        final p = posten[g];
        ergebnis[g] = monatswert(p.betrag, p.zahlungenProJahr) *
            monateImJahr(beginn: p.beginn, ende: p.ende, jahr: jahr);
      }
      return;
    }
    final ende = posten[kette.last].ende;
    // Jeder Termin vom ersten Beginn aus gerechnet, damit ein Monatsende
    // (31.01.) nicht über einen kurzen Monat auf Dauer zum 28. wird.
    for (var k = 0;; k++) {
      final termin = edate(beginn, k * abstand);
      if (termin.year > jahr || (ende != null && termin.isAfter(ende))) break;
      if (termin.year != jahr) continue;
      // Die Glieder schließen lückenlos aneinander an: Es zahlt das erste,
      // das am Termin noch nicht beendet ist.
      final glied = kette.firstWhere((g) => !(posten[g].ende?.isBefore(termin) ?? false));
      ergebnis[glied] += posten[glied].betrag;
    }
  }

  for (final kette in postenketten(posten)) {
    rechne(kette);
  }
  return ergebnis;
}

/// Die Ketten aus [posten] als Indizes in Kettenreihenfolge: erst je Glied ohne
/// eindeutigen Vorgänger seine Kette, in der Reihenfolge der Indizes, danach
/// jedes übrige Glied als Kette der Länge 1.
///
/// Ein Glied kann auf ein anderes folgen, wenn beide dieselbe Bezeichnung und
/// dasselbe Intervall haben und es am Tag nach dessen Ende beginnt. Tragen
/// beide dabei dieselbe Nummer des Eintrags, sind sie eigene Nachbarn, und die
/// gehen vor: Hat ein Glied einen eigenen Nachfolger, zählt für es nur dieser;
/// hat es einen eigenen Vorgänger, zählt nur dieser. Zwei Glieder mit
/// verschiedenen Nummern oder ohne Nummer – früher geteilte Einträge –
/// verbinden sich nur, wenn das erste keinen eigenen Nachfolger und das zweite
/// keinen eigenen Vorgänger hat. So stören sich zwei gleichnamige Einträge
/// nicht, deren Betrag sich am selben Tag ändert.
///
/// Kommen danach für ein Glied noch zwei Nachfolger oder zwei Vorgänger in
/// Frage, reißt die Kette dort, und jede Seite steht für sich.
List<List<int>> postenketten(List<Zahlungsposten> posten) {
  final moeglich = <(int, int)>[];
  for (final (i, p) in posten.indexed) {
    final ende = p.ende;
    if (ende == null) continue;
    final folgetag = plusTage(ende, 1);
    for (final (j, q) in posten.indexed) {
      final beginn = q.beginn;
      if (i == j || beginn == null) continue;
      if (q.bezeichnung == p.bezeichnung &&
          q.intervall == p.intervall &&
          nurDatum(beginn) == folgetag) {
        moeglich.add((i, j));
      }
    }
  }
  bool eigene(int i, int j) => posten[i].posten != null && posten[i].posten == posten[j].posten;
  final mitEigenemNachfolger = {
    for (final (i, j) in moeglich)
      if (eigene(i, j)) i,
  };
  final mitEigenemVorgaenger = {
    for (final (i, j) in moeglich)
      if (eigene(i, j)) j,
  };
  final nachfolger = [for (final _ in posten) <int>[]];
  final vorgaenger = [for (final _ in posten) <int>[]];
  for (final (i, j) in moeglich) {
    if (eigene(i, j) || !mitEigenemNachfolger.contains(i) && !mitEigenemVorgaenger.contains(j)) {
      nachfolger[i].add(j);
      vorgaenger[j].add(i);
    }
  }
  int? weiter(int i) =>
      nachfolger[i].length == 1 && vorgaenger[nachfolger[i].single].length == 1
          ? nachfolger[i].single
          : null;
  bool hatVorgaenger(int j) =>
      vorgaenger[j].length == 1 && nachfolger[vorgaenger[j].single].length == 1;

  final ketten = <List<int>>[];
  final erfasst = <int>{};
  for (var i = 0; i < posten.length; i++) {
    if (hatVorgaenger(i)) continue;
    final kette = [i];
    for (var n = weiter(i); n != null && !kette.contains(n); n = weiter(n)) {
      kette.add(n);
    }
    ketten.add(kette);
    erfasst.addAll(kette);
  }
  // Nur bei widersprüchlichen Daten (Beginn nach dem Ende) kann ein Kreis
  // ohne erstes Glied entstehen; seine Posten stehen je für sich.
  for (var i = 0; i < posten.length; i++) {
    if (!erfasst.contains(i)) ketten.add([i]);
  }
  return ketten;
}
