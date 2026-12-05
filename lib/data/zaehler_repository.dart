import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/zaehler/preise.dart';
import 'db/datenbank.dart';

/// Ein Zähler mit diesem Namen existiert schon.
class ZaehlernameVergeben implements Exception {
  const ZaehlernameVergeben(this.name);

  final String name;

  @override
  String toString() => 'Den Zähler „$name“ gibt es schon.';
}

/// Für den Zähler gibt es an diesem Tag schon eine Ablesung.
class AblesungVorhanden implements Exception {
  const AblesungVorhanden();

  @override
  String toString() => 'Für diesen Tag gibt es schon eine Ablesung.';
}

/// Für den Zähler beginnt an diesem Tag schon ein Preisstand.
class PreisstandVorhanden implements Exception {
  const PreisstandVorhanden();

  @override
  String toString() => 'Für diesen Tag gibt es schon einen Preisstand.';
}

/// Lesen und Ändern der Zähler und Vorräte mit ihren Ablesungen, Preisen,
/// Gutschriften, Lieferungen und Abrechnungen.
class ZaehlerRepository {
  ZaehlerRepository(this._db);

  final AppDatenbank _db;

  /// Notiz der Ablesung, die mit einer Abrechnung entsteht.
  static const notizAbrechnung = 'Jahresabrechnung';

  /// Notiz der Ablesung, die mit einer Lieferung entsteht.
  static const notizLieferung = 'nach Lieferung';

  /// Alle Zähler in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<ZaehlerZeile>> beobachteZaehler() =>
      (_db.select(_db.zaehler)..orderBy([(z) => OrderingTerm(expression: z.id)])).watch();

  /// Legt einen Zähler an oder ändert den mit [id] und liefert seine id.
  /// Namen sind eindeutig.
  Future<int> speichereZaehler(ZaehlerCompanion daten, {int? id}) async {
    if (daten.name.present) {
      final gleichnamig = await (_db.select(_db.zaehler)
            ..where((z) => z.name.equals(daten.name.value)))
          .getSingleOrNull();
      if (gleichnamig != null && gleichnamig.id != id) throw ZaehlernameVergeben(daten.name.value);
    }
    if (id == null) return _db.into(_db.zaehler).insert(daten);
    await (_db.update(_db.zaehler)..where((z) => z.id.equals(id))).write(daten);
    return id;
  }

  /// Löscht den Zähler mit allem, was zu ihm gehört.
  Future<void> loescheZaehler(int id) => _db.transaction(() async {
        final staende = _db.selectOnly(_db.preisstaende)
          ..addColumns([_db.preisstaende.id])
          ..where(_db.preisstaende.zaehlerId.equals(id));
        await (_db.delete(_db.preisbestandteile)..where((b) => b.preisstandId.isInQuery(staende)))
            .go();
        await (_db.delete(_db.preisstaende)..where((p) => p.zaehlerId.equals(id))).go();
        await (_db.delete(_db.zaehlergutschriften)..where((g) => g.zaehlerId.equals(id))).go();
        await (_db.delete(_db.lieferungen)..where((l) => l.zaehlerId.equals(id))).go();
        await (_db.delete(_db.zaehlerabrechnungen)..where((a) => a.zaehlerId.equals(id))).go();
        await (_db.delete(_db.zaehlerstaende)..where((s) => s.zaehlerId.equals(id))).go();
        await (_db.delete(_db.zaehler)..where((z) => z.id.equals(id))).go();
      });

  // --- Ablesungen ---------------------------------------------------------

  /// Alle Ablesungen, neueste zuerst.
  Stream<List<ZaehlerstandZeile>> beobachteStaende() => (_db.select(_db.zaehlerstaende)
        ..orderBy([
          (s) => OrderingTerm(expression: s.datum, mode: OrderingMode.desc),
          (s) => OrderingTerm(expression: s.zaehlerId),
        ]))
      .watch();

