import 'dart:convert';
import 'dart:typed_data';

import '../../core/format.dart';

/// Eine Zelle einer Liste, die als Datei oder über die Zwischenablage die App
/// verlässt. Die Art entscheidet über die Schreibweise und darüber, ob der
/// Schutz vor Formeln greift: Er gilt nur für Texte, die jemand eingetippt oder
/// eingelesen hat – ein negativer Betrag bleibt eine Zahl.
sealed class Zelle {
  const Zelle();
}

/// Freier Text.
final class Textzelle extends Zelle {
  const Textzelle(this.text);

  final String text;
}

/// Ein Geldbetrag; `null` ergibt ein leeres Feld.
final class Betragszelle extends Zelle {
  const Betragszelle(this.betrag);

  final double? betrag;
}

/// Ein Kalendertag; `null` ergibt ein leeres Feld.
final class Datumszelle extends Zelle {
  const Datumszelle(this.datum);

  final DateTime? datum;
}

/// Eine ganze Zahl wie ein Jahr; `null` ergibt ein leeres Feld.
final class Ganzzahlzelle extends Zelle {
  const Ganzzahlzelle(this.zahl);

  final int? zahl;
}

/// Eine Liste zum Herausgeben: eine Kopfzeile und die Zeilen darunter. Summen,
/// Titel und der Tag der Ausgabe gehören nicht hinein, damit ein
/// Tabellenprogramm sie ohne Nacharbeit sortiert und zusammenzählt.
class Ausgabetabelle {
  const Ausgabetabelle({required this.kopf, required this.zeilen});

  final List<String> kopf;
  final List<List<Zelle>> zeilen;

  /// Ob es außer der Kopfzeile nichts auszugeben gibt.
  bool get istLeer => zeilen.isEmpty;
}

const _zeilenende = '\r\n';

/// Kennung am Dateianfang, an der Excel UTF-8 erkennt; ohne sie wären die
/// Umlaute entstellt.
const _utf8Kennung = [0xEF, 0xBB, 0xBF];

/// Mit diesen Zeichen am Anfang liest ein Tabellenprogramm einen Text als
/// Formel.
const _formelzeichen = ['=', '+', '-', '@', '\t', '\r'];

final _umbruchOderTabulator = RegExp('\r\n|[\r\n\t]');
final _brauchtAnfuehrung = RegExp('[;"\r\n]');

/// Der Inhalt einer CSV-Datei mit Semikolon, noch ohne Kennung am Anfang.
String csvText(Ausgabetabelle t) => _text(t, ';', _csvFeld);

/// Die CSV-Datei, wie sie gespeichert wird: UTF-8 mit Kennung am Anfang.
Uint8List csvBytes(Ausgabetabelle t) =>
    Uint8List.fromList([..._utf8Kennung, ...utf8.encode(csvText(t))]);

/// Dieselbe Tabelle für die Zwischenablage: Felder mit Tabulator getrennt.
String kopiertext(Ausgabetabelle t) => _text(t, '\t', _kopierfeld);

String _text(Ausgabetabelle t, String trenner, String Function(Zelle) feld) {
  final zeilen = [
    [for (final name in t.kopf) Textzelle(name)],
    ...t.zeilen,
  ];
  return [for (final zeile in zeilen) zeile.map(feld).join(trenner) + _zeilenende].join();
}

/// Anführungszeichen stehen nur, wo das Feld sonst zerfiele.
String _csvFeld(Zelle zelle) {
  final text = _inhalt(zelle);
  return text.contains(_brauchtAnfuehrung) ? '"${text.replaceAll('"', '""')}"' : text;
}

/// In der Zwischenablage gibt es keine umschließenden Anführungszeichen: Ein
/// Umbruch oder Tabulator im Text begänne eine neue Zelle und wird deshalb zum
/// Leerzeichen. Ein Anführungszeichen am Anfang kann ein Tabellenprogramm als
/// Beginn eines eingefassten Felds lesen und mehrere Zellen zusammenziehen;
/// davor schützt derselbe Apostroph wie vor Formeln.
String _kopierfeld(Zelle zelle) {
  final text = _inhalt(zelle);
  final geschuetzt = zelle is Textzelle && text.startsWith('"') ? "'$text" : text;
  return geschuetzt.replaceAll(_umbruchOderTabulator, ' ');
}

/// Der Text der Zelle samt Schutz vor Formeln. Der Schutz richtet sich nach dem
/// ursprünglichen Text und kommt deshalb vor allem anderen.
String _inhalt(Zelle zelle) => switch (zelle) {
      Textzelle(:final text) => _formelzeichen.any(text.startsWith) ? "'$text" : text,
      Betragszelle(:final betrag) => betrag == null ? '' : betragOhneTausender(betrag),
      Datumszelle(:final datum) => datum == null ? '' : datumText(datum),
      Ganzzahlzelle(:final zahl) => zahl == null ? '' : '$zahl',
    };
