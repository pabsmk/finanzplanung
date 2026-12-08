import '../budget/budget.dart' show kategorieKreditraten;

/// Name der Sammelzeile für Sondertilgungen und Zahlungen ohne Vertrag.
const zeileOhneZuordnung = 'Sondertilgungen / ohne Zuordnung';

/// Eine Ausgabe für die Tabelle. [kategorie] `null`: Sammelzeile [zeileOhneZuordnung].
/// [betrag] mit Vorzeichen (Erstattung negativ).
typedef Kategorieausgabe = ({DateTime datum, String? kategorie, double betrag});

/// Art einer Tabellenzeile.
enum Kategoriezeilenart { liste, weitere, kreditraten, ohneZuordnung, summe }

/// Eine Zeile; [werte] je Jahr in der Reihenfolge von [Kategorienjahre.jahre], ungerundet.
typedef Kategoriezeile = ({String name, Kategoriezeilenart art, List<double> werte});

/// Spalte eines Jahres mit ihrem Untertitel; `null`: keiner.
typedef Kategoriejahr = ({int jahr, String? untertitel});

/// Ausgaben je Kategorie und Jahr.
class Kategorienjahre {
  const Kategorienjahre({required this.jahre, required this.zeilen});

  final List<Kategoriejahr> jahre;

  /// Leer, wenn [jahre] leer ist.
  final List<Kategoriezeile> zeilen;
}

/// Eine Linie des Diagramms; [farbindex] 0–4 nach Rang, `null` für „Übrige“.
typedef Kategorielinie = ({String name, int? farbindex, List<double> werte});

/// Name der Linie, die alle Kategorien nach den ersten fünf zusammenfasst.
const _linieUebrige = 'Übrige';

/// So viele Kategorien bekommen im Diagramm eine eigene Linie.
const _eigeneLinien = 5;

/// Ein Wert ist „0“, wenn er auf ganze Euro gerundet 0 ist (Anzeige).
bool nullGerundet(double wert) => wert.roundToDouble() == 0;

/// Untertitel für ein Jahr, das nicht laufend ist, mit [monate] Monaten mit
/// Buchungen (0–12); ein volles Jahr braucht keinen.
String? monatsuntertitel(int monate) => switch (monate) {
      >= 12 => null,
      1 => 'nur 1 Monat',
      <= 0 => 'ohne Buchungen',
      _ => 'nur $monate Monate',
    };

/// Schlüssel für die alphabetische Ordnung der weiteren Kategorien: ohne
/// Rücksicht auf Groß- und Kleinschreibung, Umlaute wie ihr Grundbuchstabe.
String _sortierschluessel(String name) => name
    .toLowerCase()
    .replaceAll('ä', 'a')
    .replaceAll('ö', 'o')
    .replaceAll('ü', 'u')
    .replaceAll('ß', 'ss');

