/// Wiederholung eigener Termine in ganzen Monaten: welche Tage eine Reihe
/// trifft und wie Dialog und Terminliste sie beschreiben.
///
/// Eine Reihe ist ein erstes Datum, ein Abstand in Monaten und auf Wunsch ein
/// letzter möglicher Tag („bis“, einschließlich). Leer, 0 oder negativ heißt
/// einmalig; dann zählt nur das erste Datum, ein „bis“ bleibt ohne Wirkung.
library;

import '../../core/excel/datum.dart';
import '../../core/format.dart';
import 'termine.dart';

/// Die festen Rhythmen der Auswahl „Wiederholen“ in Monaten; jeder andere
/// Abstand steht dort als „alle … Monate“.
const wiederholungsauswahl = [1, 3, 6, 12, 24];

/// Größter Abstand, den der Termindialog annimmt (20 Jahre).
const hoechsterAbstandMonate = 240;

/// Ob ein Termin mit diesem Abstand eine Reihe ist.
bool wiederholt(int? monate) => monate != null && monate > 0;

/// Das [k]-te Vorkommen einer Reihe (k = 0 ist das erste Datum).
///
/// Jedes Vorkommen wird vom ersten Datum aus gerechnet, damit ein 31. nicht
/// über den Februar dauerhaft zum 28. wird: 31.01., 28.02., 31.03. …
DateTime vorkommenNr(DateTime erstes, int monate, int k) => edate(nurDatum(erstes), k * monate);

/// Letzter Tag, den eine Reihe erreicht. Den Abstand prüft nur der Dialog;
/// ein Tippfehler wie 3000000 Monate, der anders in die Datenbank kommt,
/// liefe sonst über den Bereich von [DateTime] hinaus und bräche die ganze
/// Terminliste mit einer Ausnahme ab.
final _kalenderende = DateTime.utc(9999, 12, 31);

/// Ob das [k]-te Vorkommen nicht hinter [_kalenderende] fällt. Gefragt wird,
/// bevor das Vorkommen gerechnet wird, weil schon diese Rechnung überlaufen
/// kann. Das erste Datum zählt immer.
bool _imKalender(DateTime start, int monate, int k) =>
    k == 0 || k <= (monatsnummer(_kalenderende) - monatsnummer(start)) ~/ monate;

/// Erster Index, dessen Vorkommen nicht vor [ab] liegt – oder der erste
/// hinter [_kalenderende].
///
/// Der Einstieg wird aus dem Monatsabstand ausgerechnet statt gezählt, damit
/// ein Start vor Jahrzehnten nicht mehr kostet als einer im Vorjahr. Er liegt
/// höchstens zwei Schritte vor dem Ziel: Das Vorkommen am Einstieg fällt in
/// einen Monat vor [ab], zwei Schritte weiter in einen Monat danach.
int _ersterIndexAb(DateTime erstes, int monate, DateTime ab) {
  final einstieg = (monatsnummer(ab) - monatsnummer(erstes)) ~/ monate - 1;
  var k = einstieg < 0 ? 0 : einstieg;
  while (_imKalender(erstes, monate, k) && vorkommenNr(erstes, monate, k).isBefore(ab)) {
    k++;
  }
  return k;
}

/// Letztes Vorkommen bis „bis“, ohne „bis“ bis [_kalenderende]; bei
/// einmaligen Terminen das Datum.
DateTime _ende(DateTime erstes, int? monate, DateTime? wiederholenBis) {
  final start = nurDatum(erstes);
  if (!wiederholt(monate)) return start;
  final bis = wiederholenBis == null ? null : nurDatum(wiederholenBis);
  final grenze = bis == null || bis.isAfter(_kalenderende) ? _kalenderende : bis;
  if (grenze.isBefore(start)) return start;
  final n = monate!;
  var k = (monatsnummer(grenze) - monatsnummer(start)) ~/ n;
  // Im Monat der Grenze kann das Vorkommen auf einen späteren Tag fallen.
  if (vorkommenNr(start, n, k).isAfter(grenze)) k--;
  return vorkommenNr(start, n, k);
}

