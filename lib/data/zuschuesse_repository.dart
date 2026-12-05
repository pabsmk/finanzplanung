import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Lesen und Ändern der Eingaben zum Modul Zuschüsse.
class ZuschuesseRepository {
  ZuschuesseRepository(this._db);

  final AppDatenbank _db;

  /// Schlüssel der einen Zeile mit den Angaben.
  static const _id = 1;

  /// Die Angaben; `null`, solange noch nichts gespeichert ist.
  Stream<ZuschussangabenZeile?> beobachteAngaben() =>
      (_db.select(_db.zuschussangaben)..where((z) => z.id.equals(_id))).watchSingleOrNull();

  /// Speichert die Angaben; nicht genannte Felder behalten ihren Wert.
  Future<void> speichereAngaben(ZuschussangabenCompanion daten) =>
      _db.into(_db.zuschussangaben).insertOnConflictUpdate(daten.copyWith(id: const Value(_id)));
}
