import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Ein Zähler mit diesem Namen existiert schon.
class ZaehlernameVergeben implements Exception {
  const ZaehlernameVergeben(this.name);

  final String name;

  @override
  String toString() => 'Den Zähler „$name“ gibt es schon.';
}

/// Für den Zähler gibt es an diesem Tag schon eine Ablesung.
class AblesungVorhanden implements Exception {
  const AblesungVorhanden();

  @override
  String toString() => 'Für diesen Tag gibt es schon eine Ablesung.';
}

/// Lesen und Ändern der Zähler und ihrer Ablesungen.
class ZaehlerRepository {
  ZaehlerRepository(this._db);

  final AppDatenbank _db;

  /// Alle Zähler in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<ZaehlerZeile>> beobachteZaehler() =>
      (_db.select(_db.zaehler)..orderBy([(z) => OrderingTerm(expression: z.id)])).watch();

  /// Legt einen Zähler an oder ändert den mit [id]. Namen sind eindeutig.
  Future<void> speichereZaehler(ZaehlerCompanion daten, {int? id}) async {
    if (daten.name.present) {
      final gleichnamig = await (_db.select(_db.zaehler)
            ..where((z) => z.name.equals(daten.name.value)))
          .getSingleOrNull();
      if (gleichnamig != null && gleichnamig.id != id) throw ZaehlernameVergeben(daten.name.value);
    }
    if (id == null) {
      await _db.into(_db.zaehler).insert(daten);
    } else {
      await (_db.update(_db.zaehler)..where((z) => z.id.equals(id))).write(daten);
    }
  }

  /// Löscht den Zähler mit allen seinen Ablesungen.
  Future<void> loescheZaehler(int id) => _db.transaction(() async {
        await (_db.delete(_db.zaehlerstaende)..where((s) => s.zaehlerId.equals(id))).go();
        await (_db.delete(_db.zaehler)..where((z) => z.id.equals(id))).go();
      });

  /// Alle Ablesungen, neueste zuerst.
  Stream<List<ZaehlerstandZeile>> beobachteStaende() => (_db.select(_db.zaehlerstaende)
        ..orderBy([
          (s) => OrderingTerm(expression: s.datum, mode: OrderingMode.desc),
          (s) => OrderingTerm(expression: s.zaehlerId),
        ]))
      .watch();

  /// Legt eine Ablesung an oder ändert die mit [id]. Je Zähler und Tag gibt
  /// es höchstens eine.
  Future<void> speichereStand({
    required int zaehlerId,
    required DateTime datum,
    required double stand,
    String notiz = '',
    int? id,
  }) async {
    final amSelbenTag = await (_db.select(_db.zaehlerstaende)
          ..where((s) => s.zaehlerId.equals(zaehlerId) & s.datum.equalsValue(datum)))
        .getSingleOrNull();
    if (amSelbenTag != null && amSelbenTag.id != id) throw const AblesungVorhanden();
    final daten = ZaehlerstaendeCompanion(
      zaehlerId: Value(zaehlerId),
      datum: Value(datum),
      stand: Value(stand),
      notiz: Value(notiz),
    );
    if (id == null) {
      await _db.into(_db.zaehlerstaende).insert(daten);
    } else {
      await (_db.update(_db.zaehlerstaende)..where((s) => s.id.equals(id))).write(daten);
    }
  }

  Future<void> loescheStand(int id) =>
      (_db.delete(_db.zaehlerstaende)..where((s) => s.id.equals(id))).go();
}