/// Summiert [ausgaben] je Kategorie und Jahr von [erstesJahr] bis zum
/// [planjahr]. Gibt es kein erstes Jahr oder liegt es nach dem Planjahr, hat
/// die Tabelle weder Spalten noch Zeilen.
///
/// [buchungstage] sind die Tage der Buchungen der Ausgabenseite; aus ihnen
/// kommt die Zahl der Monate im Untertitel. [kategorienliste] ist die Liste
/// „Kategorien Ausgaben“ in ihrer Reihenfolge.
Kategorienjahre berechneKategorienjahre({
  required Iterable<Kategorieausgabe> ausgaben,
  required Iterable<DateTime> buchungstage,
  required List<String> kategorienliste,
  required int? erstesJahr,
  required int planjahr,
  required bool planjahrArchiviert,
}) {
  if (erstesJahr == null || erstesJahr > planjahr) {
    return const Kategorienjahre(jahre: [], zeilen: []);
  }
  final jahre = [for (var j = erstesJahr; j <= planjahr; j++) j];
  final spalteVon = {for (var i = 0; i < jahre.length; i++) jahre[i]: i};

  final monate = <int, Set<int>>{};
  for (final tag in buchungstage) {
    (monate[tag.year] ??= {}).add(tag.month);
  }

  // Summen je Kategorie; die Sammelzeile liegt getrennt, damit eine
  // Kategorie gleichen Namens nicht mit ihr zusammenfällt.
  final jeKategorie = <String, List<double>>{};
  final ohneZuordnung = List<double>.filled(jahre.length, 0);
  for (final a in ausgaben) {
    final spalte = spalteVon[a.datum.year];
    if (spalte == null) continue;
    final werte = a.kategorie == null
        ? ohneZuordnung
        : (jeKategorie[a.kategorie!] ??= List<double>.filled(jahre.length, 0));
    werte[spalte] += a.betrag;
  }

  List<double> werteVon(String name) =>
      jeKategorie[name] ?? List<double>.filled(jahre.length, 0);

  final liste = <String>{
    for (final k in kategorienliste)
      if (k != kategorieKreditraten) k,
  };
  final weitere = [
    for (final k in jeKategorie.keys)
      if (!liste.contains(k) && k != kategorieKreditraten) k,
  ]..sort((a, b) {
      final schluessel = _sortierschluessel(a).compareTo(_sortierschluessel(b));
      return schluessel != 0 ? schluessel : a.compareTo(b);
    });

  final zeilen = <Kategoriezeile>[
    for (final k in liste) (name: k, art: Kategoriezeilenart.liste, werte: werteVon(k)),
    for (final k in weitere) (name: k, art: Kategoriezeilenart.weitere, werte: werteVon(k)),
    (
      name: kategorieKreditraten,
      art: Kategoriezeilenart.kreditraten,
      werte: werteVon(kategorieKreditraten),
    ),
    (name: zeileOhneZuordnung, art: Kategoriezeilenart.ohneZuordnung, werte: ohneZuordnung),
  ];
  final summe = [
    for (var i = 0; i < jahre.length; i++) zeilen.fold<double>(0, (s, z) => s + z.werte[i]),
  ];
  zeilen.add((name: 'Summe', art: Kategoriezeilenart.summe, werte: summe));

  return Kategorienjahre(
    jahre: [
      for (final j in jahre)
        (
          jahr: j,
          untertitel: j == planjahr && !planjahrArchiviert
              ? 'laufend'
              : monatsuntertitel(monate[j]?.length ?? 0),
        ),
    ],
    zeilen: zeilen,
  );
}

/// Die Linien des Diagramms: höchstens fünf Kategorien und „Übrige“.
///
/// Kandidaten sind die Kategorien und „Kreditraten“ mit mindestens einem
/// Wert, der angezeigt nicht 0 ist – geordnet nach ihrer Summe über alle
/// Jahre, bei gleicher Summe nach der Tabellenfolge. Die Sammelzeile ohne
/// Zuordnung zählt nicht mit, auch nicht in „Übrige“.
List<Kategorielinie> kategorielinien(Kategorienjahre k) {
  final kandidaten = [
    for (final (index, z) in k.zeilen.indexed)
      if ((z.art == Kategoriezeilenart.liste ||
              z.art == Kategoriezeilenart.weitere ||
              z.art == Kategoriezeilenart.kreditraten) &&
          z.werte.any((w) => !nullGerundet(w)))
        (index: index, zeile: z, summe: z.werte.fold<double>(0, (s, w) => s + w)),
  ]..sort((a, b) {
      final rang = b.summe.compareTo(a.summe);
      return rang != 0 ? rang : a.index.compareTo(b.index);
    });

  final linien = <Kategorielinie>[
    for (final (rang, kandidat) in kandidaten.take(_eigeneLinien).indexed)
      (name: kandidat.zeile.name, farbindex: rang, werte: kandidat.zeile.werte),
  ];
  if (kandidaten.length > _eigeneLinien) {
    final uebrige = kandidaten.skip(_eigeneLinien).toList();
    linien.add((
      name: _linieUebrige,
      farbindex: null,
      werte: [
        for (var i = 0; i < k.jahre.length; i++)
          uebrige.fold<double>(0, (s, u) => s + u.zeile.werte[i]),
      ],
    ));
  }
  return linien;
}
