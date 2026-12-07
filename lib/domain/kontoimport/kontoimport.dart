import '../../core/excel/suchmuster.dart';
import '../budget/budget.dart' show kategorieKreditraten;

/// Wohin eine importierte Buchung gehört (Kontoimport, Spalte „Ziel“).
enum Importziel {
  haushaltsbuch('Haushaltsbuch'),
  zahlungen('Zahlungen');

  const Importziel(this.bezeichnung);

  /// So steht das Ziel in der Finanzmappe und in der Datenbank.
  final String bezeichnung;

  /// Das Ziel zu seinem Text; `null` bei leerem oder unbekanntem Text.
  static Importziel? von(String text) {
    for (final ziel in values) {
      if (ziel.bezeichnung == text) return ziel;
    }
    return null;
  }
}

/// Eine Zeile von tblStichworte: Steht [stichwort] im Text einer Buchung,
/// bekommt sie [kategorie] und geht nach [ziel].
class Stichwort {
  const Stichwort({required this.stichwort, required this.kategorie, required this.ziel});

  final String stichwort;
  final String kategorie;
  final Importziel ziel;

  /// Excel: `ISTZAHL(SUCHEN([Stichwort]; Text))`. Ein leeres Stichwort passt
  /// in der App nie – in der Mappe träfe eine leere Tabellenzeile jeden Text.
  bool passtZu(String text) => stichwort.isNotEmpty && enthaeltMuster(text, stichwort);
}

/// Eine eingelesene Buchung – die Eingabespalten von tblImport.
class Umsatz {
  const Umsatz({
    required this.buchungstag,
    required this.text,
    required this.betrag,
    this.kategorieManuell = '',
    this.zielManuell,
  });

  final DateTime buchungstag;

  /// Verwendungszweck / Empfänger.
  final String text;

  /// Betrag mit Vorzeichen: positiv ist eine Einnahme, negativ eine Ausgabe.
  final double betrag;

  /// Von Hand gewählte Kategorie; leer heißt „über die Stichwörter“.
  final String kategorieManuell;

  /// Von Hand gewähltes Ziel – eine Ergänzung der App; `null` heißt „wie in
  /// der Mappe aus Stichwort und Kategorie“.
  final Importziel? zielManuell;

  /// Excel: `WENN([Betrag]>0;"Einnahme";"Ausgabe")`.
  bool get einnahme => betrag > 0;

  /// Excel: `ABS([Betrag])` – so steht der Betrag im Haushaltsbuch.
  double get betragAbsolut => betrag.abs();
}

/// Ein schon erfasster Eintrag im Haushaltsbuch oder bei den Zahlungen.
typedef Erfasst = ({DateTime datum, double betrag});

/// Status einer importierten Buchung (Kontoimport, Spalte „Status“).
enum Importstatus {
  /// „neu → Haushaltsbuch“
  neuHaushaltsbuch,

  /// „neu → Zahlungen“
  neuZahlungen,

  /// „⚠ Kategorie fehlt“
  kategorieFehlt,

  /// „bereits erfasst“
  bereitsErfasst;

  bool get neu => this == neuHaushaltsbuch || this == neuZahlungen;
}

/// Eine importierte Buchung mit dem, was die Mappe dazu ausrechnet.
class Umsatzpruefung {
  const Umsatzpruefung({required this.umsatz, this.stichwort, required this.bereitsErfasst});

  final Umsatz umsatz;

  /// Das erste Stichwort, das im Text vorkommt.
  final Stichwort? stichwort;

  /// Im Haushaltsbuch oder bei den Zahlungen steht schon ein Eintrag mit
  /// gleichem Datum und gleichem Betrag.
  final bool bereitsErfasst;

  /// Spalte „Kategorie“: die von Hand gewählte, sonst die des Stichworts;
  /// `null` entspricht „⚠ zuordnen“.
  String? get kategorie =>
      umsatz.kategorieManuell.isNotEmpty ? umsatz.kategorieManuell : stichwort?.kategorie;

