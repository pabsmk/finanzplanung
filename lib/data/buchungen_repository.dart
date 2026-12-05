import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Werte von [Buchungen.typ].
const buchungstypEinnahme = 'Einnahme';
const buchungstypAusgabe = 'Ausgabe';

/// Zusätzliche Kategorie für Ausgaben-Buchungen: In der Finanzmappe stehen
/// die Buchungskategorien als Ausgaben-Kategorien, „Kreditraten“ und
/// Einnahmen-Kategorien untereinander.
const buchungskategorieKreditraten = 'Kreditraten';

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
