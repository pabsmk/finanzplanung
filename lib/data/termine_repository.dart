import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Lesen und Ändern der selbst eingetragenen Termine (tblTermine).
class TermineRepository {
  TermineRepository(this._db);

  final AppDatenbank _db;

  /// Alle eigenen Termine nach Datum.
  Stream<List<TerminZeile>> beobachteTermine() => (_db.select(_db.termine)
        ..orderBy([
          (t) => OrderingTerm(expression: t.datum),
          (t) => OrderingTerm(expression: t.id),
        ]))
      .watch();

  /// Legt einen Termin an oder ändert den mit [id].
  Future<void> speichern(TermineCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.termine).insert(daten);
    } else {
      await (_db.update(_db.termine)..where((t) => t.id.equals(id))).write(daten);
    }
  }

  Future<void> loeschen(int id) => (_db.delete(_db.termine)..where((t) => t.id.equals(id))).go();
}
