/// Gemeinsame Namen der geführten Konten: Kontoarten, das Konto aus der
/// Umstellung und die Regeln zu Bestands- und Hauptkonto.
///
/// Die Datei hängt weder von drift noch von der Datenbank ab; wer mit
/// Datenbankzeilen rechnet, übergibt ihre Merkmale als [Kontokern].
library;

/// Kontoarten. Sie stehen bewusst nicht in den Listenwerten: Die Art ändert
/// keine Zahl, und die Listen werden aus der Finanzmappe erzeugt.
const kontoartGirokonto = 'Girokonto';
const kontoartGemeinschaftskonto = 'Gemeinschaftskonto';
const kontoartKreditkarte = 'Kreditkarte';
const kontoartTagesgeld = 'Tagesgeld/Sparkonto';
const kontoarten = <String>[
  kontoartGirokonto,
  kontoartGemeinschaftskonto,
  kontoartKreditkarte,
  kontoartTagesgeld,
];

/// Name, mit dem Umstellung und neue Datenbank das Konto aus der Umstellung anlegen.
const bestandskontoName = 'Girokonto';

/// Sparkonto heißt Kontoart Tagesgeld/Sparkonto – sonst nichts.
bool istSparkonto(String art) => art == kontoartTagesgeld;

/// Was die Regeln zu Bestands- und Hauptkonto von einem Konto brauchen.
typedef Kontokern = ({
  int id,
  bool bestand,
  bool hauptkonto,
  DateTime? geschlossenAm,
  int position,
});

/// Das Konto einer Zeile: ihre Kontospalte, leer das Konto aus der Umstellung.
/// Einzige Stelle, die NULL in ein Konto übersetzt – das Hauptkonto bestimmt
/// nie, wozu eine alte Zeile gehört.
int kontoVon(int? kontoId, int bestandId) => kontoId ?? bestandId;

/// Das Konto aus der Umstellung: das Konto mit bestand, bei mehreren das mit der
/// kleinsten id; ohne solches null.
int? bestandskontoId(Iterable<Kontokern> konten) {
  int? ergebnis;
  for (final k in konten) {
    if (k.bestand && (ergebnis == null || k.id < ergebnis)) ergebnis = k.id;
  }
  return ergebnis;
}

/// Die Vorgabe für neue Eingaben: das offene Hauptkonto (bei mehreren das erste
/// nach position, id); sonst das Bestandskonto, wenn es offen ist; sonst das
/// erste offene Konto nach position, id; ohne offenes Konto null.
/// Offen heißt geschlossenAm == null, unabhängig vom Stichtag.
int? hauptkontoId(Iterable<Kontokern> konten) {
  final offen = [
    for (final k in konten)
      if (k.geschlossenAm == null) k,
  ]..sort((a, b) {
      final p = a.position.compareTo(b.position);
      return p != 0 ? p : a.id.compareTo(b.id);
    });
  for (final k in offen) {
    if (k.hauptkonto) return k.id;
  }
  final bestand = bestandskontoId(konten);
  if (bestand != null && offen.any((k) => k.id == bestand)) return bestand;
  return offen.isEmpty ? null : offen.first.id;
}

/// +1 für einen Eingang (zufluss true), sonst −1.
int zahlungsvorzeichen(bool? zufluss) => zufluss == true ? 1 : -1;

/// importzeilen.gegenkonto_manuell: ausdrücklich kein Gegenkonto. Kein Konto
/// hat diese id, weil die ids bei 1 beginnen.
const gegenkontoKeines = 0;
