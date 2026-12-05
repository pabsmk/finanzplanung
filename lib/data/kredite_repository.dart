import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Werte von [Zahlungen.zahlungsart] für Zahlungen auf Kredite.
const zahlungsartKreditrate = 'Kreditrate';
const zahlungsartSondertilgung = 'Sondertilgung';

/// Werte von [Zahlungen.gezahltVon]; die Personen stehen dort mit ihrer
/// festen Rolle, nicht mit ihrem Namen.
const gezahltVonGemeinsam = 'Gemeinsam';
const gezahltVonPerson1 = 'Person 1';
const gezahltVonPerson2 = 'Person 2';

/// Ein anderer Kredit trägt bereits diesen Namen. Zahlungen sind einem Kredit
/// wie in der Finanzmappe über den Namen zugeordnet.
class KreditnameVergeben implements Exception {
  const KreditnameVergeben(this.name);
  final String name;

  @override
  String toString() => 'Es gibt bereits einen Kredit „$name“.';
}

/// Lesen und Ändern von Krediten und ihren Zahlungen.
class KrediteRepository {
  KrediteRepository(this._db);

  final AppDatenbank _db;

  Stream<List<KreditZeile>> beobachteKredite() => (_db.select(_db.kredite)
        ..orderBy([(k) => OrderingTerm(expression: k.name.lower())]))
      .watch();

  /// Alle auf Kredite erfassten Raten und Sondertilgungen.
  Stream<List<ZahlungZeile>> beobachteZahlungen() =>
      (_db.select(_db.zahlungen)..where(_istKreditzahlung)).watch();

  /// Legt einen Kredit an oder ändert [bisher]; beim Umbenennen ziehen die
  /// Zahlungen mit um. Wirft [KreditnameVergeben] bei doppeltem Namen.
  Future<void> speichern(KrediteCompanion daten, {KreditZeile? bisher}) {
    return _db.transaction(() async {
      final name = daten.name.value;
      final gleichnamige =
          await (_db.select(_db.kredite)..where((k) => k.name.equals(name))).get();
      if (gleichnamige.any((k) => k.id != bisher?.id)) throw KreditnameVergeben(name);

      if (bisher == null) {
        await _db.into(_db.kredite).insert(daten);
        return;
      }
      await (_db.update(_db.kredite)..where((k) => k.id.equals(bisher.id))).write(daten);
      if (bisher.name != name) {
        await (_db.update(_db.zahlungen)..where((z) => _zahlungVon(z, bisher.name)))
            .write(ZahlungenCompanion(zuordnung: Value(name)));
      }
    });
  }

  /// Löscht den Kredit samt seinen erfassten Zahlungen.
  Future<void> loeschen(KreditZeile kredit) {
    return _db.transaction(() async {
      await (_db.delete(_db.zahlungen)..where((z) => _zahlungVon(z, kredit.name))).go();
      await (_db.delete(_db.kredite)..where((k) => k.id.equals(kredit.id))).go();
    });
  }

  Future<void> zahlungErfassen({
    required String kredit,
    required DateTime datum,
    required double betrag,
    required bool sondertilgung,
    String gezahltVon = gezahltVonGemeinsam,
    String notiz = '',
  }) {
    return _db.into(_db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: datum,
          zahlungsart: sondertilgung ? zahlungsartSondertilgung : zahlungsartKreditrate,
          zuordnung: kredit,
          betrag: betrag,
          gezahltVon: Value(gezahltVon),
          notiz: Value(notiz),
        ));
  }

  Expression<bool> _istKreditzahlung($ZahlungenTable z) =>
      z.zahlungsart.isIn(const [zahlungsartKreditrate, zahlungsartSondertilgung]);

  Expression<bool> _zahlungVon($ZahlungenTable z, String kreditname) =>
      z.zuordnung.equals(kreditname) & _istKreditzahlung(z);
}
