import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import 'monatswert.dart';

/// Ab dieser Differenz in Euro gilt ein Eingang bzw. eine Abbuchung als
/// abweichend.
const eingangToleranz = 1.0;

/// Weicht eine Buchung stärker vom geplanten Betrag ab (Anteil, 0,25 = 25 %),
/// gehört sie nicht zu diesem Posten – etwa eine Sonderzahlung in derselben
/// Kategorie. Gilt für Eingang bzw. Abbuchung gleich.
const eingangHoechstabweichung = 0.25;

/// So viele Monate bis zum Stichtag durchsucht der Abgleich nach einem Eingang
/// bzw. einer Abbuchung.
const eingangMonate = 3;

/// Was der Abgleich von einer geplanten Einnahme braucht.
typedef GeplanteEinnahme = ({
  int id,
  String kategorie,
  double betrag,
  int? zahlungenProJahr,
  DateTime? beginn,
  DateTime? ende,
});

/// Eine Einnahme-Buchung des Haushaltsbuchs.
typedef Einnahmebuchung = ({DateTime datum, String kategorie, double betrag});

/// Der jüngste Eingang zu einer geplanten Einnahme.
class Eingang {
  const Eingang({required this.monat, required this.betrag, required this.geplant});

  /// Monatserster des Monats, in dem der Betrag einging.
  final DateTime monat;

  /// Der gebuchte Betrag.
  final double betrag;

  /// Der Betrag laut Plan.
  final double geplant;

  /// Eingang minus Plan, auf Cent gerundet.
  double get abweichung => round(betrag - geplant, 2);

  bool get abweichend => abweichung.abs() >= eingangToleranz;
}

/// Ordnet jedem monatlichen Posten die Buchung seines jüngsten Monats zu.
/// Wert: der Monat, der Index der Buchung in [buchungen] und der Planbetrag.
///
/// Teilnehmen Posten, die zwölfmal im Jahr mit einem Betrag über 0 fällig
/// sind und am [stichtag] laufen. Eine Buchung gehört zu einem Posten, wenn
/// Kategorie und Monat passen und der Betrag höchstens um
/// [eingangHoechstabweichung] abweicht. Teilen sich mehrere Posten eine
/// Kategorie, bekommt jeder die Buchung mit dem nächstliegenden Betrag; jede
/// Buchung gehört höchstens zu einem Posten. Durchsucht werden der Monat des
/// Stichtags und die Monate davor ([eingangMonate]).
Map<int, ({DateTime monat, int buchung, double geplant})> postenbuchungenZuordnen({
  required Iterable<GeplanteEinnahme> posten,
  required List<Einnahmebuchung> buchungen,
  required DateTime stichtag,
}) {
  final offen = [
    for (final e in posten)
      if (e.zahlungenProJahr == 12 &&
          e.betrag > 0 &&
          postenstatus(beginn: e.beginn, ende: e.ende, tag: stichtag) == Postenstatus.aktiv)
        e,
  ];
  final ergebnis = <int, ({DateTime monat, int buchung, double geplant})>{};
  for (var zurueck = 0; zurueck < eingangMonate && offen.isNotEmpty; zurueck++) {
    final monat = edate(monatsanfang(stichtag), -zurueck);
    // Index in [buchungen] statt der Buchung selbst, damit der Aufrufer
    // weitere Angaben der Buchung nachschlagen kann.
    final imMonat = [
      for (final (j, b) in buchungen.indexed)
        if (monatsnummer(b.datum) == monatsnummer(monat) && !b.datum.isAfter(stichtag)) j,
    ];
    // Alle Paare aus offenem Posten und passender Buchung, die
    // nächstliegenden Beträge zuerst.
    final paare = [
      for (final e in offen)
        if (aktivImMonat(beginn: e.beginn, ende: e.ende, monat: monat))
          for (final (i, j) in imMonat.indexed)
            if (buchungen[j].kategorie == e.kategorie &&
                (buchungen[j].betrag - e.betrag).abs() <= e.betrag * eingangHoechstabweichung)
              (einnahme: e, buchung: i, abstand: (buchungen[j].betrag - e.betrag).abs()),
    ]..sort((a, b) => a.abstand.compareTo(b.abstand));
    final vergeben = <int>{};
    for (final paar in paare) {
      final id = paar.einnahme.id;
      if (ergebnis.containsKey(id) || !vergeben.add(paar.buchung)) continue;
      ergebnis[id] = (
        monat: monat,
        buchung: imMonat[paar.buchung],
        geplant: paar.einnahme.betrag,
      );
    }
    offen.removeWhere((e) => ergebnis.containsKey(e.id));
  }
  return ergebnis;
}

/// Vergleicht jede monatliche Einnahme, die am [stichtag] läuft, mit ihrem
/// jüngsten Eingang im Haushaltsbuch. Das Ergebnis ordnet der Kennung einer
/// Einnahme ihren Eingang zu; fehlt sie, gab es nichts zu vergleichen.
///
/// Eine Buchung gehört zu einer Einnahme, wenn Kategorie und Monat passen und
/// der Betrag höchstens um [eingangHoechstabweichung] abweicht. Teilen sich
/// mehrere Einnahmen eine Kategorie, bekommt jede die Buchung mit dem
/// nächstliegenden Betrag. Durchsucht werden der Monat des Stichtags und die
/// Monate davor ([eingangMonate]); ein fehlender Eingang ist kein Befund.
Map<int, Eingang> gleicheEinnahmenAb({
  required Iterable<GeplanteEinnahme> einnahmen,
  required Iterable<Einnahmebuchung> buchungen,
  required DateTime stichtag,
}) {
  final liste = buchungen.toList();
  return {
    for (final MapEntry(key: id, value: z)
        in postenbuchungenZuordnen(posten: einnahmen, buchungen: liste, stichtag: stichtag)
            .entries)
      id: Eingang(monat: z.monat, betrag: liste[z.buchung].betrag, geplant: z.geplant),
  };
}
