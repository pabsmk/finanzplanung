import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Lesen und Ändern der Bedarfsliste des Versicherungschecks.
class VersicherungenRepository {
  VersicherungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle Versicherungen in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<VersicherungZeile>> beobachte() =>
      (_db.select(_db.versicherungen)..orderBy([(v) => OrderingTerm(expression: v.id)])).watch();

  /// Legt eine Versicherung an oder ändert die mit [id].
  Future<void> speichere(VersicherungenCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.versicherungen).insert(daten);
    } else {
      await (_db.update(_db.versicherungen)..where((v) => v.id.equals(id))).write(daten);
    }
  }

  Future<void> loesche(int id) =>
      (_db.delete(_db.versicherungen)..where((v) => v.id.equals(id))).go();

  /// Legt die üblichen Versicherungen der Finanzmappe an – für eine leere Liste.
  Future<void> standardlisteAnlegen() => _db.bedarfslisteAnlegen();
}
