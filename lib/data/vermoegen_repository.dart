import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Lesen und Ändern von Vermögenspositionen, Sparzielen und den
/// festgehaltenen Monatsständen.
class VermoegenRepository {
  VermoegenRepository(this._db);

  final AppDatenbank _db;

  /// Alle Positionen in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<VermoegenZeile>> beobachtePositionen() =>
      (_db.select(_db.vermoegenspositionen)..orderBy([(p) => OrderingTerm(expression: p.id)]))
          .watch();

  /// Legt eine Position an oder ändert die mit [id].
  Future<void> speicherePosition(VermoegenspositionenCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.vermoegenspositionen).insert(daten);
    } else {
      await (_db.update(_db.vermoegenspositionen)..where((p) => p.id.equals(id))).write(daten);
    }
  }

  Future<void> loeschePosition(int id) =>
      (_db.delete(_db.vermoegenspositionen)..where((p) => p.id.equals(id))).go();

  /// Alle Sparziele in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<SparzielZeile>> beobachteSparziele() =>
      (_db.select(_db.sparziele)..orderBy([(z) => OrderingTerm(expression: z.id)])).watch();

  /// Legt ein Sparziel an oder ändert das mit [id].
  Future<void> speichereSparziel(SparzieleCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.sparziele).insert(daten);
    } else {
      await (_db.update(_db.sparziele)..where((z) => z.id.equals(id))).write(daten);
    }
  }

  Future<void> loescheSparziel(int id) =>
      (_db.delete(_db.sparziele)..where((z) => z.id.equals(id))).go();

  /// Die festgehaltenen Monatsstände, neueste zuerst.
  Stream<List<VermoegensstandZeile>> beobachteStaende() => (_db.select(_db.vermoegensstaende)
        ..orderBy([(s) => OrderingTerm(expression: s.monat, mode: OrderingMode.desc)]))
      .watch();

  /// Hält den Stand zum Monatsende [monat] fest; ein vorhandener wird ersetzt.
  Future<void> speichereStand({
    required DateTime monat,
    required double vermoegen,
    required double schulden,
  }) =>
      _db.into(_db.vermoegensstaende).insertOnConflictUpdate(
            VermoegensstaendeCompanion.insert(monat: monat, vermoegen: vermoegen, schulden: schulden),
          );

  Future<void> loescheStand(DateTime monat) =>
      (_db.delete(_db.vermoegensstaende)..where((s) => s.monat.equalsValue(monat))).go();
}
