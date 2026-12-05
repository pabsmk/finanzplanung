import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Lesen und Ändern der Eingaben zum Modul Szenarien.
class SzenarienRepository {
  SzenarienRepository(this._db);

  final AppDatenbank _db;

  /// Schlüssel der einen Zeile mit den Angaben.
  static const _id = 1;

  /// Die Angaben; `null`, solange noch nichts gespeichert ist.
  Stream<SzenarioangabenZeile?> beobachteAngaben() =>
      (_db.select(_db.szenarioangaben)..where((z) => z.id.equals(_id))).watchSingleOrNull();

  /// Speichert die Angaben; nicht genannte Felder behalten ihren Wert.
  Future<void> speichereAngaben(SzenarioangabenCompanion daten) =>
      _db.into(_db.szenarioangaben).insertOnConflictUpdate(daten.copyWith(id: const Value(_id)));
}
