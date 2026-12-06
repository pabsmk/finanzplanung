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
  ///
  /// [liquide], [kontostand] und [sparziele] bleiben leer, wenn sie fehlen.
  /// Von Hand gespeichert gilt der Stand als geprüft – eine Kennzeichnung
  /// „automatisch“ entfällt. Nennt [bisherigerMonat] einen anderen Monat, zieht
  /// der Stand von dort um: im selben Zug, damit nie zwei oder keiner da sind.
  Future<void> speichereStand({
    required DateTime monat,
    required double vermoegen,
    required double schulden,
    double? liquide,
    double? kontostand,
    double? sparziele,
    DateTime? bisherigerMonat,
  }) =>
      _db.transaction(() async {
        if (bisherigerMonat != null && !_gleicherTag(bisherigerMonat, monat)) {
          await loescheStand(bisherigerMonat);
        }
        // Jede Spalte ausdrücklich: Was im Companion fehlt, ließe das Ersetzen
        // beim alten Wert stehen.
        await _db.into(_db.vermoegensstaende).insertOnConflictUpdate(
              VermoegensstaendeCompanion.insert(
                monat: monat,
                vermoegen: vermoegen,
                schulden: schulden,
                liquide: Value(liquide),
                kontostand: Value(kontostand),
                sparziele: Value(sparziele),
                automatischAm: const Value(null),
              ),
            );
      });

  /// Hält den Stand zum 31.12. des Jahres [jahr] von selbst fest – gekennzeichnet
  /// als „automatisch“ am Tag [am]. Gibt es ihn schon, bleibt er unberührt.
  ///
  /// Danach merkt sich die Datenbank das Jahr ([Einstellung.jahresendstandJahr]);
  /// nennt sie es schon, geschieht nichts. So kommt ein Stand, den jemand
  /// gelöscht hat, nicht wieder. Gibt an, ob ein Stand dazugekommen ist.
  Future<bool> halteJahresendstandFest({
    required int jahr,
    required double vermoegen,
    required double schulden,
    double? liquide,
    double? kontostand,
    double? sparziele,
    required DateTime am,
  }) =>
      _db.transaction(() async {
        const merker = Einstellung.jahresendstandJahr;
        if ((await _db.einstellung(merker)).trim() == '$jahr') return false;
        final monat = DateTime.utc(jahr, 12, 31);
        final vorhanden = await (_db.select(_db.vermoegensstaende)
              ..where((s) => s.monat.equalsValue(monat)))
            .getSingleOrNull();
        if (vorhanden == null) {
          await _db.into(_db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
                monat: monat,
                vermoegen: vermoegen,
                schulden: schulden,
                liquide: Value(liquide),
                kontostand: Value(kontostand),
                sparziele: Value(sparziele),
                automatischAm: Value(DateTime.utc(am.year, am.month, am.day)),
              ));
        }
        await _db.setzeEinstellung(merker, '$jahr');
        return vorhanden == null;
      });

  Future<void> loescheStand(DateTime monat) =>
      (_db.delete(_db.vermoegensstaende)..where((s) => s.monat.equalsValue(monat))).go();
}

/// Ob [a] und [b] denselben Kalendertag nennen – so, wie die Datenbank ihn
/// speichert, gleich ob UTC oder Ortszeit.
bool _gleicherTag(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
