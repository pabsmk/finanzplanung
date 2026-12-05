import 'package:drift/drift.dart';

import 'db/datenbank.dart';
import 'seed/nebenkostenarten.dart';

/// Lesen und Ändern der Nebenkostenabrechnung: Eckdaten und Kostenpositionen.
class NebenkostenRepository {
  NebenkostenRepository(this._db);

  final AppDatenbank _db;

  /// Schlüssel der einen Zeile mit den Eckdaten.
  static const _eckdatenId = 1;

  /// Die Eckdaten; `null`, solange noch nichts gespeichert ist.
  Stream<NebenkosteneckdatenZeile?> beobachteEckdaten() =>
      (_db.select(_db.nebenkosteneckdaten)..where((e) => e.id.equals(_eckdatenId)))
          .watchSingleOrNull();

  /// Speichert die Eckdaten; nicht genannte Felder behalten ihren Wert.
  Future<void> speichereEckdaten(NebenkosteneckdatenCompanion daten) async {
    final vorhanden = await (_db.select(_db.nebenkosteneckdaten)
          ..where((e) => e.id.equals(_eckdatenId)))
        .getSingleOrNull();
    if (vorhanden == null) {
      await _db
          .into(_db.nebenkosteneckdaten)
          .insert(daten.copyWith(id: const Value(_eckdatenId)));
    } else {
      await (_db.update(_db.nebenkosteneckdaten)..where((e) => e.id.equals(_eckdatenId)))
          .write(daten);
    }
  }

  /// Alle Kostenpositionen in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<NebenkostenpositionZeile>> beobachtePositionen() =>
      (_db.select(_db.nebenkostenpositionen)..orderBy([(p) => OrderingTerm(expression: p.id)]))
          .watch();

  /// Legt eine Position an oder ändert die mit [id].
  Future<void> speicherePosition(NebenkostenpositionenCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.nebenkostenpositionen).insert(daten);
    } else {
      await (_db.update(_db.nebenkostenpositionen)..where((p) => p.id.equals(id))).write(daten);
    }
  }

  Future<void> loeschePosition(int id) =>
      (_db.delete(_db.nebenkostenpositionen)..where((p) => p.id.equals(id))).go();

  /// Legt die üblichen Kostenarten der Betriebskostenabrechnung ohne Beträge
  /// an – als Vorlage zum Ausfüllen.
  Future<void> standardkostenartenAnlegen() => _db.batch((b) {
        b.insertAll(_db.nebenkostenpositionen, [
          for (final art in nebenkostenarten)
            NebenkostenpositionenCompanion.insert(
              kostenart: art.kostenart,
              betrkv: Value(art.betrkv == '–' ? '' : art.betrkv),
              umlagefaehig: Value(art.umlagefaehig),
              schluessel: art.schluessel,
              art35a: Value(art.art35a),
              anteil35a: Value(art.anteil35a),
            ),
        ]);
      });
}
