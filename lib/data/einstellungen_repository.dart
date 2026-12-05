import 'package:drift/drift.dart';

import 'buchungen_repository.dart';
import 'db/datenbank.dart';

/// Eine Auswahlliste enthält den Wert schon.
class ListenwertVergeben implements Exception {
  const ListenwertVergeben(this.wert);

  final String wert;

  @override
  String toString() => 'Der Wert „$wert“ steht schon in der Liste.';
}

/// Ändern der Vorgaben, Personen, Auswahllisten und Steuerparameter.
class EinstellungenRepository {
  EinstellungenRepository(this._db);

  final AppDatenbank _db;

  /// Listen, die sich in den Einstellungen pflegen lassen. Die übrigen Listen
  /// sind fest, weil die Rechenlogik an ihren Werten hängt.
  static const pflegbareListen = {Listen.kategorienEinnahmen, Listen.kategorienAusgaben};

  Future<void> setze(Einstellung einstellung, String wert) =>
      _db.setzeEinstellung(einstellung, wert);

  Future<void> speicherePerson(int id, PersonenCompanion daten) =>
      (_db.update(_db.personen)..where((p) => p.id.equals(id))).write(daten);

  Future<bool> _enthaelt(String liste, String wert) async {
    final treffer = await (_db.select(_db.listenwerte)
          ..where((l) => l.liste.equals(liste) & l.wert.equals(wert)))
        .get();
    return treffer.isNotEmpty;
  }

  /// Hängt [wert] an das Ende der Liste an.
  Future<void> listenwertAnlegen(String liste, String wert) async {
    assert(pflegbareListen.contains(liste));
    if (await _enthaelt(liste, wert)) throw ListenwertVergeben(wert);
    final letzte = _db.listenwerte.position.max();
    final abfrage = _db.selectOnly(_db.listenwerte)
      ..addColumns([letzte])
      ..where(_db.listenwerte.liste.equals(liste));
    final position = (await abfrage.getSingle()).read(letzte);
    await _db.into(_db.listenwerte).insert(
          ListenwerteCompanion.insert(liste: liste, wert: wert, position: (position ?? -1) + 1),
        );
  }

  /// Benennt einen Listenwert um und zieht alle Einträge mit, die ihn tragen:
  /// Einnahmen, Ausgaben, Verträge, Budgets und Buchungen des passenden Typs.
  Future<void> listenwertUmbenennen(String liste, String alt, String neu) async {
    assert(pflegbareListen.contains(liste));
    if (alt == neu) return;
    if (await _enthaelt(liste, neu)) throw ListenwertVergeben(neu);
    await _db.transaction(() async {
      await (_db.update(_db.listenwerte)..where((l) => l.liste.equals(liste) & l.wert.equals(alt)))
          .write(ListenwerteCompanion(wert: Value(neu)));
      final String buchungstyp;
      if (liste == Listen.kategorienEinnahmen) {
        buchungstyp = buchungstypEinnahme;
        await (_db.update(_db.einnahmen)..where((e) => e.kategorie.equals(alt)))
            .write(EinnahmenCompanion(kategorie: Value(neu)));
      } else {
        buchungstyp = buchungstypAusgabe;
        await (_db.update(_db.ausgaben)..where((a) => a.kategorie.equals(alt)))
            .write(AusgabenCompanion(kategorie: Value(neu)));
        await (_db.update(_db.vertraege)..where((v) => v.kategorie.equals(alt)))
            .write(VertraegeCompanion(kategorie: Value(neu)));
        await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(neu))).go();
        await (_db.update(_db.budgets)..where((b) => b.kategorie.equals(alt)))
            .write(BudgetsCompanion(kategorie: Value(neu)));
      }
      await (_db.update(_db.buchungen)
            ..where((b) => b.kategorie.equals(alt) & b.typ.equals(buchungstyp)))
          .write(BuchungenCompanion(kategorie: Value(neu)));
    });
  }

  /// Entfernt einen Wert aus der Liste. Einträge, die ihn noch tragen,
  /// behalten ihn; er lässt sich dann nur nicht mehr neu auswählen.
  Future<void> listenwertLoeschen(String liste, String wert) async {
    assert(pflegbareListen.contains(liste));
    await (_db.delete(_db.listenwerte)..where((l) => l.liste.equals(liste) & l.wert.equals(wert)))
        .go();
    // Ohne die Kategorie hat auch ihr Budget keinen Platz mehr.
    if (liste == Listen.kategorienAusgaben) {
      await (_db.delete(_db.budgets)..where((b) => b.kategorie.equals(wert))).go();
    }
  }

  /// Alle Stände aller Steuer- und Sozialparameter.
  Stream<List<ParameterwertZeile>> beobachteParameter() => (_db.select(_db.parameterwerte)
        ..orderBy([
          (p) => OrderingTerm(expression: p.bezeichnung),
          (p) => OrderingTerm(expression: p.gueltigAbJahr),
        ]))
      .watch();

  /// Legt für [schluessel] einen Stand ab [gueltigAbJahr] an oder ändert den
  /// vorhandenen. Bezeichnung und Hinweis kommen vom bisherigen Stand.
  Future<void> speichereParameter({
    required String schluessel,
    required int gueltigAbJahr,
    required double wert,
  }) async {
    final staende = await (_db.select(_db.parameterwerte)
          ..where((p) => p.schluessel.equals(schluessel)))
        .get();
    if (staende.isEmpty) throw ArgumentError.value(schluessel, 'schluessel', 'unbekannter Parameter');
    if (staende.any((s) => s.gueltigAbJahr == gueltigAbJahr)) {
      await (_db.update(_db.parameterwerte)
            ..where((p) => p.schluessel.equals(schluessel) & p.gueltigAbJahr.equals(gueltigAbJahr)))
          .write(ParameterwerteCompanion(wert: Value(wert)));
    } else {
      await _db.into(_db.parameterwerte).insert(ParameterwerteCompanion.insert(
            schluessel: schluessel,
            gueltigAbJahr: gueltigAbJahr,
            wert: wert,
            bezeichnung: staende.first.bezeichnung,
            hinweis: Value(staende.first.hinweis),
          ));
    }
  }

  /// Entfernt den Stand ab [gueltigAbJahr]; davor gilt wieder der ältere.
  Future<void> loescheParameter(String schluessel, int gueltigAbJahr) =>
      (_db.delete(_db.parameterwerte)
            ..where((p) => p.schluessel.equals(schluessel) & p.gueltigAbJahr.equals(gueltigAbJahr)))
          .go();
}
