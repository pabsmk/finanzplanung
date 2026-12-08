import 'package:drift/drift.dart';

import 'db/datenbank.dart';
import '../domain/haushaltsbuch/istsummen.dart' show Buchung;

/// Werte von [Buchungen.typ]. Die feste Liste `buchungstypen` der Listenwerte
/// führt nur die beiden Typen der Mappe; die drei weiteren gibt es nur hier.
const buchungstypEinnahme = 'Einnahme';
const buchungstypAusgabe = 'Ausgabe';
const buchungstypErstattung = 'Erstattung';
const buchungstypUmbuchungAbgang = 'Umbuchung (Abgang)';
const buchungstypUmbuchungZugang = 'Umbuchung (Zugang)';

/// Die Typen, die die App kennt, in der Reihenfolge der Typauswahl.
const bekannteBuchungstypen = [
  buchungstypAusgabe,
  buchungstypEinnahme,
  buchungstypErstattung,
  buchungstypUmbuchungAbgang,
  buchungstypUmbuchungZugang,
];

/// Zusätzliche Kategorie für Ausgaben-Buchungen: In der Finanzmappe stehen
/// die Buchungskategorien als Ausgaben-Kategorien, „Kreditraten“ und
/// Einnahmen-Kategorien untereinander.
const buchungskategorieKreditraten = 'Kreditraten';

/// Feste Kategorie jeder Umbuchung – wie „Kreditraten“ in keiner Kategorienliste.
const buchungskategorieUmbuchung = 'Umbuchung';

/// Was eine Buchung in Einnahmen und Ausgaben bewirkt.
enum Buchungswirkung {
  /// „Einnahme“: zählt mit ihrem Betrag in den Einnahmen.
  einnahme,

  /// „Ausgabe“: zählt mit ihrem Betrag in den Ausgaben ihrer Kategorie.
  ausgabe,

  /// „Erstattung“: zählt mit minus ihrem Betrag in den Ausgaben ihrer Kategorie.
  erstattung,

  /// „Umbuchung (Abgang)“ und „Umbuchung (Zugang)“: zählt weder als Einnahme noch als Ausgabe.
  neutral,

  /// Jeder andere Text: zählt wie „Ausgabe“; „Daten prüfen“ meldet ihn.
  unbekannt;

  /// Faktor, mit dem der gespeicherte (positive) Betrag in die Ausgaben eingeht.
  int get ausgabenfaktor => switch (this) {
        Buchungswirkung.ausgabe || Buchungswirkung.unbekannt => 1,
        Buchungswirkung.erstattung => -1,
        Buchungswirkung.einnahme || Buchungswirkung.neutral => 0,
      };

  /// Zählt in den Ausgaben: ausgabe, erstattung, unbekannt („Ausgabenseite“).
  bool get zaehltInAusgaben => ausgabenfaktor != 0;
}

/// Die Wirkung des gespeicherten Typtexts [typ]. Verglichen wird genau
/// (Groß- und Kleinschreibung, Leerzeichen); alles außer den fünf Werten aus
/// [bekannteBuchungstypen] ist [Buchungswirkung.unbekannt].
Buchungswirkung buchungswirkung(String typ) => switch (typ) {
      buchungstypEinnahme => Buchungswirkung.einnahme,
      buchungstypAusgabe => Buchungswirkung.ausgabe,
      buchungstypErstattung => Buchungswirkung.erstattung,
      buchungstypUmbuchungAbgang || buchungstypUmbuchungZugang => Buchungswirkung.neutral,
      _ => Buchungswirkung.unbekannt,
    };

/// Die Buchung, wie sie in Ist-Einnahmen und Ist-Ausgaben eingeht; `null` bei
/// einer Umbuchung. Einnahme: (einnahme: true, betrag); Ausgabe und
/// unbekannt: (einnahme: false, betrag); Erstattung: (einnahme: false, −betrag).
Buchung? istbuchung(BuchungZeile b) => switch (buchungswirkung(b.typ)) {
      Buchungswirkung.einnahme => (datum: b.datum, einnahme: true, betrag: b.betrag),
      Buchungswirkung.neutral => null,
      final w => (datum: b.datum, einnahme: false, betrag: b.betrag * w.ausgabenfaktor),
    };

/// Lesen und Ändern der Ist-Buchungen des Haushaltsbuchs.
class BuchungenRepository {
  BuchungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle Buchungen, neueste zuerst.
  Stream<List<BuchungZeile>> beobachteBuchungen() => (_db.select(_db.buchungen)
        ..orderBy([
          (b) => OrderingTerm(expression: b.datum, mode: OrderingMode.desc),
          (b) => OrderingTerm(expression: b.id, mode: OrderingMode.desc),
        ]))
      .watch();

  /// Legt eine Buchung an oder ändert die mit [id].
  Future<void> speichern(BuchungenCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.buchungen).insert(daten);
    } else {
      await (_db.update(_db.buchungen)..where((b) => b.id.equals(id))).write(daten);
    }
  }

  Future<void> loeschen(int id) =>
      (_db.delete(_db.buchungen)..where((b) => b.id.equals(id))).go();
}
