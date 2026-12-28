/// Wie der Haushalt die Wohnung nutzt: Danach richten sich Umlage, Fristen und
/// Wortwahl einer Abrechnung.
enum Wohnform {
  miete('Miete', 'Gemietet'),
  eigenheim('Eigenheim', 'Eigenes Haus'),
  eigentumswohnung('Eigentumswohnung', 'Eigentumswohnung');

  const Wohnform(this.bezeichnung, this.nutzung);

  /// So steht es in der Datenbank.
  final String bezeichnung;

  /// So heißt es in „Zähler & Nebenkosten“.
  final String nutzung;

  /// Eigenes Haus oder Eigentumswohnung.
  bool get istEigentum => this != miete;

  static Wohnform von(String bezeichnung) =>
      values.firstWhere((w) => w.bezeichnung == bezeichnung, orElse: () => miete);
}

/// Nach welchem Maßstab die Kosten des Hauses auf die Wohnung entfallen.
enum Umlageschluessel {
  wohnflaeche('Wohnfläche', 'Wohnfläche'),
  personen('Personen', 'Personen'),
  einheiten('Einheiten', 'Wohneinheiten'),

  /// Der Betrag gilt unverändert, etwa bei Kosten nach Verbrauch.
  direkt('Direkt / Verbrauch', 'Verbrauch oder fester Betrag'),

  /// Eigene und alle Anteile stehen in den Eckdaten der Abrechnung.
  miteigentumsanteile('Miteigentumsanteile', 'Miteigentumsanteile'),

  /// Eigener Wert und Gesamtwert stehen an der Position.
  eigener('Eigener Schlüssel', 'Eigener Schlüssel');

  const Umlageschluessel(this.bezeichnung, this.anzeige);

  /// So steht es in der Datenbank.
  final String bezeichnung;

  /// So heißt es in „Zähler & Nebenkosten“.
  final String anzeige;

  /// Unbekannte Schlüssel ergeben `null` – die Position zählt dann nicht.
  static Umlageschluessel? von(String bezeichnung) =>
      values.where((s) => s.bezeichnung == bezeichnung).firstOrNull;
}

/// Ob eine Position nach § 35a EStG steuerlich zählt.
enum Paragraf35a {
  keine('–'),
  haushaltsnah('Haushaltsnah'),
  handwerker('Handwerker');

  const Paragraf35a(this.bezeichnung);
  final String bezeichnung;

  static Paragraf35a von(String bezeichnung) =>
      values.firstWhere((a) => a.bezeichnung == bezeichnung, orElse: () => keine);
}

/// Was eine Abrechnung umfasst.
enum Abrechnungsart {
  betriebskosten('betriebskosten', 'Betriebskosten', 'Betriebskosten'),
  heizkosten('heizkosten', 'Heizkosten', 'Heizkosten'),
  beides('beides', 'Betriebs- und Heizkosten zusammen', 'Betriebs- und Heizkosten'),
  hausgeld('hausgeld', 'Hausgeldabrechnung', 'Hausgeldabrechnung'),
  hauskosten('hauskosten', 'Kostenübersicht', 'Kostenübersicht');

  const Abrechnungsart(this.wert, this.bezeichnung, this.kurz);

  /// So steht es in der Datenbank.
  final String wert;
  final String bezeichnung;

  /// Für Listen und Titel, z. B. „Betriebs- und Heizkosten 2025“.
  final String kurz;

  /// Die Arten, die bei [nutzung] zur Wahl stehen, die Vorgabe zuerst.
  static List<Abrechnungsart> fuer(Wohnform nutzung) => switch (nutzung) {
        Wohnform.miete => const [beides, betriebskosten, heizkosten],
        Wohnform.eigenheim => const [hauskosten],
        Wohnform.eigentumswohnung => const [hausgeld],
      };

  /// Die wirksame Art; Leeres, Unbekanntes und Unpassendes folgt der Nutzung.
  static Abrechnungsart wirksam(String? gespeichert, Wohnform nutzung) {
    final arten = fuer(nutzung);
    return arten.firstWhere((a) => a.wert == gespeichert, orElse: () => arten.first);
  }

  /// Ob eine Abrechnung dieser Art einen Zeitraum der Art [andere] erfüllt.
  bool erfuellt(Abrechnungsart andere) {
    bool einzeln(Abrechnungsart a) => a == betriebskosten || a == heizkosten;
    return this == andere ||
        this == beides && einzeln(andere) ||
        andere == beides && einzeln(this);
  }
}

/// Ob eine Position bei Ein- oder Auszug nach der Zeit geteilt wird.
enum Zeitanteil {
  anteilig('anteilig'),
  voll('voll');

  const Zeitanteil(this.wert);

  /// So steht es in der Datenbank.
  final String wert;

  /// Leeres und alles, was diese Fassung nicht rechnet, ist `null`.
  static Zeitanteil? von(String? wert) => values.where((z) => z.wert == wert).firstOrNull;
}
