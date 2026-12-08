import 'package:drift/drift.dart';

import 'db/datenbank.dart';
import 'kredite_repository.dart';
import 'vertraege_repository.dart';
import 'zahlungsziel.dart';

/// Was aus einer Zeile der Importliste wird: eine Buchung im Haushaltsbuch
/// oder eine Zahlung auf einen Vertrag oder Kredit.
typedef Uebernahme = ({int importId, BuchungenCompanion? buchung, ZahlungenCompanion? zahlung});

/// Lesen und Ändern der Stichwörter und der eingelesenen Buchungen des
/// Kontoimports.
class KontoimportRepository {
  KontoimportRepository(this._db);

  final AppDatenbank _db;

  SimpleSelectStatement<$StichworteTable, StichwortZeile> get _stichworte =>
      _db.select(_db.stichworte)
        ..orderBy([
          (s) => OrderingTerm(expression: s.position),
          (s) => OrderingTerm(expression: s.id),
        ]);

  /// Die Stichwörter in der Reihenfolge, in der sie geprüft werden.
  Stream<List<StichwortZeile>> beobachteStichworte() => _stichworte.watch();

  /// Legt ein Stichwort an oder ändert das mit [id]. [position] zählt ab 1;
  /// ohne Angabe kommt ein neues Stichwort ans Ende und ein vorhandenes
  /// bleibt, wo es ist. Die übrigen rücken auf. [zahlungsart] und
  /// [zuordnung] – der gemerkte Vertrag oder Kredit – werden immer beide
  /// geschrieben; ohne Angabe leert eine Änderung sie.
  Future<void> stichwortSpeichern({
    int? id,
    required String stichwort,
    required String kategorie,
    required String ziel,
    String? zahlungsart,
    String? zuordnung,
    int? position,
  }) =>
      _db.transaction(() async {
        final reihenfolge = [for (final s in await _stichworte.get()) s.id];
        final int eigene;
        if (id == null) {
          eigene = await _db.into(_db.stichworte).insert(StichworteCompanion.insert(
                position: reihenfolge.length + 1,
                stichwort: stichwort,
                kategorie: kategorie,
                ziel: Value(ziel),
                zahlungsart: Value(zahlungsart),
                zuordnung: Value(zuordnung),
              ));
        } else {
          await (_db.update(_db.stichworte)..where((s) => s.id.equals(id))).write(
            StichworteCompanion(
              stichwort: Value(stichwort),
              kategorie: Value(kategorie),
              ziel: Value(ziel),
              zahlungsart: Value(zahlungsart),
              zuordnung: Value(zuordnung),
            ),
          );
          eigene = id;
        }
        final bisher = reihenfolge.indexOf(eigene);
        if (bisher >= 0) reihenfolge.removeAt(bisher);
        final stelle = position == null
            ? (bisher >= 0 ? bisher : reihenfolge.length)
            : (position - 1).clamp(0, reihenfolge.length);
        reihenfolge.insert(stelle, eigene);
        await _nummeriere(reihenfolge);
      });

  /// So viele Stichwörter haben sich den Vertrag ([kredit] false) bzw. den
  /// Kredit ([kredit] true) mit dem Namen [name] gemerkt.
  Future<int> stichwoerterAuf({required bool kredit, required String name}) async {
    final anzahl = _db.stichworte.id.count();
    final abfrage = _db.selectOnly(_db.stichworte)
      ..addColumns([anzahl])
      ..where(_db.stichworte.zuordnung.equals(name) &
          _db.stichworte.zahlungsart.equals(kredit ? zahlungsartKreditrate : zahlungsartVertrag));
    return (await abfrage.getSingle()).read(anzahl)!;
  }

  /// Löscht ein Stichwort; die folgenden rücken auf.
  Future<void> stichwortLoeschen(int id) => _db.transaction(() async {
        await (_db.delete(_db.stichworte)..where((s) => s.id.equals(id))).go();
        await _nummeriere([for (final s in await _stichworte.get()) s.id]);
      });

  /// Schreibt die Positionen 1, 2, 3 … in der Reihenfolge der [ids].
  Future<void> _nummeriere(List<int> ids) async {
    for (final (i, id) in ids.indexed) {
      await (_db.update(_db.stichworte)..where((s) => s.id.equals(id)))
          .write(StichworteCompanion(position: Value(i + 1)));
    }
  }

  /// Legt die Stichwörter der Finanzmappe an – für eine leere Liste.
  Future<void> standardlisteAnlegen() => _db.stichwortlisteAnlegen();

  /// Die eingelesenen Buchungen, die älteste zuerst.
  Stream<List<ImportZeile>> beobachteImport() => (_db.select(_db.importzeilen)
        ..orderBy([
          (z) => OrderingTerm(expression: z.buchungstag),
          (z) => OrderingTerm(expression: z.id),
        ]))
      .watch();

  /// Nimmt eingelesene Buchungen in die Importliste auf.
  Future<void> einlesen(List<ImportzeilenCompanion> zeilen) =>
      _db.batch((b) => b.insertAll(_db.importzeilen, zeilen));

  /// Ändert die von Hand gewählten Angaben einer Zeile der Importliste.
  Future<void> zeileAendern(int id, ImportzeilenCompanion daten) =>
      (_db.update(_db.importzeilen)..where((z) => z.id.equals(id))).write(daten);

  Future<void> zeileLoeschen(int id) =>
      (_db.delete(_db.importzeilen)..where((z) => z.id.equals(id))).go();

  /// Leert die Importliste. Buchungen und Zahlungen bleiben unberührt.
  Future<void> listeLeeren() => _db.delete(_db.importzeilen).go();

  /// Schreibt die [zeilen] ins Haushaltsbuch bzw. zu den Zahlungen und nimmt
  /// sie aus der Importliste – alles oder nichts. Wirft [ZahlungszielFehlt],
  /// wenn es den Vertrag oder Kredit einer Zahlung nicht gibt, und
  /// [ImportzeileFehlt], wenn eine der Zeilen nicht mehr in der Importliste
  /// steht – sie ist dann schon übernommen oder entfernt.
  Future<void> uebernehmen(List<Uebernahme> zeilen) => _db.transaction(() async {
        for (final z in zeilen) {
          final zahlung = z.zahlung;
          if (zahlung != null) {
            await pruefeZahlungsziel(
              _db,
              // Wie die Importliste es liest: Was kein Vertrag ist, ist ein Kredit.
              kredit: zahlung.zahlungsart.value != zahlungsartVertrag,
              name: zahlung.zuordnung.value,
            );
          }
          // Vor dem Buchen aus der Liste nehmen: Steht die Zeile nicht mehr
          // darin, buchte ein zweites Übernehmen dieselbe Buchung noch einmal.
          final entfernt =
              await (_db.delete(_db.importzeilen)..where((i) => i.id.equals(z.importId))).go();
          if (entfernt == 0) throw ImportzeileFehlt(z.importId);
          if (z.buchung != null) await _db.into(_db.buchungen).insert(z.buchung!);
          if (zahlung != null) await _db.into(_db.zahlungen).insert(zahlung);
        }
      });
}

/// Eine Zeile soll übernommen werden, die nicht mehr in der Importliste
/// steht. Übernommen ist dann nichts.
class ImportzeileFehlt implements Exception {
  const ImportzeileFehlt(this.importId);

  final int importId;

  @override
  String toString() => 'Die Buchung steht nicht mehr in der Importliste.';
}