  /// Spalte „Ziel“: das Ziel des Stichworts; ohne Stichwort gehen Kreditraten
  /// zu den Zahlungen und alles andere ins Haushaltsbuch.
  Importziel get ziel =>
      umsatz.zielManuell ??
      stichwort?.ziel ??
      (kategorie == kategorieKreditraten ? Importziel.zahlungen : Importziel.haushaltsbuch);

  /// Spalte „Status“.
  Importstatus get status {
    if (bereitsErfasst) return Importstatus.bereitsErfasst;
    if (kategorie == null) return Importstatus.kategorieFehlt;
    return ziel == Importziel.zahlungen
        ? Importstatus.neuZahlungen
        : Importstatus.neuHaushaltsbuch;
  }
}

/// Der Kontoimport der Finanzmappe (Blatt „Kontoimport“): Kategorien über
/// Stichwörter, Ziel und Status jeder Zeile und die Import-Übersicht.
class Kontoimport {
  const Kontoimport._(this.zeilen);

  /// Prüft [umsaetze] gegen die [stichworte] – das erste passende zählt – und
  /// gegen das, was im Haushaltsbuch ([buchungen]) und bei den [zahlungen]
  /// schon steht.
  factory Kontoimport.berechne({
    required List<Umsatz> umsaetze,
    required List<Stichwort> stichworte,
    required Iterable<Erfasst> buchungen,
    required Iterable<Erfasst> zahlungen,
  }) {
    final erfasst = {
      for (final e in buchungen.followedBy(zahlungen)) dublettenschluessel(e.datum, e.betrag),
    };
    return Kontoimport._([
      for (final u in umsaetze)
        Umsatzpruefung(
          umsatz: u,
          stichwort: _erstes(stichworte, u.text),
          bereitsErfasst: erfasst.contains(dublettenschluessel(u.buchungstag, u.betragAbsolut)),
        ),
    ]);
  }

  /// Die Zeilen in der Reihenfolge der Eingabe.
  final List<Umsatzpruefung> zeilen;

  int _anzahl(bool Function(Importstatus) passt) => zeilen.where((z) => passt(z.status)).length;

  /// „Neue Buchungen“ (Kontoimport!M30).
  int get neu => _anzahl((s) => s.neu);

  /// „Ohne Kategorie“ (Kontoimport!M31, als `KI_Offen` auch im Dashboard).
  int get ohneKategorie => _anzahl((s) => s == Importstatus.kategorieFehlt);

  /// „Bereits erfasst“ (Kontoimport!M32).
  int get bereitsErfasst => _anzahl((s) => s == Importstatus.bereitsErfasst);

  static Stichwort? _erstes(List<Stichwort> stichworte, String text) {
    for (final s in stichworte) {
      if (s.passtZu(text)) return s;
    }
    return null;
  }
}

/// Tag und Betrag in Cent – so vergleicht die Mappe mit `ZÄHLENWENNS`.
/// Buchungen und Zahlungen stehen mit positivem Betrag, ein Umsatz wird mit
/// seinem Absolutbetrag verglichen.
String dublettenschluessel(DateTime datum, double betrag) =>
    '${datum.year}-${datum.month}-${datum.day}|${(betrag * 100).round()}';

/// Welche der [gelesen]en Umsätze noch nicht in der Importliste ([vorhanden])
/// stehen. Gleich ist, was in Tag, Text und Betrag übereinstimmt; kommt eine
/// Buchung in der Datei öfter vor als in der Liste, bleibt der Überschuss –
/// zwei gleiche Einkäufe am selben Tag gehen also nicht verloren.
List<Umsatz> neueUmsaetze(List<Umsatz> gelesen, Iterable<Umsatz> vorhanden) {
  String schluessel(Umsatz u) => '${dublettenschluessel(u.buchungstag, u.betrag)}|${u.text}';
  final offen = <String, int>{};
  for (final u in vorhanden) {
    offen.update(schluessel(u), (n) => n + 1, ifAbsent: () => 1);
  }
  final neu = <Umsatz>[];
  for (final u in gelesen) {
    final s = schluessel(u);
    final n = offen[s] ?? 0;
    if (n > 0) {
      offen[s] = n - 1;
    } else {
      neu.add(u);
    }
  }
  return neu;
}

