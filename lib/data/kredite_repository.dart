import 'package:drift/drift.dart';

import 'belegverweise.dart';
import 'db/datenbank.dart';
import 'konten_repository.dart' show bestandskontoIdLesen;
import 'zahlungsziel.dart';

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
  /// Zahlungen, die Handwahl offener Importzeilen und die Stichwörter, die
  /// sich ihn gemerkt haben, mit um. Wirft [KreditnameVergeben] bei doppeltem
  /// Namen.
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
        await (_db.update(_db.importzeilen)..where((i) => _handwahlAuf(i, bisher.name)))
            .write(ImportzeilenCompanion(zuordnung: Value(name)));
        await (_db.update(_db.stichworte)..where((s) => _gemerktAuf(s, bisher.name)))
            .write(StichworteCompanion(zuordnung: Value(name)));
      }
    });
  }

  /// Löscht den Kredit samt seinen erfassten Zahlungen. Offene Importzeilen,
  /// die ihm von Hand zugeordnet waren, stehen danach wieder auf „nach
  /// Vorschlag“; Stichwörter, die sich ihn gemerkt haben, verlieren ihre
  /// Zuordnung. Steuerbelege zu den Zahlungen bleiben und zählen weiter, nur
  /// ihre Verbindung löst sich.
  Future<void> loeschen(KreditZeile kredit) {
    return _db.transaction(() async {
      // Nur die Nummern: Auch eine Zahlung mit unlesbarem Datum lässt sich löschen.
      final nummer = _db.zahlungen.id;
      final nummern = await (_db.selectOnly(_db.zahlungen)
            ..addColumns([nummer])
            ..where(_zahlungVon(_db.zahlungen, kredit.name)))
          .map((z) => z.read(nummer)!)
          .get();
      await loeseBelegeIn(_db, zahlungen: nummern);
      await (_db.delete(_db.zahlungen)..where((z) => _zahlungVon(z, kredit.name))).go();
      await (_db.update(_db.importzeilen)..where((i) => _handwahlAuf(i, kredit.name)))
          .write(const ImportzeilenCompanion(zahlungsart: Value(''), zuordnung: Value('')));
      await (_db.update(_db.stichworte)..where((s) => _gemerktAuf(s, kredit.name)))
          .write(const StichworteCompanion(zahlungsart: Value(null), zuordnung: Value(null)));
      await (_db.delete(_db.kredite)..where((k) => k.id.equals(kredit.id))).go();
    });
  }

  /// Erfasst eine Rate oder Sondertilgung auf den Kredit mit dem Namen
  /// [kredit]. Wirft [ZahlungszielFehlt], wenn es ihn nicht gibt. Die Zahlung
  /// steht beim Konto [kontoId], ohne es beim Konto aus der Umstellung (leer,
  /// wenn es keines gibt). Mit [eingang] zählt sie auf dem Konto als Eingang.
  Future<void> zahlungErfassen({
    required String kredit,
    required DateTime datum,
    required double betrag,
    required bool sondertilgung,
    String gezahltVon = gezahltVonGemeinsam,
    String notiz = '',
    int? kontoId,
    bool eingang = false,
  }) {
    return _db.transaction(() async {
      await pruefeZahlungsziel(_db, kredit: true, name: kredit);
      await _db.into(_db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: sondertilgung ? zahlungsartSondertilgung : zahlungsartKreditrate,
            zuordnung: kredit,
            betrag: betrag,
            gezahltVon: Value(gezahltVon),
            notiz: Value(notiz),
            kontoId: Value(kontoId ?? await bestandskontoIdLesen(_db)),
            zufluss: eingang ? const Value(true) : const Value.absent(),
          ));
    });
  }

  Expression<bool> _istKreditzahlung($ZahlungenTable z) =>
      z.zahlungsart.isIn(const [zahlungsartKreditrate, zahlungsartSondertilgung]);

  Expression<bool> _zahlungVon($ZahlungenTable z, String kreditname) =>
      z.zuordnung.equals(kreditname) & _istKreditzahlung(z);

  /// Bedingung: Die Importzeile ist von Hand diesem Kredit zugeordnet.
  Expression<bool> _handwahlAuf($ImportzeilenTable i, String kreditname) =>
      i.zuordnung.equals(kreditname) &
      i.zahlungsart.isIn(const [zahlungsartKreditrate, zahlungsartSondertilgung]);

  /// Das Stichwort hat sich den Kredit [kreditname] gemerkt.
  Expression<bool> _gemerktAuf($StichworteTable s, String kreditname) =>
      s.zuordnung.equals(kreditname) & s.zahlungsart.equals(zahlungsartKreditrate);
}
