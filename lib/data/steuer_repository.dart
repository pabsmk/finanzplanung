import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Werte der Spalte `person` in [Steuerangaben] und [Rentenangaben].
const steuerPerson1 = 'Person 1';
const steuerPerson2 = 'Person 2';

/// Werte der Einstellung [Einstellung.zusammenveranlagung].
const zusammenveranlagungJa = 'ja';
const zusammenveranlagungNein = 'nein';

/// Steuerbelege, Lohn- und Rentenangaben und die Angaben des Haushalts.
class SteuerRepository {
  SteuerRepository(this._db);

  final AppDatenbank _db;

  /// Alle Belege, neueste zuerst.
  Stream<List<SteuerbelegZeile>> beobachteBelege() => (_db.select(_db.steuerbelege)
        ..orderBy([
          (b) => OrderingTerm(expression: b.datum, mode: OrderingMode.desc),
          (b) => OrderingTerm(expression: b.id, mode: OrderingMode.desc),
        ]))
      .watch();

  /// Legt einen Beleg an oder ändert den mit [id].
  Future<void> speichereBeleg(SteuerbelegeCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.steuerbelege).insert(daten);
    } else {
      await (_db.update(_db.steuerbelege)..where((b) => b.id.equals(id))).write(daten);
    }
  }

  Future<void> loescheBeleg(int id) =>
      (_db.delete(_db.steuerbelege)..where((b) => b.id.equals(id))).go();

  /// Die Lohnangaben aller Jahre und Personen.
  Stream<List<SteuerangabenZeile>> beobachteAngaben() => _db.select(_db.steuerangaben).watch();

  /// Speichert die Lohnangaben einer Person für ein Steuerjahr.
  Future<void> speichereAngaben(SteuerangabenCompanion daten) =>
      _db.into(_db.steuerangaben).insertOnConflictUpdate(daten);

  /// Die Angaben des Haushalts je Steuerjahr.
  Stream<List<SteuerjahrZeile>> beobachteSteuerjahre() => _db.select(_db.steuerjahre).watch();

  /// Die Renten beider Personen.
  Stream<List<RentenangabenZeile>> beobachteRentenangaben() =>
      _db.select(_db.rentenangaben).watch();

  Future<void> speichereRentenangaben(RentenangabenCompanion daten) =>
      _db.into(_db.rentenangaben).insertOnConflictUpdate(daten);

  /// Die Rentenanpassungen beider Personen, die früheste zuerst.
  Stream<List<RentenanpassungZeile>> beobachteRentenanpassungen() =>
      (_db.select(_db.rentenanpassungen)
            ..orderBy([
              (a) => OrderingTerm(expression: a.gueltigAb),
              (a) => OrderingTerm(expression: a.person),
            ]))
          .watch();

  /// Speichert die Monatsrenten einer Person ab [gueltigAb]; der Tag zählt als
  /// sein Monatserster. Eine Anpassung desselben Monats wird ersetzt, ebenso
  /// die bisherige mit dem Datum [bisherAb], wenn sie verschoben wurde.
  Future<void> speichereRentenanpassung({
    required String person,
    required DateTime gueltigAb,
    required double gesetzlicheRente,
    required double betriebsrente,
    required double privateRente,
    DateTime? bisherAb,
  }) {
    final ab = DateTime.utc(gueltigAb.year, gueltigAb.month);
    return _db.transaction(() async {
      if (bisherAb != null && bisherAb != ab) await loescheRentenanpassung(person, bisherAb);
      await _db.into(_db.rentenanpassungen).insertOnConflictUpdate(RentenanpassungenCompanion(
            person: Value(person),
            gueltigAb: Value(ab),
            gesetzlicheRente: Value(gesetzlicheRente),
            betriebsrente: Value(betriebsrente),
            privateRente: Value(privateRente),
          ));
    });
  }

  Future<void> loescheRentenanpassung(String person, DateTime gueltigAb) =>
      (_db.delete(_db.rentenanpassungen)
            ..where((a) => a.person.equals(person) & a.gueltigAb.equalsValue(gueltigAb)))
          .go();

  /// Speichert, was für den ganzen Haushalt gilt: Veranlagung und Kinderzahl
  /// für alle Jahre, die Kapitalerträge für [steuerjahr]. Ohne
  /// [kapitalertraege] zählen die Einnahmen der Kategorie „Kapitalerträge“.
  Future<void> speichereHaushalt({
    required int steuerjahr,
    required bool zusammenveranlagung,
    required int kinder,
    required double? kapitalertraege,
    required double kapitalertragsteuer,
  }) =>
      _db.transaction(() async {
        await _db.setzeEinstellung(
          Einstellung.zusammenveranlagung,
          zusammenveranlagung ? zusammenveranlagungJa : zusammenveranlagungNein,
        );
        await _db.setzeEinstellung(Einstellung.anzahlKinder, '$kinder');
        await _db.into(_db.steuerjahre).insertOnConflictUpdate(SteuerjahreCompanion(
              steuerjahr: Value(steuerjahr),
              kapitalertraege: Value(kapitalertraege),
              kapitalertragsteuer: Value(kapitalertragsteuer),
            ));
      });

  /// Wählt das Jahr der Steuerschätzung; `null` folgt wieder dem Planjahr.
  Future<void> setzeSteuerjahr(int? jahr) =>
      _db.setzeEinstellung(Einstellung.steuerjahr, jahr == null ? '' : '$jahr');
}
