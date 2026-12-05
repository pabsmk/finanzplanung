import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Lesen und Ändern der Baufinanzierung – es gibt höchstens ein Darlehen.
class BaufinanzierungRepository {
  BaufinanzierungRepository(this._db);

  final AppDatenbank _db;

  /// Schlüssel der einen Zeile.
  static const _id = 1;

  /// Das Darlehen; `null`, solange keines erfasst ist.
  Stream<BaufinanzierungZeile?> beobachte() =>
      (_db.select(_db.baufinanzierungen)..where((b) => b.id.equals(_id))).watchSingleOrNull();

  /// Legt das Darlehen an oder ersetzt es.
  Future<void> speichere(BaufinanzierungenCompanion daten) =>
      _db.into(_db.baufinanzierungen).insertOnConflictUpdate(daten.copyWith(id: const Value(_id)));

  Future<void> loesche() =>
      (_db.delete(_db.baufinanzierungen)..where((b) => b.id.equals(_id))).go();
}
