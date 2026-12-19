import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import 'db/datenbank.dart';

/// Lesen und Schreiben der Abgleiche: der Stand laut Bank am Ende eines Tags.
/// Ein Abgleich legt nie eine Buchung an.
class KontoabgleicheRepository {
  KontoabgleicheRepository(this._db);
  final AppDatenbank _db;

  /// Alle Abgleiche nach (konto_id, datum).
  Stream<List<KontoabgleichZeile>> beobachteAbgleiche() => (_db.select(_db.kontoabgleiche)
        ..orderBy([
          (a) => OrderingTerm(expression: a.kontoId),
          (a) => OrderingTerm(expression: a.datum),
        ]))
      .watch();

  /// Legt einen Abgleich an oder ändert [bisherId]. Steht am selben Konto und
  /// Tag schon ein anderer, wird er in derselben Transaktion zuerst gelöscht
  /// und dann geschrieben – so gibt es je Konto und Tag nie zwei. Ohne
  /// Anfangsstand des Kontos und für einen Tag vor dem Anfangsdatum folgt
  /// [StateError]. Ein negativer Stand ist erlaubt, ein geschlossenes Konto
  /// lässt sich abgleichen. Dass [datum] nicht nach dem Stichtag liegt, prüft
  /// der Dialog.
  Future<void> speichern({
    required int kontoId,
    required DateTime datum,
    required double kontostand,
    String notiz = '',
    int? bisherId,
  }) {
    final tag = nurDatum(datum);
    return _db.transaction(() async {
      final konto =
          await (_db.select(_db.konten)..where((k) => k.id.equals(kontoId))).getSingleOrNull();
      if (konto == null) throw StateError('Das Konto gibt es nicht.');
      final am = konto.anfangsstandAm;
      if (konto.anfangsstand == null || am == null) {
        throw StateError('Das Konto hat keinen Anfangsstand.');
      }
      if (tag.isBefore(nurDatum(am))) {
        throw StateError('Vor dem Anfangsdatum rechnet das Konto keinen Stand.');
      }
      await (_db.delete(_db.kontoabgleiche)
            ..where((a) =>
                a.kontoId.equals(kontoId) &
                a.datum.equalsValue(tag) &
                (bisherId == null ? const Constant(true) : a.id.equals(bisherId).not())))
          .go();
      final daten = KontoabgleicheCompanion(
        kontoId: Value(kontoId),
        datum: Value(tag),
        kontostand: Value(kontostand),
        notiz: Value(notiz.trim()),
      );
      if (bisherId == null) {
        await _db.into(_db.kontoabgleiche).insert(daten);
        return;
      }
      final geaendert =
          await (_db.update(_db.kontoabgleiche)..where((a) => a.id.equals(bisherId))).write(daten);
      if (geaendert == 0) throw StateError('Den Abgleich gibt es nicht mehr.');
    });
  }

  Future<void> loeschen(int id) =>
      (_db.delete(_db.kontoabgleiche)..where((a) => a.id.equals(id))).go();
}