/// Ob das [k]-te Vorkommen [tag] noch zur Reihe gehört. Das erste Datum zählt
/// immer, auch wenn „bis“ davor liegt – so verschwindet ein Termin nie ganz
/// durch einen widersprüchlichen Wert.
bool _gehoertDazu(int k, DateTime tag, DateTime? bis) => k == 0 || bis == null || !tag.isAfter(bis);

/// Alle Vorkommen von [fensterVon] bis [fensterBis] (beide einschließlich),
/// aufsteigend. Vor dem ersten Datum gibt es keines.
///
/// Für die Terminliste ist das Fenster dasselbe wie bei [inVorschau]:
/// [rueckschauTage] Tage vor dem Stichtag bis zum Ende der Vorschau.
List<DateTime> vorkommenImFenster({
  required DateTime erstes,
  required int? monate,
  required DateTime? wiederholenBis,
  required DateTime fensterVon,
  required DateTime fensterBis,
}) {
  final start = nurDatum(erstes);
  final von = nurDatum(fensterVon);
  final bisFenster = nurDatum(fensterBis);
  if (!wiederholt(monate)) {
    return [if (!start.isBefore(von) && !start.isAfter(bisFenster)) start];
  }
  final n = monate!;
  final bis = wiederholenBis == null ? null : nurDatum(wiederholenBis);
  final vorkommen = <DateTime>[];
  for (var k = _ersterIndexAb(start, n, von); _imKalender(start, n, k); k++) {
    final tag = vorkommenNr(start, n, k);
    if (tag.isAfter(bisFenster) || !_gehoertDazu(k, tag, bis)) break;
    vorkommen.add(tag);
  }
  return vorkommen;
}

/// Erstes Vorkommen am oder nach [ab], das nicht in [erledigt] steht; `null`,
/// wenn die Reihe vorher endet oder alle übrigen Vorkommen erledigt sind.
///
/// Jeder Schritt über ein erledigtes Vorkommen verbraucht einen Haken; mehr
/// Schritte, als es Haken gibt, braucht die Suche also nicht.
DateTime? naechstesVorkommen({
  required DateTime erstes,
  required int? monate,
  required DateTime? wiederholenBis,
  required DateTime ab,
  Set<DateTime> erledigt = const {},
}) {
  final start = nurDatum(erstes);
  final abTag = nurDatum(ab);
  final haken = {for (final d in erledigt) nurDatum(d)};
  if (!wiederholt(monate)) {
    return start.isBefore(abTag) || haken.contains(start) ? null : start;
  }
  final n = monate!;
  final bis = wiederholenBis == null ? null : nurDatum(wiederholenBis);
  for (var k = _ersterIndexAb(start, n, abTag); _imKalender(start, n, k); k++) {
    final tag = vorkommenNr(start, n, k);
    if (!_gehoertDazu(k, tag, bis)) return null;
    if (!haken.contains(tag)) return tag;
  }
  return null;
}

/// Letztes Vorkommen der Reihe; `null` bei einer Reihe ohne „bis“, die nie
/// endet. Bei einmaligen Terminen das Datum.
DateTime? letztesVorkommen({
  required DateTime erstes,
  required int? monate,
  required DateTime? wiederholenBis,
}) =>
    wiederholt(monate) && wiederholenBis == null
        ? null
        : _ende(erstes, monate, wiederholenBis);

/// Datum, unter dem ein eigener Termin im Filter „Eigene Termine“ steht und
/// mit dem der Termindialog schließt: das erste offene Vorkommen ab dem
/// [stichtag], ohne Grenze der Vorschau; gibt es keines mehr, das letzte.
DateTime uebersichtsdatum({
  required DateTime erstes,
  required int? monate,
  required DateTime? wiederholenBis,
  required DateTime stichtag,
  Set<DateTime> erledigt = const {},
}) =>
    naechstesVorkommen(
      erstes: erstes,
      monate: monate,
      wiederholenBis: wiederholenBis,
      ab: stichtag,
      erledigt: erledigt,
    ) ??
    // Eine Reihe ohne „bis“ hat ein offenes Vorkommen, weil es nur endlich
    // viele Haken gibt – es sei denn, ihr Abstand reicht über das
    // Kalenderende hinaus; dann endet sie dort.
    _ende(erstes, monate, wiederholenBis);

