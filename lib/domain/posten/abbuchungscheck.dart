// Flutter reicht das Paket „characters“ weiter; ein eigener Eintrag in den
// Abhängigkeiten wäre nur für diese eine Zählung nötig.
import 'package:flutter/widgets.dart' show StringCharacters;

import 'einnahmencheck.dart';

/// Ein geplanter monatlicher Posten der Ausgaben (gleiche Form wie bei den Einnahmen).
typedef GeplanteAusgabe = GeplanteEinnahme;

/// Eine Ausgabe-Buchung des Haushaltsbuchs mit ihrer Beschreibung.
typedef Ausgabebuchung = ({DateTime datum, String kategorie, double betrag, String beschreibung});

/// Höchstzahl der Zeichen (nach `characters`) der Beschreibung in Band und Tooltip.
const abbuchungBeschreibungMax = 60;

/// Die zugeordnete Abbuchung eines festen monatlichen Postens.
class Abbuchung extends Eingang {
  const Abbuchung({
    required super.monat,
    required super.betrag,
    required super.geplant,
    required this.beschreibung,
  });

  /// Beschreibung der zugeordneten Buchung, wie gespeichert.
  final String beschreibung;
}

/// Wie [gleicheEinnahmenAb], für feste monatliche Ausgaben. Welche Posten
/// (Kostenart „Fix“) und welche Buchungen (Typ „Ausgabe“) teilnehmen, wählt der Aufrufer.
Map<int, Abbuchung> gleicheAusgabenAb({
  required Iterable<GeplanteAusgabe> ausgaben,
  required List<Ausgabebuchung> buchungen,
  required DateTime stichtag,
}) {
  // Gleiche Reihenfolge wie [buchungen]: Der Kern liefert den Index, über den
  // Betrag und Beschreibung nachgeschlagen werden – auch bei gleichen Beträgen.
  final saetze = <Einnahmebuchung>[
    for (final b in buchungen) (datum: b.datum, kategorie: b.kategorie, betrag: b.betrag),
  ];
  return {
    for (final MapEntry(key: id, value: z)
        in postenbuchungenZuordnen(posten: ausgaben, buchungen: saetze, stichtag: stichtag)
            .entries)
      id: Abbuchung(
        monat: z.monat,
        betrag: buchungen[z.buchung].betrag,
        geplant: z.geplant,
        beschreibung: buchungen[z.buchung].beschreibung,
      ),
  };
}

/// Die Beschreibung für Band und Tooltip: jeder Lauf von Leerraum (auch
/// Zeilenumbruch) wird ein Leerzeichen, der Rand wird abgeschnitten; mehr als
/// [abbuchungBeschreibungMax] Zeichen werden auf diese gekürzt und mit „…“ beendet.
String abbuchungsbeschreibung(String beschreibung) {
  final bereinigt = beschreibung.replaceAll(RegExp(r'\s+'), ' ').trim();
  final zeichen = bereinigt.characters;
  if (zeichen.length <= abbuchungBeschreibungMax) return bereinigt;
  return '${zeichen.take(abbuchungBeschreibungMax)}…';
}
