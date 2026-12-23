/// Ordnung der Karte „Hinweise“: zwei Gruppen, in jeder das Dringendste
/// zuerst, die Hinweise ohne Befund am Ende zusammengefasst.
///
/// Die Rechnung ist generisch, damit sie ohne die Zeilen der Oberfläche
/// auskommt; sie hängt weder von Flutter noch von der Datenbank ab.
library;

/// Die Gruppen der Karte „Hinweise“ in der Reihenfolge, in der sie stehen.
enum Hinweisgruppe { zuErledigen, lage }

/// Wie dringend ein Hinweis ist – die Farbe seines Chips.
enum Hinweisstufe { kritisch, warnung, info, positiv, neutral }

/// Kritisch, Warnung und Info melden einen Befund; positiv und neutral nicht.
bool hatBefund(Hinweisstufe stufe) => switch (stufe) {
      Hinweisstufe.kritisch || Hinweisstufe.warnung || Hinweisstufe.info => true,
      Hinweisstufe.positiv || Hinweisstufe.neutral => false,
    };

/// Rang in einer Gruppe: kritisch 0, Warnung 1, Info 2; ohne Befund 3.
///
/// Bewusst eine eigene Zuordnung und nicht die Reihenfolge eines Enums, damit
/// eine neue Farbe die Ordnung nicht stillschweigend verschiebt.
int hinweisrang(Hinweisstufe stufe) => switch (stufe) {
      Hinweisstufe.kritisch => 0,
      Hinweisstufe.warnung => 1,
      Hinweisstufe.info => 2,
      Hinweisstufe.positiv || Hinweisstufe.neutral => 3,
    };

/// Was die Ordnung von einem Hinweis wissen muss. [oben]: steht vor allen
/// anderen seiner Gruppe (Stand zum Jahresende) – aber nur mit einem Befund.
typedef Hinweiseinordnung = ({Hinweisgruppe gruppe, Hinweisstufe stufe, bool oben});

/// Die geordneten Hinweise einer Karte.
class GeordneteHinweise<T> {
  const GeordneteHinweise({
    required this.zuErledigen,
    required this.lage,
    required this.inOrdnung,
  });

  /// Befunde der Gruppe „Zu erledigen“, geordnet.
  final List<T> zuErledigen;

  /// Befunde der Gruppe „Lage“, geordnet.
  final List<T> lage;

  /// Alle ohne Befund aus beiden Gruppen, in der Reihenfolge der Eingabe.
  final List<T> inOrdnung;

  /// Ob überhaupt ein Hinweis einen Befund meldet.
  bool get mitBefund => zuErledigen.isNotEmpty || lage.isNotEmpty;
}

/// Ordnet [hinweise]; [einordnung] sagt je Hinweis Gruppe, Stufe und ob er
/// oben steht. Gleich dringende behalten ihre Reihenfolge.
///
/// In jeder Gruppe stehen zuerst die Hinweise, die oben stehen sollen und einen
/// Befund haben, dann die übrigen; innerhalb beider Teile steht kritisch vor
/// Warnung vor Info. Die Position in der
/// Eingabe ist der letzte Schlüssel, weil `List.sort` nicht als stabil
/// zugesagt ist.
GeordneteHinweise<T> ordneHinweise<T>(
  List<T> hinweise,
  Hinweiseinordnung Function(T hinweis) einordnung,
) {
  final zuErledigen = <(int, int, int, T)>[];
  final lage = <(int, int, int, T)>[];
  final inOrdnung = <T>[];
  for (final (position, hinweis) in hinweise.indexed) {
    final e = einordnung(hinweis);
    if (!hatBefund(e.stufe)) {
      inOrdnung.add(hinweis);
      continue;
    }
    final schluessel = (e.oben ? 0 : 1, hinweisrang(e.stufe), position, hinweis);
    switch (e.gruppe) {
      case Hinweisgruppe.zuErledigen:
        zuErledigen.add(schluessel);
      case Hinweisgruppe.lage:
        lage.add(schluessel);
    }
  }
  List<T> geordnet(List<(int, int, int, T)> gruppe) {
    gruppe.sort((a, b) {
      final oben = a.$1.compareTo(b.$1);
      if (oben != 0) return oben;
      final rang = a.$2.compareTo(b.$2);
      if (rang != 0) return rang;
      return a.$3.compareTo(b.$3);
    });
    return List.unmodifiable([for (final s in gruppe) s.$4]);
  }

  return GeordneteHinweise(
    zuErledigen: geordnet(zuErledigen),
    lage: geordnet(lage),
    inOrdnung: List.unmodifiable(inOrdnung),
  );
}

/// Der Text der Zeile, die [anzahl] Hinweise ohne Befund zusammenfasst:
/// „1 weiterer in Ordnung“ / „n weitere in Ordnung“, ohne jeden Befund
/// „1 Hinweis in Ordnung“ / „Alle n Hinweise in Ordnung“. [anzahl] < 1 ist
/// ein ArgumentError – ohne Hinweis ohne Befund gibt es die Zeile nicht.
String inOrdnungText(int anzahl, {required bool mitBefund}) {
  if (anzahl < 1) {
    throw ArgumentError.value(anzahl, 'anzahl', 'Die Zeile fasst mindestens einen Hinweis');
  }
  if (mitBefund) {
    return anzahl == 1 ? '1 weiterer in Ordnung' : '$anzahl weitere in Ordnung';
  }
  return anzahl == 1 ? '1 Hinweis in Ordnung' : 'Alle $anzahl Hinweise in Ordnung';
}
