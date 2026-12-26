import '../../data/buchungen_repository.dart';
import '../../data/db/datenbank.dart';
import '../../domain/ausgabe/tabellenausgabe.dart';
import '../../domain/konten/konten.dart' show kontoVon;
import 'buchung_dialog.dart' show kontoname;

/// Die Buchungen [sichtbar] zum Herausgeben: genau diese, in dieser Reihenfolge.
///
/// [konten] sind alle Konten nach ihrer Nummer. Mit nur einem Konto ist es
/// `null`; dann fehlen die Spalten „Konto“ und „Gegenkonto“, wie in der Liste.
/// Eine Buchung ohne eigenes Konto steht auf dem [bestandskonto], dem Konto aus
/// der Umstellung; gibt es das nicht, bleibt das Feld leer.
Ausgabetabelle buchungstabelle(
  List<BuchungZeile> sichtbar, {
  required Map<int, KontoZeile>? konten,
  required int? bestandskonto,
}) =>
    Ausgabetabelle(
      kopf: [
        'Datum',
        'Beschreibung',
        if (konten != null) ...['Konto', 'Gegenkonto'],
        'Kategorie',
        'Typ',
        'Betrag',
      ],
      zeilen: [
        for (final b in sichtbar)
          [
            Datumszelle(b.datum),
            Textzelle(b.beschreibung),
            if (konten != null) ...[
              Textzelle(_kontoname(
                bestandskonto == null ? b.kontoId : kontoVon(b.kontoId, bestandskonto),
                konten,
              )),
              // Auch 0 heißt „kein Gegenkonto gewählt“, wie in der Liste.
              Textzelle(_kontoname(b.gegenkontoId == 0 ? null : b.gegenkontoId, konten)),
            ],
            Textzelle(b.kategorie),
            Textzelle(b.typ),
            Betragszelle(angezeigterBetrag(b)),
          ],
      ],
    );

/// Der bloße Name des Kontos [id], auch bei einem geschlossenen: So bleibt er
/// in jeder Zeile gleich, und ein Tabellenprogramm fasst sie zusammen.
String _kontoname(int? id, Map<int, KontoZeile> konten) =>
    id == null ? '' : kontoname(id, konten.values);

/// Der Betrag, wie ihn die Liste des Haushaltsbuchs zeigt: Eine Erstattung
/// steht mit Minus, wie sie in den Ausgaben zählt, alles andere wie gespeichert.
double angezeigterBetrag(BuchungZeile b) =>
    buchungswirkung(b.typ) == Buchungswirkung.erstattung ? -b.betrag : b.betrag;

/// Der vorgeschlagene Name der Datei: „Haushaltsbuch 2027-03.csv“ für einen
/// Monat, „Haushaltsbuch 2027.csv“ ohne [monat] für das ganze Jahr. Mit
/// [auswahl] – ein Typ, ein Konto oder eine Suche ist gesetzt – sagt der Name,
/// dass nicht alle Buchungen darin stehen: „Haushaltsbuch 2027-03 Auswahl.csv“.
String buchungsdateiname({required int jahr, int? monat, required bool auswahl}) {
  final zeitraum = monat == null ? '$jahr' : '$jahr-${'$monat'.padLeft(2, '0')}';
  return 'Haushaltsbuch $zeitraum${auswahl ? ' Auswahl' : ''}.csv';
}
