import 'package:drift/drift.dart';

import '../domain/termine/wiederholung.dart' show wiederholt;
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

  /// Ein vollständiger Datensatz für [speichern]. Was leer ist, wird
  /// ausdrücklich geleert; so nimmt ein Ändern auch eine Wiederholung, ihr
  /// Ende oder eine Notiz wieder weg.
  static TermineCompanion eintrag({
    required DateTime datum,
    required String termin,
    required String bereich,
    int? wiederholenMonate,
    DateTime? wiederholenBis,
    String? notiz,
  }) =>
      _bereinigt(TermineCompanion(
        datum: Value(datum),
        termin: Value(termin),
        bereich: Value(bereich),
        wiederholenMonate: Value(wiederholenMonate),
        wiederholenBis: Value(wiederholenBis),
        notiz: Value(notiz),
      ));

  /// Legt einen Termin an oder ändert den mit [id]. Eine leere Notiz und eine
  /// Wiederholung unter einem Monat werden leer gespeichert. Ein Ende ohne
  /// Angabe des Rhythmus wird abgelehnt; mit leerem Rhythmus oder einem unter
  /// einem Monat fällt das Ende weg.
  Future<void> speichern(TermineCompanion daten, {int? id}) async {
    // Ein Teil-Update mit „bis“, aber ohne Rhythmus, könnte ein Ende an einem
    // einmaligen Termin hinterlassen.
    if (daten.wiederholenBis.present &&
        daten.wiederholenBis.value != null &&
        !daten.wiederholenMonate.present) {
      throw ArgumentError.value(
          daten.wiederholenBis.value, 'wiederholenBis', 'ein Ende braucht einen Rhythmus');
    }
    final bereinigt = _bereinigt(daten);
    if (id == null) {
      await _db.into(_db.termine).insert(bereinigt);
    } else {
      await (_db.update(_db.termine)..where((t) => t.id.equals(id))).write(bereinigt);
    }
  }

  Future<void> loeschen(int id) => (_db.delete(_db.termine)..where((t) => t.id.equals(id))).go();

  /// Leere Notizen und Wiederholungen unter einem Monat werden `NULL`; ohne
  /// Rhythmus fällt auch das Ende weg. Was nicht gesetzt ist, bleibt ungesetzt,
  /// damit sich einzelne Felder weiter ändern lassen.
  static TermineCompanion _bereinigt(TermineCompanion d) {
    var ergebnis = d;
    if (d.notiz.present) {
      final text = d.notiz.value?.trim() ?? '';
      ergebnis = ergebnis.copyWith(notiz: Value(text.isEmpty ? null : text));
    }
    if (d.wiederholenMonate.present) {
      if (!wiederholt(d.wiederholenMonate.value)) {
        ergebnis = ergebnis.copyWith(
          wiederholenMonate: const Value(null),
          wiederholenBis: const Value(null),
        );
      }
    }
    return ergebnis;
  }
}