/// Hilfszeile des Termindialogs zu einer Reihe; `null` bei einmaligen
/// Terminen.
///
/// Sie nennt das nächste offene Vorkommen und die offenen der letzten
/// [rueckschauTage] Tage – die überfälligen Termine, die eine Reihe mit einem
/// Start in der Vergangenheit sofort erzeugt.
String? wiederholungshinweis({
  required DateTime erstes,
  required int? monate,
  required DateTime? wiederholenBis,
  required DateTime stichtag,
  Set<DateTime> erledigt = const {},
}) {
  if (!wiederholt(monate)) return null;
  final heute = nurDatum(stichtag);
  final haken = {for (final d in erledigt) nurDatum(d)};
  final naechster = naechstesVorkommen(
    erstes: erstes,
    monate: monate,
    wiederholenBis: wiederholenBis,
    ab: heute,
    erledigt: haken,
  );
  final letzter = letztesVorkommen(erstes: erstes, monate: monate, wiederholenBis: wiederholenBis);

  if (naechster != null) {
    final text = StringBuffer('Nächster Termin: ${datumText(naechster)}');
    if (wiederholenBis != null && letzter != null) {
      text.write(
        letzter.isAfter(naechster)
            ? ' · letzter am ${datumText(letzter)}'
            : ' · danach keiner mehr',
      );
    }
    final ueberfaellig = [
      for (final d in vorkommenImFenster(
        erstes: erstes,
        monate: monate,
        wiederholenBis: wiederholenBis,
        fensterVon: plusTage(heute, -rueckschauTage),
        fensterBis: plusTage(heute, -1),
      ))
        if (!haken.contains(d)) datumText(d),
    ];
    if (ueberfaellig.isNotEmpty) text.write(' · dazu überfällig: ${ueberfaellig.join(', ')}');
    return text.toString();
  }

  // Ohne nächstes Vorkommen endet die Reihe, am „bis“ oder am Kalenderende.
  final ende = _ende(erstes, monate, wiederholenBis);
  if (ende.isBefore(heute)) {
    final offen = !haken.contains(ende) && tageZwischen(ende, heute) <= rueckschauTage;
    return 'Die Wiederholung ist vorbei – letzter Termin am ${datumText(ende)}'
        '${offen ? ' · noch offen' : ''}';
  }
  return 'Alle Termine der Reihe sind erledigt – letzter am ${datumText(ende)}';
}

/// Rhythmus in Worten, z. B. „monatlich“, „alle 2 Jahre“, „alle 18 Monate“.
String rhythmusText(int? monate) => switch (monate) {
      null || <= 0 => 'einmalig',
      1 => 'monatlich',
      3 => 'vierteljährlich',
      6 => 'halbjährlich',
      12 => 'jährlich',
      final n when n % 12 == 0 => 'alle ${n ~/ 12} Jahre',
      final n => 'alle $n Monate',
    };

/// Kleine zweite Zeile eines eigenen Termins in der Terminliste: Rhythmus,
/// gegebenenfalls „bis“, und die erste nicht leere Zeile der Notiz, z. B.
/// „jährlich bis 10.11.2026“ oder „alle 2 Jahre · Termin bei DEKRA“. `null`,
/// wenn es nichts zu sagen gibt – dann bleibt die Zeile einzeilig.
String? terminzusatz({
  required int? monate,
  required DateTime? wiederholenBis,
  required String? notiz,
}) {
  final notizzeile = notiz?.split('\n').map((z) => z.trim()).where((z) => z.isNotEmpty).firstOrNull;
  final teile = [
    if (wiederholt(monate))
      '${rhythmusText(monate)}'
          '${wiederholenBis == null ? '' : ' bis ${datumText(wiederholenBis)}'}',
    ?notizzeile,
  ];
  return teile.isEmpty ? null : teile.join(' · ');
}
