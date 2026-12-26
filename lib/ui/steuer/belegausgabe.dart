import '../../data/nebenkosten_repository.dart' show belegherkunftNebenkosten;
import '../../domain/ausgabe/tabellenausgabe.dart';
import '../../domain/steuer/steuerbelege.dart';
import 'steuer_anbieter.dart';

/// Alle Belege des Steuerjahres zum Herausgeben, in der Reihenfolge der Liste
/// und samt denen aus der laufenden Nebenkostenabrechnung. Filter und Suche der
/// Liste ändern daran nichts; gemeinsame Belege stehen mit dem ganzen Betrag da.
///
/// [quellen] ist `null`, wenn sich die Verbindung zu Buchungen und Zahlungen
/// nicht lesen lässt: Die Herkunft bleibt dann leer, statt „von Hand“ zu
/// behaupten.
Ausgabetabelle belegtabelle(Steueruebersicht u, Belegquellen? quellen) => Ausgabetabelle(
      kopf: const [
        'Steuerjahr',
        'Datum',
        'Beschreibung',
        'Steuerkategorie',
        'Bereich',
        'Anlage',
        'Person',
        'Betrag',
        'Erstattung',
        'Absetzbar',
        'Beleg vorhanden',
        'Notiz',
        'Herkunft',
      ],
      zeilen: [
        for (final b in u.belege)
          [
            Ganzzahlzelle(b.steuerjahr),
            Datumszelle(b.datum),
            Textzelle(b.beschreibung),
            Textzelle(b.kategorie),
            Textzelle(switch (b.bereich) {
              final bereich? => bereichText(bereich),
              null => '',
            }),
            Textzelle(b.anlage),
            Textzelle(u.personenname(b.person)),
            Betragszelle(b.betrag),
            // Ohne Erstattung bleibt das Feld leer.
            Betragszelle(b.erstattung == 0 ? null : b.erstattung),
            Betragszelle(b.absetzbar),
            Textzelle(b.belegVorhanden ? 'Ja' : 'Nein'),
            Textzelle(b.notiz),
            Textzelle(_herkunft(b, quellen)),
          ],
      ],
    );

/// Woher ein Beleg stammt. Aus der Nebenkostenabrechnung sagt es der Beleg
/// selbst; sonst zählt nur eine Buchung oder Zahlung, die es noch gibt – nicht,
/// was in der Spalte `herkunft` steht.
String _herkunft(Steuerbeleg b, Belegquellen? quellen) {
  if (b.automatisch || b.herkunft == belegherkunftNebenkosten) return 'Nebenkostenabrechnung';
  if (quellen == null) return '';
  return switch (quellen.quelleZuBeleg[b.id]) {
    Buchungsquelle() => 'Haushaltsbuch',
    Zahlungsquelle() => 'Vertragszahlung',
    null => 'von Hand',
  };
}

/// Der vorgeschlagene Name der Datei, z. B. „Steuerbelege 2027.csv“.
String belegdateiname(int steuerjahr) => 'Steuerbelege $steuerjahr.csv';