/// Ein Vertrag oder Kredit, auf den eine Zahlung gebucht werden kann.
class Zahlungsziel {
  const Zahlungsziel({
    required this.name,
    this.anbieter = '',
    required this.kredit,
    this.endetAm,
    this.nummer = '',
  });

  /// Name des Vertrags oder Kredits – die „Zuordnung“ einer Zahlung.
  final String name;

  /// Anbieter des Vertrags bzw. Bank des Kredits.
  final String anbieter;

  /// Kredit (`true`) oder Vertrag (`false`).
  final bool kredit;

  /// Letzter Tag eines Vertrags mit Enddatum; danach gebuchte Zahlungen
  /// schlägt die App ihm nicht mehr zu. Kredite haben keines.
  final DateTime? endetAm;

  /// Vertragsnummer eines Vertrags; leer, wenn keine bekannt ist. Kredite
  /// haben keine.
  final String nummer;
}

/// Schlägt vor, auf welchen Vertrag oder Kredit eine Zahlung mit diesem [text]
/// gehört: der eine, dessen Name im Text steht – sonst der eine, dessen
/// Anbieter im Text steht – sonst der eine, dessen Vertragsnummer im Text
/// steht. Bei keinem oder mehreren Treffern geht es zur nächsten Stufe; findet
/// keine genau einen, gibt es keinen Vorschlag. (Die Mappe überlässt die
/// Zuordnung dem Blatt „Zahlungen“.)
///
/// Mit [buchungstag] zählen Verträge nicht mit, die vor diesem Tag geendet
/// haben – so wird auch ein zweiter Vertrag desselben Anbieters eindeutig,
/// und ein beendeter Vertrag kommt auch über seine Nummer nicht.
Zahlungsziel? zuordnungsvorschlag(
  String text,
  List<Zahlungsziel> ziele, {
  DateTime? buchungstag,
}) {
  final moegliche = [
    for (final z in ziele)
      if (buchungstag == null || !(z.endetAm?.isBefore(buchungstag) ?? false)) z,
  ];
  final klein = text.toLowerCase();
  Zahlungsziel? einziger(String Function(Zahlungsziel) merkmal) {
    final treffer = [
      for (final z in moegliche)
        if (merkmal(z).trim().isNotEmpty && klein.contains(merkmal(z).trim().toLowerCase())) z,
    ];
    return treffer.length == 1 ? treffer.single : null;
  }

  return einziger((z) => z.name) ??
      einziger((z) => z.anbieter) ??
      _einzigerUeberNummer(text, moegliche);
}

/// Der eine Vertrag, dessen Nummer als eigenes Wort im [text] steht. Kurze
/// Nummern zählen nicht, weil sie zu leicht zufällig in einem Text stehen:
/// Reine Ziffernfolgen brauchen 6 Zeichen, gemischte 4.
Zahlungsziel? _einzigerUeberNummer(String text, List<Zahlungsziel> ziele) {
  final treffer = [
    for (final z in ziele)
      if (_nummerTrifft(z.nummer.trim(), text)) z,
  ];
  return treffer.length == 1 ? treffer.single : null;
}

bool _nummerTrifft(String nummer, String text) {
  if (nummer.isEmpty) return false;
  final nurZiffern = RegExp(r'^[0-9]+$').hasMatch(nummer);
  if (nummer.length < (nurZiffern ? 6 : 4)) return false;
  // Davor und danach darf weder ein Buchstabe noch eine Ziffer stehen.
  return RegExp(
    '(?<![\\p{L}\\p{N}])${RegExp.escape(nummer)}(?![\\p{L}\\p{N}])',
    caseSensitive: false,
    unicode: true,
  ).hasMatch(text);
}