  Future<ZaehlerstandZeile?> _standAm(int zaehlerId, DateTime datum) =>
      (_db.select(_db.zaehlerstaende)
            ..where((s) => s.zaehlerId.equals(zaehlerId) & s.datum.equalsValue(datum)))
          .getSingleOrNull();

  /// Legt eine Ablesung an oder ändert die mit [id]. Je Zähler und Tag gibt
  /// es höchstens eine. Mit [neuerStand] wurde der Zähler an dem Tag
  /// getauscht: [stand] ist der Endstand des alten, [neuerStand] der
  /// Anfangsstand des neuen Zählers.
  Future<void> speichereStand({
    required int zaehlerId,
    required DateTime datum,
    required double stand,
    double? neuerStand,
    String notiz = '',
    int? id,
  }) async {
    final amSelbenTag = await _standAm(zaehlerId, datum);
    if (amSelbenTag != null && amSelbenTag.id != id) throw const AblesungVorhanden();
    final daten = ZaehlerstaendeCompanion(
      zaehlerId: Value(zaehlerId),
      datum: Value(datum),
      stand: Value(stand),
      neuerStand: Value(neuerStand),
      notiz: Value(notiz),
    );
    if (id == null) {
      await _db.into(_db.zaehlerstaende).insert(daten);
    } else {
      await (_db.update(_db.zaehlerstaende)..where((s) => s.id.equals(id))).write(daten);
    }
  }

  Future<void> loescheStand(int id) =>
      (_db.delete(_db.zaehlerstaende)..where((s) => s.id.equals(id))).go();

  // --- Preise -------------------------------------------------------------

  /// Alle Preisstände, neueste zuerst.
  Stream<List<PreisstandZeile>> beobachtePreisstaende() => (_db.select(_db.preisstaende)
        ..orderBy([
          (p) => OrderingTerm(expression: p.gueltigAb, mode: OrderingMode.desc),
          (p) => OrderingTerm(expression: p.zaehlerId),
        ]))
      .watch();

  /// Die Bestandteile aller Preisstände in ihrer Reihenfolge.
  Stream<List<PreisbestandteilZeile>> beobachtePreisbestandteile() =>
      (_db.select(_db.preisbestandteile)
            ..orderBy([
              (b) => OrderingTerm(expression: b.preisstandId),
              (b) => OrderingTerm(expression: b.position),
            ]))
          .watch();

  /// Legt einen Preisstand an oder ersetzt den mit [id]. Je Zähler beginnt
  /// an einem Tag höchstens einer; die früheren bleiben unverändert stehen.
  Future<void> speicherePreisstand({
    required int zaehlerId,
    required Preisstand stand,
    int? id,
  }) =>
      _db.transaction(() async {
        final amSelbenTag = await (_db.select(_db.preisstaende)
              ..where((p) =>
                  p.zaehlerId.equals(zaehlerId) & p.gueltigAb.equalsValue(stand.gueltigAb)))
            .getSingleOrNull();
        if (amSelbenTag != null && amSelbenTag.id != id) throw const PreisstandVorhanden();
        final daten = PreisstaendeCompanion(
          zaehlerId: Value(zaehlerId),
          gueltigAb: Value(stand.gueltigAb),
          anbieter: Value(stand.anbieter),
          tarif: Value(stand.tarif),
          preisgarantieBis: Value(stand.preisgarantieBis),
          abschlagMonat: Value(stand.abschlagMonat),
          faktor: Value(stand.faktor),
          notiz: Value(stand.notiz),
        );
        final int ziel;
        if (id == null) {
          ziel = await _db.into(_db.preisstaende).insert(daten);
        } else {
          ziel = id;
          await (_db.update(_db.preisstaende)..where((p) => p.id.equals(id))).write(daten);
          await (_db.delete(_db.preisbestandteile)..where((b) => b.preisstandId.equals(id))).go();
        }
        await _db.batch((b) {
          b.insertAll(_db.preisbestandteile, [
            for (final (i, teil) in stand.bestandteile.indexed)
              PreisbestandteileCompanion.insert(
                preisstandId: ziel,
                position: i,
                bezeichnung: teil.bezeichnung,
                art: teil.art.schluessel,
                betrag: teil.betrag,
              ),
          ]);
        });
      });

