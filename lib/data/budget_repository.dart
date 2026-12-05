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

  /// Legt das Budget der [kategorie] fest; 0 entfernt es.
  Future<void> setze(String kategorie, double betrag) async {
    if (betrag == 0) {
      await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(kategorie))).go();
    } else {
      await _db.into(_db.budgets).insertOnConflictUpdate(
            BudgetsCompanion.insert(kategorie: kategorie, betrag: betrag),
          );
    }
  }
}
