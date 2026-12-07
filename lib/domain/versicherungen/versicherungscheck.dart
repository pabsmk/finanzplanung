import '../../core/excel/suchmuster.dart';

/// Kategorie der Verträge, deren Beiträge als Versicherungsbeiträge zählen.
const kategorieVersicherungen = 'Versicherungen';

/// Ab dieser Restschuld aller Kredite gilt eine Absicherung der Familie als
/// relevant (Risikolebensversicherung).
const restschuldgrenze = 50000.0;

/// Wie wichtig eine Versicherung ist (tblVersPrio).
enum Versicherungsprioritaet {
  muss('Muss'),
  sehrSinnvoll('Sehr sinnvoll'),
  sinnvoll('Sinnvoll'),
  optional('Optional'),
  meistUnnoetig('Meist unnötig');

  const Versicherungsprioritaet(this.bezeichnung);

  final String bezeichnung;

  static Versicherungsprioritaet von(String bezeichnung) =>
      values.firstWhere((p) => p.bezeichnung == bezeichnung, orElse: () => sinnvoll);

  /// Fehlt eine solche Versicherung, ist das eine Lücke.
  bool get wichtig => this == muss || this == sehrSinnvoll;
}

/// Wonach sich richtet, ob eine Versicherung für den Haushalt relevant ist –
/// fest gewählt oder aus den übrigen Daten abgeleitet (Spalte „Relevant“).
enum Relevanzregel {
  ja,
  nein,

  /// Es gibt Ausgaben für ein Auto.
  kfz,

  /// Die Wohnform ist „Eigenheim“.
  eigenheim,

  /// Mindestens eine Person ist Arbeitnehmer.
  arbeitnehmer,

  /// Kinder, hohe Kredite oder eine laufende Baufinanzierung.
  absicherung;

  static Relevanzregel von(String name) => values.asNameMap()[name] ?? ja;

  /// Die Regel wertet andere Daten aus, statt fest „Ja“ oder „Nein“ zu sagen.
  bool get automatisch => this != ja && this != nein;
}

/// Ergebnis der Prüfung einer Versicherung (Spalte „Status“).
enum Versicherungsstatus {
  /// Relevant, wichtig – und weder ein Vertrag noch von Hand als vorhanden markiert.
  fehlt,

  /// Mehr als ein aktiver Vertrag passt zum Suchbegriff.
  doppelt,

  /// Vorhanden, obwohl meist unnötig.
  kuendbar,

  /// Vorhanden, obwohl für den Haushalt nicht relevant.
  nichtNoetig,
  vorhanden,

  /// Relevant, aber weder wichtig noch vorhanden.
  beiBedarf,

  /// Nichts zu tun: nicht relevant oder meist unnötig, und nicht vorhanden.
  ohne;

  /// Hinweis, den vorhandenen Vertrag zu prüfen (in der Mappe mit „●“ markiert).
  bool get pruefhinweis => this == doppelt || this == kuendbar || this == nichtNoetig;
}

/// Eine Zeile der Bedarfsliste (tblVersicherungen) – nur die Eingaben.
class Versicherung {
  const Versicherung({
    required this.bezeichnung,
    this.prioritaet = Versicherungsprioritaet.sinnvoll,
    this.suchbegriff = '',
    this.relevanz = Relevanzregel.ja,
    this.manuellVorhanden = false,
    this.empfehlung = '',
  });

  final String bezeichnung;
  final Versicherungsprioritaet prioritaet;

  /// Text, der im Namen eines Vertrags vorkommen muss; leer findet nichts.
  final String suchbegriff;
  final Relevanzregel relevanz;

  /// Vorhanden, ohne dass es einen Vertrag in der App gibt – zum Beispiel
  /// über den Arbeitgeber.
  final bool manuellVorhanden;

  /// Empfehlung oder Richtwert zur Versicherung.
  final String empfehlung;
}

/// Was der Check von einem Vertrag wissen muss (tblVertraege).
typedef Versicherungsvertrag = ({String vertrag, String kategorie, bool aktiv, double monatlich});

/// Die Lage des Haushalts, aus der sich die abgeleitete Relevanz ergibt.
class Haushaltslage {
  const Haushaltslage({
    this.ausgaben = const [],
    this.eigenheim = false,
    this.arbeitnehmer = 0,
    this.kinder = 0,
    this.restschuldKredite = 0,
    this.baufinanzierungAktiv = false,
  });

  /// Bezeichnungen aller Ausgaben (tblAusgaben).
  final List<String> ausgaben;

  /// Die Wohnform ist „Eigenheim“ (Modul Zuschüsse).
  final bool eigenheim;

  /// Personen mit dem Status „Arbeitnehmer“.
  final int arbeitnehmer;

  /// Kinder mit Kindergeld.
  final int kinder;

  /// Summe der Restschulden aller Kredite zum Stichtag.
  final double restschuldKredite;
  final bool baufinanzierungAktiv;

  /// Es gibt Ausgaben, die „Kfz“ enthalten oder mit „Tanken“ beginnen.
  bool get auto {
    final kfz = suchmuster('*Kfz*');
    final tanken = suchmuster('Tanken*');
    return ausgaben.any((a) => kfz.hasMatch(a) || tanken.hasMatch(a));
  }

  /// Kinder, Kredite über [restschuldgrenze] oder eine laufende Baufinanzierung.
  bool get absicherungNoetig =>
      kinder > 0 || restschuldKredite > restschuldgrenze || baufinanzierungAktiv;