  Future<void> loeschePreisstand(int id) => _db.transaction(() async {
        await (_db.delete(_db.preisbestandteile)..where((b) => b.preisstandId.equals(id))).go();
        await (_db.delete(_db.preisstaende)..where((p) => p.id.equals(id))).go();
      });

  // --- Boni und Gutschriften ----------------------------------------------

  /// Alle Gutschriften, neueste zuerst.
  Stream<List<GutschriftZeile>> beobachteGutschriften() => (_db.select(_db.zaehlergutschriften)
        ..orderBy([
          (g) => OrderingTerm(expression: g.datum, mode: OrderingMode.desc),
          (g) => OrderingTerm(expression: g.id),
        ]))
      .watch();

  Future<void> speichereGutschrift({
    required int zaehlerId,
    required DateTime datum,
    required String bezeichnung,
    required double betrag,
    int? id,
  }) async {
    final daten = ZaehlergutschriftenCompanion(
      zaehlerId: Value(zaehlerId),
      datum: Value(datum),
      bezeichnung: Value(bezeichnung),
      betrag: Value(betrag),
    );
    if (id == null) {
      await _db.into(_db.zaehlergutschriften).insert(daten);
    } else {
      await (_db.update(_db.zaehlergutschriften)..where((g) => g.id.equals(id))).write(daten);
    }
  }

  Future<void> loescheGutschrift(int id) =>
      (_db.delete(_db.zaehlergutschriften)..where((g) => g.id.equals(id))).go();

  // --- Lieferungen --------------------------------------------------------

  /// Alle Lieferungen, neueste zuerst.
  Stream<List<LieferungZeile>> beobachteLieferungen() => (_db.select(_db.lieferungen)
        ..orderBy([
          (l) => OrderingTerm(expression: l.datum, mode: OrderingMode.desc),
          (l) => OrderingTerm(expression: l.id),
        ]))
      .watch();

  /// Legt eine Lieferung an oder ändert die mit [id]. Mit [bestandDanach]
  /// wird der Bestand nach der Lieferung zugleich als Ablesung des Tages
  /// festgehalten.
  Future<void> speichereLieferung({
    required int zaehlerId,
    required DateTime datum,
    required double menge,
    required double betrag,
    String notiz = '',
    double? bestandDanach,
    int? id,
  }) =>
      _db.transaction(() async {
        final daten = LieferungenCompanion(
          zaehlerId: Value(zaehlerId),
          datum: Value(datum),
          menge: Value(menge),
          betrag: Value(betrag),
          notiz: Value(notiz),
        );
        if (id == null) {
          await _db.into(_db.lieferungen).insert(daten);
        } else {
          await (_db.update(_db.lieferungen)..where((l) => l.id.equals(id))).write(daten);
        }
        if (bestandDanach == null) return;
        final amSelbenTag = await _standAm(zaehlerId, datum);
        await speichereStand(
          zaehlerId: zaehlerId,
          datum: datum,
          stand: bestandDanach,
          notiz: amSelbenTag?.notiz ?? notizLieferung,
          id: amSelbenTag?.id,
        );
      });

  Future<void> loescheLieferung(int id) =>
      (_db.delete(_db.lieferungen)..where((l) => l.id.equals(id))).go();

  // --- Jahresabrechnungen -------------------------------------------------

  /// Alle festgehaltenen Abrechnungen, neueste zuerst.
  Stream<List<ZaehlerabrechnungZeile>> beobachteAbrechnungen() =>
      (_db.select(_db.zaehlerabrechnungen)
            ..orderBy([
              (a) => OrderingTerm(expression: a.bis, mode: OrderingMode.desc),
              (a) => OrderingTerm(expression: a.zaehlerId),
            ]))
          .watch();

