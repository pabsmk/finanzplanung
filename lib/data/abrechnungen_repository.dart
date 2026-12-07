import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Lesen und Ändern der einmaligen Abrechnungen des Jahresplans.
class AbrechnungenRepository {
  AbrechnungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle Abrechnungen nach Fälligkeit; solche ohne Datum zuerst.
  Stream<List<AbrechnungZeile>> beobachteAbrechnungen() => (_db.select(_db.abrechnungen)
        ..orderBy([
          (a) => OrderingTerm(expression: a.faelligAm),
          (a) => OrderingTerm(expression: a.id),
        ]))
      .watch();

  /// Legt eine Abrechnung an oder ändert die mit [id].
  Future<void> speichern(AbrechnungenCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.abrechnungen).insert(daten);
    } else {
      await (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(daten);
    }
  }

  /// Trägt [neue] in einem Zug ein; gelöscht oder geändert wird nichts.
  /// Scheitert eine Zeile, entsteht keine. Gibt die Zahl der eingetragenen
  /// Abrechnungen zurück.
  Future<int> uebernehmen(List<AbrechnungenCompanion> neue) => _db.transaction(() async {
        for (final abrechnung in neue) {
          await _db.into(_db.abrechnungen).insert(abrechnung);
        }
        return neue.length;
      });

  Future<void> loeschen(int id) =>
      (_db.delete(_db.abrechnungen)..where((a) => a.id.equals(id))).go();
}