  /// Ob [regel] für diesen Haushalt „relevant“ ergibt.
  bool relevant(Relevanzregel regel) => switch (regel) {
        Relevanzregel.ja => true,
        Relevanzregel.nein => false,
        Relevanzregel.kfz => auto,
        Relevanzregel.eigenheim => eigenheim,
        Relevanzregel.arbeitnehmer => arbeitnehmer > 0,
        Relevanzregel.absicherung => absicherungNoetig,
      };
}

/// Eine Versicherung mit allem, was der Check zu ihr berechnet.
class Versicherungspruefung {
  const Versicherungspruefung({
    required this.versicherung,
    required this.relevant,
    required this.vertraege,
    required this.beitragJahr,
  });

  final Versicherung versicherung;
  final bool relevant;

  /// Namen der aktiven Verträge, die zum Suchbegriff passen.
  final List<String> vertraege;

  /// Jahresbeitrag der passenden Verträge.
  final double beitragJahr;

  int get anzahlVertraege => vertraege.length;

  /// Ein Vertrag passt oder die Versicherung ist von Hand als vorhanden markiert.
  bool get vorhanden => anzahlVertraege > 0 || versicherung.manuellVorhanden;

  Versicherungsstatus get status {
    final prioritaet = versicherung.prioritaet;
    if (relevant && !vorhanden && prioritaet.wichtig) return Versicherungsstatus.fehlt;
    if (anzahlVertraege > 1) return Versicherungsstatus.doppelt;
    if (anzahlVertraege > 0 && prioritaet == Versicherungsprioritaet.meistUnnoetig) {
      return Versicherungsstatus.kuendbar;
    }
    if (anzahlVertraege > 0 && !relevant) return Versicherungsstatus.nichtNoetig;
    if (vorhanden) return Versicherungsstatus.vorhanden;
    if (relevant && prioritaet != Versicherungsprioritaet.meistUnnoetig) {
      return Versicherungsstatus.beiBedarf;
    }
    return Versicherungsstatus.ohne;
  }
}

/// Der Versicherungscheck: Bedarfsliste gegen die Verträge geprüft
/// (Blatt Versicherungscheck).
class Versicherungscheck {
  const Versicherungscheck({
    required this.zeilen,
    required this.beitraegeJahr,
    required this.einnahmenJahr,
  });

  /// Prüft [versicherungen] gegen [vertraege]. [einnahmenJahr] sind die
  /// geplanten Einnahmen des Planjahres (Jahresplan).
  factory Versicherungscheck.berechne({
    required List<Versicherung> versicherungen,
    required List<Versicherungsvertrag> vertraege,
    required Haushaltslage lage,
    required double einnahmenJahr,
  }) {
    Versicherungspruefung pruefe(Versicherung v) {
      // Ohne Suchbegriff zählt die Mappe keinen Vertrag.
      final passend = v.suchbegriff.isEmpty
          ? const <Versicherungsvertrag>[]
          : () {
              final muster = suchmuster('*${v.suchbegriff}*');
              return [
                for (final vertrag in vertraege)
                  if (muster.hasMatch(vertrag.vertrag)) vertrag,
              ];
            }();
      return Versicherungspruefung(
        versicherung: v,
        relevant: lage.relevant(v.relevanz),
        vertraege: [
          for (final vertrag in passend)
            if (vertrag.aktiv) vertrag.vertrag,
        ],
        // Der Monatswert gekündigter Verträge ist 0.
        beitragJahr: passend.fold<double>(0, (summe, vertrag) => summe + vertrag.monatlich) * 12,
      );
    }

    final kategorie = suchmuster(kategorieVersicherungen);
    return Versicherungscheck(
      zeilen: [for (final v in versicherungen) pruefe(v)],
      beitraegeJahr: vertraege
              .where((vertrag) => kategorie.hasMatch(vertrag.kategorie))
              .fold<double>(0, (summe, vertrag) => summe + vertrag.monatlich) *
          12,
      einnahmenJahr: einnahmenJahr,
    );
  }

  final List<Versicherungspruefung> zeilen;

  /// Jahresbeiträge aller Verträge der Kategorie „Versicherungen“.
  final double beitraegeJahr;
  final double einnahmenJahr;

  /// Anteil der Versicherungsbeiträge an den geplanten Einnahmen des Jahres.
  double get anteilAmEinkommen => einnahmenJahr == 0 ? 0 : beitraegeJahr / einnahmenJahr;

  /// Anzahl der fehlenden wichtigen Versicherungen (`VC_Fehlend`).
  int get fehlend => zeilen.where((z) => z.status == Versicherungsstatus.fehlt).length;

  /// Anzahl der Hinweise „doppelt“, „evtl. kündbar“ und „evtl. nicht nötig“.
  int get pruefhinweise => zeilen.where((z) => z.status.pruefhinweis).length;
}

/// Was die Verträge der Kategorie „Versicherungen“ im Jahr kosten: die
/// Summe ihrer Beträge [vertraege] im Jahr, in der Reihenfolge der Liste ab 0
/// addiert. Die Kategorie wird wie in [Versicherungscheck.beitraegeJahr]
/// ohne Rücksicht auf Groß- und Kleinschreibung erkannt.
double versicherungsbeitraegeImJahr(Iterable<({String kategorie, double imJahr})> vertraege) {
  final kategorie = suchmuster(kategorieVersicherungen);
  var summe = 0.0;
  for (final v in vertraege) {
    if (kategorie.hasMatch(v.kategorie)) summe += v.imJahr;
  }
  return summe;
}