  /// Hält eine Abrechnung fest oder ändert die mit [id]; [bis] ist der letzte
  /// Tag des Zeitraums. Die jüngste Abrechnung eines Zählers stellt ihn auf
  /// das nächste Abrechnungsjahr um: Es beginnt am Tag nach [bis] mit dem
  /// [endstand]. Der Endstand wird außerdem als Ablesung festgehalten.
  Future<void> speichereAbrechnung({
    required int zaehlerId,
    required DateTime von,
    required DateTime bis,
    required double anfangsstand,
    required double endstand,
    double? kosten,
    double? abschlaege,
    String notiz = '',
    int? id,
  }) =>
      _db.transaction(() async {
        final tabelle = _db.zaehlerabrechnungen;
        final alt = id == null
            ? null
            : await (_db.select(tabelle)..where((a) => a.id.equals(id))).getSingle();
        final daten = ZaehlerabrechnungenCompanion(
          zaehlerId: Value(zaehlerId),
          von: Value(von),
          bis: Value(bis),
          anfangsstand: Value(anfangsstand),
          endstand: Value(endstand),
          kosten: Value(kosten),
          abschlaege: Value(abschlaege),
          notiz: Value(notiz),
        );
        if (id == null) {
          await _db.into(tabelle).insert(daten);
        } else {
          await (_db.update(tabelle)..where((a) => a.id.equals(id))).write(daten);
        }

        final zaehler =
            await (_db.select(_db.zaehler)..where((z) => z.id.equals(zaehlerId))).getSingle();
        final alle = await (_db.select(tabelle)..where((a) => a.zaehlerId.equals(zaehlerId))).get();
        final juengste = alle.every((a) => !a.bis.isAfter(bis));
        final beginn = zaehler.abrechnungsbeginn;
        // Beim Ändern zieht der Beginn mit, wenn er aus dieser Abrechnung stammt.
        final ausDieser = alt != null && beginn == plusTage(alt.bis, 1);
        if (juengste && (ausDieser || beginn == null || !beginn.isAfter(bis))) {
          await (_db.update(_db.zaehler)..where((z) => z.id.equals(zaehlerId))).write(
            ZaehlerCompanion(
              abrechnungsbeginn: Value(plusTage(bis, 1)),
              standBeiBeginn: Value(endstand),
            ),
          );
        }

        final amEndtag = await _standAm(zaehlerId, bis);
        if (amEndtag == null) {
          await _db.into(_db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
                zaehlerId: zaehlerId,
                datum: bis,
                stand: endstand,
                notiz: const Value(notizAbrechnung),
              ));
        } else if (alt != null && amEndtag.notiz == notizAbrechnung) {
          // Die mit der Abrechnung entstandene Ablesung folgt einer Korrektur.
          await (_db.update(_db.zaehlerstaende)..where((s) => s.id.equals(amEndtag.id)))
              .write(ZaehlerstaendeCompanion(stand: Value(endstand)));
        }
      });

  /// Löscht eine Abrechnung. Hat sie das laufende Abrechnungsjahr bestimmt,
  /// beginnt es wieder mit ihrem Zeitraum.
  Future<void> loescheAbrechnung(int id) => _db.transaction(() async {
        final tabelle = _db.zaehlerabrechnungen;
        final a = await (_db.select(tabelle)..where((a) => a.id.equals(id))).getSingleOrNull();
        if (a == null) return;
        await (_db.delete(tabelle)..where((z) => z.id.equals(id))).go();
        final zaehler =
            await (_db.select(_db.zaehler)..where((z) => z.id.equals(a.zaehlerId))).getSingle();
        if (zaehler.abrechnungsbeginn != plusTage(a.bis, 1)) return;
        await (_db.update(_db.zaehler)..where((z) => z.id.equals(a.zaehlerId))).write(
          ZaehlerCompanion(
            abrechnungsbeginn: Value(a.von),
            standBeiBeginn: Value(a.anfangsstand),
          ),
        );
      });
}
