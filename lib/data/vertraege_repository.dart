import 'package:drift/drift.dart';

import 'db/datenbank.dart';
import 'zahlungsziel.dart';

/// Wert von [Zahlungen.zahlungsart] für Zahlungen auf Verträge.
const zahlungsartVertrag = 'Vertragszahlung';

/// Wert von [Vertraege.status] für laufende Verträge.
const statusAktiv = 'Aktiv';

/// Ein anderer Vertrag trägt bereits diesen Namen. Zahlungen sind einem
/// Vertrag wie in der Finanzmappe über den Namen zugeordnet, deshalb muss er
/// eindeutig sein.
class VertragsnameVergeben implements Exception {
  const VertragsnameVergeben(this.name);
  final String name;

  @override
  String toString() => 'Es gibt bereits einen Vertrag „$name“.';
}

/// Lesen und Ändern von Verträgen und ihren Zahlungen.
class VertraegeRepository {
  VertraegeRepository(this._db);

  final AppDatenbank _db;

  Stream<List<VertragZeile>> beobachteVertraege() => (_db.select(_db.vertraege)
        ..orderBy([(v) => OrderingTerm(expression: v.name.lower())]))
      .watch();

  /// Alle auf Verträge erfassten Zahlungen.
  Stream<List<ZahlungZeile>> beobachteZahlungen() =>
      (_db.select(_db.zahlungen)..where((z) => z.zahlungsart.equals(zahlungsartVertrag))).watch();

  /// Legt einen Vertrag an oder ändert [bisher].
  ///
  /// Wird ein Vertrag umbenannt, ziehen seine Zahlungen und die Handwahl
  /// offener Importzeilen mit um. Wirft [VertragsnameVergeben], wenn der Name
  /// schon verwendet wird.
  Future<void> speichern(VertraegeCompanion daten, {VertragZeile? bisher}) {
    return _db.transaction(() async {
      final name = daten.name.value;
      final gleichnamige =
          await (_db.select(_db.vertraege)..where((v) => v.name.equals(name))).get();
      if (gleichnamige.any((v) => v.id != bisher?.id)) throw VertragsnameVergeben(name);

      if (bisher == null) {
        await _db.into(_db.vertraege).insert(daten);
        return;
      }
      await (_db.update(_db.vertraege)..where((v) => v.id.equals(bisher.id))).write(daten);
      if (bisher.name != name) {
        await (_db.update(_db.zahlungen)..where((z) => _zahlungVon(z, bisher.name)))
            .write(ZahlungenCompanion(zuordnung: Value(name)));
        await (_db.update(_db.importzeilen)..where((i) => _handwahlAuf(i, bisher.name)))
            .write(ImportzeilenCompanion(zuordnung: Value(name)));
      }
    });
  }

  /// Löscht den Vertrag samt seinen erfassten Zahlungen. Offene Importzeilen,
  /// die ihm von Hand zugeordnet waren, stehen danach wieder auf „nach
  /// Vorschlag“.
  Future<void> loeschen(VertragZeile vertrag) {
    return _db.transaction(() async {
      await (_db.delete(_db.zahlungen)..where((z) => _zahlungVon(z, vertrag.name))).go();
      await (_db.update(_db.importzeilen)..where((i) => _handwahlAuf(i, vertrag.name)))
          .write(const ImportzeilenCompanion(zahlungsart: Value(''), zuordnung: Value('')));
      await (_db.delete(_db.vertraege)..where((v) => v.id.equals(vertrag.id))).go();
    });
  }

  /// Erfasst eine Zahlung auf den Vertrag mit dem Namen [vertrag]. Wirft
  /// [ZahlungszielFehlt], wenn es ihn nicht gibt.
  Future<void> zahlungErfassen({
    required String vertrag,
    required DateTime datum,
    required double betrag,
    String notiz = '',
  }) {
    return _db.transaction(() async {
      await pruefeZahlungsziel(_db, kredit: false, name: vertrag);
      await _db.into(_db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: zahlungsartVertrag,
            zuordnung: vertrag,
            betrag: betrag,
            notiz: Value(notiz),
          ));
    });
  }

  /// Bedingung: Zahlung gehört zum Vertrag mit diesem Namen.
  Expression<bool> _zahlungVon($ZahlungenTable z, String vertragsname) =>
      z.zuordnung.equals(vertragsname) & z.zahlungsart.equals(zahlungsartVertrag);

  /// Bedingung: Die Importzeile ist von Hand diesem Vertrag zugeordnet.
  Expression<bool> _handwahlAuf($ImportzeilenTable i, String vertragsname) =>
      i.zuordnung.equals(vertragsname) & i.zahlungsart.equals(zahlungsartVertrag);
}
