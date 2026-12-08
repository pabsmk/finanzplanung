import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/posten/betragsaenderung.dart';
import '../domain/verlauf/verlauf.dart';
import 'db/datenbank.dart';

/// Lesen und Ändern der Monatsbudgets je Kategorie.
class BudgetRepository {
  BudgetRepository(this._db);

  final AppDatenbank _db;

  /// Budget je Kategorie; Kategorien ohne Budget fehlen.
  Stream<Map<String, double>> beobachteBudgets() => _db
      .select(_db.budgets)
      .watch()
      .map((zeilen) => {for (final z in zeilen) z.kategorie: z.betrag});

  /// Legt den Ausgangswert des Budgets der [kategorie] fest; 0 entfernt ihn.
  /// Budgetänderungen der Kategorie bleiben dabei unberührt.
  Future<void> setze(String kategorie, double betrag) async {
    if (betrag == 0) {
      await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(kategorie))).go();
    } else {
      await _db.into(_db.budgets).insertOnConflictUpdate(
            BudgetsCompanion.insert(kategorie: kategorie, betrag: betrag),
          );
    }
  }

  /// Die Budgetänderungen je Kategorie, je Kategorie die früheste zuerst.
  /// Kategorien ohne Budgetänderungen fehlen in der Map.
  Stream<Map<String, List<Stand<double>>>> beobachteStaende() =>
      (_db.select(_db.budgetstaende)
            ..orderBy([
              (s) => OrderingTerm(expression: s.kategorie),
              (s) => OrderingTerm(expression: s.gueltigAb),
            ]))
          .watch()
          .map((zeilen) {
        final staende = <String, List<Stand<double>>>{};
        for (final z in zeilen) {
          (staende[z.kategorie] ??= []).add(Stand(gueltigAb: z.gueltigAb, wert: z.betrag));
        }
        return staende;
      });

  /// Speichert für [kategorie] eine Budgetänderung: [betrag] gilt ab dem
  /// Monatsersten von [gueltigAb]; 0 heißt „ab dann kein Budget“. Eine
  /// Budgetänderung, die schon in diesem Monat liegt, wird ersetzt; mit
  /// [bisherAb] wird die Budgetänderung an diesem Tag verschoben. Prüft nicht,
  /// ob eine Liste die Kategorie führt, und legt keine Zeile in `budgets` an.
  Future<void> standSpeichern(
    String kategorie, {
    required DateTime gueltigAb,
    required double betrag,
    DateTime? bisherAb,
  }) {
    final ab = aenderungstag(gueltigAb);
    // Die Tage stehen als JJJJ-MM-TT in der Datenbank; als Text verglichen
    // liegt so jeder Tag des Monats zwischen dem ersten und dem letzten.
    const tage = DatumConverter();
    final von = tage.toSql(ab);
    final bis = tage.toSql(eomonth(ab));
    final staende = _db.budgetstaende;
    return _db.transaction(() async {
      if (bisherAb != null) {
        await (_db.delete(staende)
              ..where((s) => s.kategorie.equals(kategorie))
              ..where((s) => s.gueltigAb.equalsValue(nurDatum(bisherAb))))
            .go();
      }
      await (_db.delete(staende)
            ..where((s) => s.kategorie.equals(kategorie))
            ..where((s) => s.gueltigAb.isBetweenValues(von, bis)))
          .go();
      await _db.into(staende).insert(BudgetstaendeCompanion.insert(
            kategorie: kategorie,
            gueltigAb: ab,
            betrag: betrag,
          ));
    });
  }

  /// Löscht die Budgetänderung der [kategorie] am Tag [gueltigAb]; gibt es dort
  /// keine, geschieht nichts.
  Future<void> standLoeschen(String kategorie, DateTime gueltigAb) async {
    await (_db.delete(_db.budgetstaende)
          ..where((s) => s.kategorie.equals(kategorie))
          ..where((s) => s.gueltigAb.equalsValue(nurDatum(gueltigAb))))
        .go();
  }
}
