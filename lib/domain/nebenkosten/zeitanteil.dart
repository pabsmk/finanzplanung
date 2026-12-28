import '../../core/excel/datum.dart';

typedef Tagesspanne = ({DateTime von, DateTime bis});

/// Welcher Teil des Zeitraums genutzt wurde, in Tagen oder Monaten.
typedef Nutzungsanteil = ({double teil, double ganz, bool inMonaten});

/// Monate vom ersten bis zum letzten Tag; ein angefangener zählt nach Tagen.
double monateImZeitraum(DateTime von, DateTime bis) {
  if (nurDatum(bis).isBefore(nurDatum(von))) return 0;
  final tageErster = tageImMonat(von.year, von.month);
  final tageLetzter = tageImMonat(bis.year, bis.month);
  final abstand = monatsnummer(bis) - monatsnummer(von);
  if (abstand == 0) {
    final tage = bis.day - von.day + 1;
    return tage == tageErster ? 1 : tage / tageErster;
  }
  // Volle Monate zählen als ganze Zahl, damit ein Jahr genau 12 ergibt.
  var volle = abstand - 1;
  var angefangen = 0.0;
  if (von.day == 1) {
    volle++;
  } else {
    angefangen += (tageErster - von.day + 1) / tageErster;
  }
  if (bis.day == tageLetzter) {
    volle++;
  } else {
    angefangen += bis.day / tageLetzter;
  }
  return volle + angefangen;
}

/// Die Zeit der Nutzung im Zeitraum; `null`, wenn nichts aufzuteilen ist.
Tagesspanne? nutzungszeit({
  required DateTime? von,
  required DateTime? bis,
  required DateTime? nutzungVon,
  required DateTime? nutzungBis,
}) {
  if (von == null || bis == null || nutzungVon == null && nutzungBis == null) return null;
  final beginn = nurDatum(von);
  final ende = nurDatum(bis);
  final erster = _spaeter(beginn, nurDatum(nutzungVon ?? von));
  final letzter = _frueher(ende, nurDatum(nutzungBis ?? bis));
  if (letzter.isBefore(erster)) return null;
  return erster == beginn && letzter == ende ? null : (von: erster, bis: letzter);
}

/// Einzug oder letzter [tag] einer Wohnung, wenn er in den Zeitraum fällt, auch an
/// dessen Rand; sonst `null`, ebenso ohne vollständigen Zeitraum.
DateTime? tagImZeitraum(DateTime? tag, {required DateTime? von, required DateTime? bis}) =>
    tag == null || von == null || bis == null || tag.isBefore(von) || tag.isAfter(bis)
        ? null
        : tag;

/// Die Monate, für die ein monatlicher Betrag der Vorauszahlung zählt: ohne Ein-
/// oder Auszug die vollen Monate des Zeitraums, sonst die der Nutzung, auch wenn
/// die Kosten nach Tagen geteilt werden; 0 ohne gültigen Zeitraum.
double vorauszahlungsmonate({
  required DateTime? von,
  required DateTime? bis,
  required DateTime? nutzungVon,
  required DateTime? nutzungBis,
}) {
  if (von == null || bis == null || bis.isBefore(von)) return 0;
  final zeit = nutzungszeit(von: von, bis: bis, nutzungVon: nutzungVon, nutzungBis: nutzungBis);
  return zeit == null
      ? datedifMonate(von, plusTage(bis, 1)).toDouble()
      : monateImZeitraum(zeit.von, zeit.bis);
}

/// Ob eine Nutzung eingetragen ist, die nicht in den Zeitraum fällt.
bool nutzungAusserhalb({
  required DateTime? von,
  required DateTime? bis,
  required DateTime? nutzungVon,
  required DateTime? nutzungBis,
}) {
  if (nutzungVertauscht(nutzungVon: nutzungVon, nutzungBis: nutzungBis)) return true;
  if (von == null || bis == null || nurDatum(bis).isBefore(nurDatum(von))) return false;
  return nutzungVon != null && nurDatum(nutzungVon).isAfter(nurDatum(bis)) ||
      nutzungBis != null && nurDatum(nutzungBis).isBefore(nurDatum(von));
}

/// Ob das Ende der Nutzung vor ihrem Beginn liegt; [nutzungAusserhalb] ist dann
/// ebenfalls wahr.
bool nutzungVertauscht({required DateTime? nutzungVon, required DateTime? nutzungBis}) =>
    nutzungVon != null &&
    nutzungBis != null &&
    nurDatum(nutzungBis).isBefore(nurDatum(nutzungVon));

/// Der genutzte Teil des Zeitraums, nach Tagen oder mit [inMonaten] nach
/// Monaten; `null`, wenn nichts aufzuteilen ist.
Nutzungsanteil? nutzungsanteil({
  required DateTime? von,
  required DateTime? bis,
  required DateTime? nutzungVon,
  required DateTime? nutzungBis,
  required bool inMonaten,
}) {
  final zeit = nutzungszeit(von: von, bis: bis, nutzungVon: nutzungVon, nutzungBis: nutzungBis);
  if (zeit == null || von == null || bis == null) return null;
  double laenge(DateTime erster, DateTime letzter) => inMonaten
      ? monateImZeitraum(erster, letzter)
      : tageZwischen(erster, letzter) + 1.0;
  return (teil: laenge(zeit.von, zeit.bis), ganz: laenge(von, bis), inMonaten: inMonaten);
}

/// Ob zwei Zeiträume gleich viele Monate umfassen. Zwei volle Jahre sind immer
/// gleich lang, auch wenn sie mitten in einem Februar wechseln und einer davon 29
/// Tage hat.
bool gleichLang(Tagesspanne a, Tagesspanne b) =>
    _istVollesJahr(a) && _istVollesJahr(b) ||
    (monateImZeitraum(a.von, a.bis) - monateImZeitraum(b.von, b.bis)).abs() < 1e-9;

bool _istVollesJahr(Tagesspanne s) => plusTage(nurDatum(s.bis), 1) == edate(nurDatum(s.von), 12);

DateTime _spaeter(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

DateTime _frueher(DateTime a, DateTime b) => a.isBefore(b) ? a : b;
