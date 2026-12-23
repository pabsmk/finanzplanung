import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import 'db/datenbank.dart';

/// So meldet das Repository einen Posten, den es nicht (mehr) gibt.
const _gibtEsNicht = 'Den einmaligen Posten gibt es nicht mehr.';

/// Lesen und Ändern der einmaligen Posten des Jahresplans. Ob ein Posten
/// bezahlt ist, steht nur hier am Posten – nie im Verlauf der erledigten
/// Termine.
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
  ///
  /// Ein tatsächlicher Betrag gehört zu einem Tag „bezahlt am“: Kommt er ohne
  /// diesen Tag, gibt es einen [ArgumentError]; wird der Tag geleert, fällt
  /// der Betrag mit. Was nicht mitkommt, bleibt stehen. Gibt es die
  /// Abrechnung [id] nicht (mehr), wirft es [StateError] und schreibt nichts.
  Future<void> speichern(AbrechnungenCompanion daten, {int? id}) async {
    daten = _geprueft(daten);
    if (id == null) {
      await _db.into(_db.abrechnungen).insert(daten);
    } else {
      final geaendert =
          await (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(daten);
      if (geaendert == 0) throw StateError(_gibtEsNicht);
    }
  }

  static AbrechnungenCompanion _geprueft(AbrechnungenCompanion daten) {
    final ist = daten.istBetrag;
    final bezahlt = daten.bezahltAm;
    if (ist.present && ist.value != null) {
      _pruefeEndlich(ist.value!);
      if (!bezahlt.present || bezahlt.value == null) {
        throw ArgumentError('Ein tatsächlicher Betrag braucht „bezahlt am“.');
      }
    }
    if (bezahlt.present && bezahlt.value == null) {
      return daten.copyWith(istBetrag: const Value(null));
    }
    return daten;
  }

  static void _pruefeEndlich(double istBetrag) {
    if (!istBetrag.isFinite) {
      throw ArgumentError.value(istBetrag, 'istBetrag', 'Der Betrag muss eine endliche Zahl sein.');
    }
  }

  /// Hält fest, dass der Posten [id] am [bezahltAm] bezahlt bzw.
  /// gutgeschrieben wurde, mit [istBetrag] als tatsächlichem Betrag; ohne ihn
  /// gilt der geplante, und ein früher festgehaltener fällt weg. Wirft
  /// [StateError], wenn es den Posten nicht gibt.
  Future<void> alsBezahltAbhaken(int id, {required DateTime bezahltAm, double? istBetrag}) async {
    if (istBetrag != null) _pruefeEndlich(istBetrag);
    final geaendert = await (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(
      AbrechnungenCompanion(
        bezahltAm: Value(nurDatum(bezahltAm)),
        istBetrag: Value(istBetrag),
      ),
    );
    if (geaendert == 0) throw StateError(_gibtEsNicht);
  }

  /// Nimmt „bezahlt am“ und den tatsächlichen Betrag am Posten [id] zurück und
  /// gibt die Zeile von vorher zurück; `null`, wenn es ihn nicht gibt.
  Future<AbrechnungZeile?> bezahltZuruecknehmen(int id) => _db.transaction(() async {
        final vorher = await (_db.select(_db.abrechnungen)..where((a) => a.id.equals(id)))
            .getSingleOrNull();
        if (vorher == null) return null;
        await (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(
          const AbrechnungenCompanion(bezahltAm: Value(null), istBetrag: Value(null)),
        );
        return vorher;
      });

  /// Trägt [neue] in einem Zug ein; gelöscht oder geändert wird nichts.
  /// Scheitert eine Zeile, entsteht keine. Gibt die Zahl der eingetragenen
  /// Abrechnungen zurück. Übernommene Posten sind nie bezahlt: Eine Zeile mit
  /// „bezahlt am“ oder tatsächlichem Betrag ergibt einen [ArgumentError], und
  /// es wird nichts eingetragen.
  Future<int> uebernehmen(List<AbrechnungenCompanion> neue) async {
    for (final abrechnung in neue) {
      if ((abrechnung.bezahltAm.present && abrechnung.bezahltAm.value != null) ||
          (abrechnung.istBetrag.present && abrechnung.istBetrag.value != null)) {
        throw ArgumentError('Übernommene Posten sind nie bezahlt.');
      }
    }
    return _db.transaction(() async {
      for (final abrechnung in neue) {
        await _db.into(_db.abrechnungen).insert(abrechnung);
      }
      return neue.length;
    });
  }

  Future<void> loeschen(int id) =>
      (_db.delete(_db.abrechnungen)..where((a) => a.id.equals(id))).go();
}
