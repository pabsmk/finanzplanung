import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../core/format.dart';
import '../domain/zaehler/preise.dart';
import '../domain/zaehler/tausch.dart';
import '../domain/zaehler/zaehler.dart' show Rohablesung;
import 'db/datenbank.dart';
import 'wohnungen_repository.dart' show WohnungFehlt, ersteWohnungSichernIn;

/// Ein Zähler mit diesem Namen existiert schon.
class ZaehlernameVergeben implements Exception {
  const ZaehlernameVergeben(this.name, {this.zaehlerId});

  final String name;

  /// Wer den Namen trägt, auch ein abgeschlossener Zähler.
  final int? zaehlerId;

  @override
  String toString() => 'Den Zähler „$name“ gibt es schon.';
}

/// Ein Zähler ohne Wohnung.
class ZaehlerOhneWohnung implements Exception {
  const ZaehlerOhneWohnung();

  @override
  String toString() => 'Die Wohnung fehlt.';
}

/// Den Zähler, um den es geht, hat inzwischen jemand gelöscht.
class ZaehlerFehlt implements Exception {
  const ZaehlerFehlt();

  @override
  String toString() => 'Diesen Zähler gibt es nicht mehr.';
}

/// Der letzte Tag passt nicht zu dem, was schon erfasst ist. [name] ist der
/// Zähler: Mit einer Wohnung lassen sich mehrere zugleich abschließen.
class ZaehlerAbschlussUngueltig implements Exception {
  const ZaehlerAbschlussUngueltig(this.name, this.grund);

  final String name;
  final String grund;

  @override
  String toString() => '$name: $grund';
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
  static const notizAbrechnung = notizJahresabrechnung;

  /// Notiz der Ablesung, die beim Abschließen ohne Schlussabrechnung entsteht.
  static const notizLetzterStand = 'letzter Stand';

  /// Notiz der Ablesung, die mit einer Lieferung entsteht.
  static const notizLieferung = 'nach Lieferung';

  /// Alle Zähler in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<ZaehlerZeile>> beobachteZaehler() =>
      (_db.select(_db.zaehler)..orderBy([(z) => OrderingTerm(expression: z.id)])).watch();

  /// Legt einen Zähler an oder ändert den mit [id] und liefert seine id.
  /// Namen sind eindeutig.
  ///
  /// Ein neuer Zähler braucht eine Wohnung. Gibt es noch gar keine, entsteht
  /// die erste im selben Zug. Beim Ändern darf die Wohnung ungenannt bleiben;
  /// so lässt sich auch ein Zähler speichern, dessen Wohnung es nicht mehr gibt.
  ///
  /// Wirft [ZaehlernameVergeben], [ZaehlerOhneWohnung] oder [WohnungFehlt].
  Future<int> speichereZaehler(ZaehlerCompanion daten, {int? id}) => _db.transaction(() async {
        if (daten.name.present) await _pruefeName(daten.name.value, id);
        var objektId = daten.objektId;
        if (objektId.value case final wohnung? when objektId.present) {
          final vorhanden = await (_db.select(_db.objekte)..where((o) => o.id.equals(wohnung)))
              .getSingleOrNull();
          if (vorhanden == null) throw const WohnungFehlt();
        } else if (id == null) {
          final gibtWohnungen = await (_db.select(_db.objekte)..limit(1)).get();
          if (gibtWohnungen.isNotEmpty) throw const ZaehlerOhneWohnung();
          objektId = Value(await ersteWohnungSichernIn(_db));
        } else if (objektId.present) {
          throw const ZaehlerOhneWohnung();
        }
        if (id == null) {
          return _db.into(_db.zaehler).insert(daten.copyWith(objektId: objektId));
        }
        await _schreibeZaehler(id, daten);
        return id;
      });

  Future<void> _pruefeName(String name, int? id) async {
    final gleichnamig =
        await (_db.select(_db.zaehler)..where((z) => z.name.equals(name))).getSingleOrNull();
    if (gleichnamig != null && gleichnamig.id != id) {
      throw ZaehlernameVergeben(name, zaehlerId: gleichnamig.id);
    }
  }

  Future<ZaehlerZeile?> _zaehlerMit(int id) =>
      (_db.select(_db.zaehler)..where((z) => z.id.equals(id))).getSingleOrNull();

  Future<void> _schreibeZaehler(int id, ZaehlerCompanion daten) =>
      (_db.update(_db.zaehler)..where((z) => z.id.equals(id))).write(daten);

  /// Löscht den Zähler mit allem, was zu ihm gehört. Zähler, die hinter ihm
  /// hängen, bleiben und stehen danach für sich.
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
        await (_db.update(_db.zaehler)..where((z) => z.hauptzaehlerId.equals(id))).write(
          const ZaehlerCompanion(hauptzaehlerId: Value(null), unterzaehlerArt: Value(null)),
        );
        await (_db.delete(_db.zaehler)..where((z) => z.id.equals(id))).go();
      });

  // --- Abschließen --------------------------------------------------------

  /// Schließt den Zähler oder Vorrat mit dem letzten Tag [am] ab und gibt ihm
  /// den Namen [name]. Dass [am] nicht nach heute liegt, prüft der Dialog; nur
  /// er kennt den Stichtag.
  ///
  /// Der letzte [stand] wird zur Ablesung dieses Tages; gibt es dort schon
  /// eine, ändert sich nur ihr Stand. Mit [schlussabrechnung] entsteht zudem
  /// eine Abrechnung vom Abrechnungsbeginn bis zum letzten Tag, noch ohne
  /// Beträge. Dafür braucht es [stand] und einen Beginn mit Stand vor diesem
  /// Tag, sonst folgt ein [ArgumentError].
  ///
  /// Wirft [ZaehlerFehlt], [ZaehlernameVergeben] oder
  /// [ZaehlerAbschlussUngueltig], auch wenn der Zähler schon abgeschlossen ist:
  /// Ein zweiter Aufruf hielte dieselbe Schlussabrechnung noch einmal fest.
  Future<void> schliesseZaehlerAb({
    required int id,
    required DateTime am,
    required String name,
    double? stand,
    ({double? quote})? schlussabrechnung,
  }) =>
      _db.transaction(() async {
        final z = await _zaehlerMit(id);
        if (z == null) throw const ZaehlerFehlt();
        if (z.abgeschlossenAm case final tag?) {
          throw ZaehlerAbschlussUngueltig(z.name, 'Schon abgeschlossen am ${datumText(tag)}');
        }
        await _pruefeName(name, id);
        final letzterTag = nurDatum(am);
        await _pruefeLetztenTag(z, letzterTag);
        await _schreibeZaehler(
          id,
          ZaehlerCompanion(name: Value(name), abgeschlossenAm: Value(letzterTag)),
        );
        if (stand != null) {
          final amSelbenTag = await _standAm(id, letzterTag);
          await _mitBeginn({id}, () async {
            if (amSelbenTag == null) {
              await _db.into(_db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
                    zaehlerId: id,
                    datum: letzterTag,
                    stand: stand,
                    notiz: Value(schlussabrechnung == null ? notizLetzterStand : notizAbrechnung),
                  ));
            } else {
              await (_db.update(_db.zaehlerstaende)..where((s) => s.id.equals(amSelbenTag.id)))
                  .write(ZaehlerstaendeCompanion(stand: Value(stand)));
            }
          });
        }
        if (schlussabrechnung == null) return;
        final beginn = z.abrechnungsbeginn;
        final anfangsstand = z.standBeiBeginn;
        if (stand == null ||
            z.istVorrat ||
            beginn == null ||
            anfangsstand == null ||
            beginn.isAfter(letzterTag)) {
          throw ArgumentError.value(am, 'am', 'keine Schlussabrechnung möglich');
        }
        await _speichereAbrechnung(
          zaehlerId: id,
          von: beginn,
          bis: letzterTag,
          anfangsstand: anfangsstand,
          endstand: stand,
          quote: Value(schlussabrechnung.quote),
        );
      });

  /// Trägt bei allen genannten Zählern, die noch laufen, den letzten Tag [am]
  /// ein, sonst nichts: Namen, Ablesungen und Abrechnungen bleiben. Geschrieben
  /// wird erst, wenn der Tag bei allen geht.
  ///
  /// Ohne eigene Transaktion: Gedacht für das Beenden einer Wohnung, das bei
  /// einem Fehler ganz ausbleibt. Wirft [ZaehlerFehlt] oder für den ersten
  /// Zähler, bei dem der Tag nicht geht, [ZaehlerAbschlussUngueltig].
  Future<void> schliesseZaehlerMitWohnung(Iterable<int> ids, DateTime am) async {
    final letzterTag = nurDatum(am);
    final laufende = <int>[];
    for (final id in ids) {
      final z = await _zaehlerMit(id);
      if (z == null) throw const ZaehlerFehlt();
      if (z.abgeschlossenAm != null) continue;
      await _pruefeLetztenTag(z, letzterTag);
      laufende.add(id);
    }
    for (final id in laufende) {
      await _schreibeZaehler(id, ZaehlerCompanion(abgeschlossenAm: Value(letzterTag)));
    }
  }

  /// Wirft [ZaehlerAbschlussUngueltig], wenn nach [letzterTag] noch etwas
  /// erfasst ist oder das Abrechnungsjahr erst später beginnt. Der Tag vor dem
  /// Beginn geht noch: Dann ist bis dahin schon abgerechnet.
  Future<void> _pruefeLetztenTag(ZaehlerZeile z, DateTime letzterTag) async {
    final ablesung = await (_db.select(_db.zaehlerstaende)
          ..where((s) => s.zaehlerId.equals(z.id))
          ..orderBy([(s) => OrderingTerm(expression: s.datum, mode: OrderingMode.desc)])
          ..limit(1))
        .getSingleOrNull();
    if (ablesung != null && ablesung.datum.isAfter(letzterTag)) {
      throw ZaehlerAbschlussUngueltig(
          z.name, 'Danach gibt es noch eine Ablesung (${datumText(ablesung.datum)})');
    }
    final lieferung = await (_db.select(_db.lieferungen)
          ..where((l) => l.zaehlerId.equals(z.id))
          ..orderBy([(l) => OrderingTerm(expression: l.datum, mode: OrderingMode.desc)])
          ..limit(1))
        .getSingleOrNull();
    if (lieferung != null && lieferung.datum.isAfter(letzterTag)) {
      throw ZaehlerAbschlussUngueltig(
          z.name, 'Danach gibt es noch eine Lieferung (${datumText(lieferung.datum)})');
    }
    final beginn = z.abrechnungsbeginn;
    if (beginn != null && letzterTag.isBefore(plusTage(beginn, -1))) {
      throw ZaehlerAbschlussUngueltig(
          z.name, 'Das Abrechnungsjahr beginnt erst am ${datumText(beginn)}');
    }
  }

  /// Leert den letzten Tag; an einem laufenden Zähler geschieht nichts. Reicht
  /// die späteste Abrechnung in das laufende Jahr, beginnt es am Tag nach ihr:
  /// Solange der Zähler abgeschlossen war, hat sie ihn nicht umgestellt. Ein
  /// Zusatz „ (bis 31.12.2026)“ am Namen fällt weg, wenn der Name frei ist.
  ///
  /// Wirft [ZaehlerFehlt].
  Future<void> oeffneZaehlerWieder(int id) => _db.transaction(() async {
        final z = await _zaehlerMit(id);
        if (z == null) throw const ZaehlerFehlt();
        final letzterTag = z.abgeschlossenAm;
        if (letzterTag == null) return;

        var name = z.name;
        final zusatz = ' (bis ${datumText(letzterTag)})';
        if (name.length > zusatz.length && name.endsWith(zusatz)) {
          final kurz = name.substring(0, name.length - zusatz.length);
          final vergeben = await (_db.select(_db.zaehler)..where((a) => a.name.equals(kurz))).get();
          if (vergeben.isEmpty) name = kurz;
        }

        final letzte = await (_db.select(_db.zaehlerabrechnungen)
              ..where((a) => a.zaehlerId.equals(id))
              ..orderBy([
                (a) => OrderingTerm(expression: a.bis, mode: OrderingMode.desc),
                (a) => OrderingTerm(expression: a.id, mode: OrderingMode.desc),
              ])
              ..limit(1))
            .getSingleOrNull();
        final beginn = z.abrechnungsbeginn;
        final nachholen = letzte != null && (beginn == null || !beginn.isAfter(letzte.bis));
        await _schreibeZaehler(
          id,
          ZaehlerCompanion(
            name: Value(name),
            abgeschlossenAm: const Value(null),
            abrechnungsbeginn: nachholen ? Value(plusTage(letzte.bis, 1)) : const Value.absent(),
            standBeiBeginn: nachholen
                ? Value(_folgestand(z, await _standAm(id, letzte.bis), letzte.endstand))
                : const Value.absent(),
          ),
        );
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
  /// Anfangsstand des neuen Zählers. Wer die [ablesart] nicht nennt, lässt sie
  /// stehen.
  ///
  /// Liegt die Ablesung am Tag vor dem Abrechnungsbeginn, zieht der Stand bei
  /// Beginn mit, wenn er aus ihr stammt (siehe [mitgezogenerBeginn]).
  Future<void> speichereStand({
    required int zaehlerId,
    required DateTime datum,
    required double stand,
    double? neuerStand,
    String notiz = '',
    Value<String?> ablesart = const Value.absent(),
    int? id,
  }) =>
      _db.transaction(() => _speichereStand(
            zaehlerId: zaehlerId,
            datum: datum,
            stand: stand,
            neuerStand: neuerStand,
            notiz: notiz,
            ablesart: ablesart,
            id: id,
          ));

  Future<void> _speichereStand({
    required int zaehlerId,
    required DateTime datum,
    required double stand,
    double? neuerStand,
    required String notiz,
    Value<String?> ablesart = const Value.absent(),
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
      ablesart: ablesart,
    );
    if (id == null) {
      await _mitBeginn({zaehlerId}, () => _db.into(_db.zaehlerstaende).insert(daten));
      return;
    }
    // Die Ablesung kann bisher zu einem anderen Zähler gehört haben.
    final bisher = await _standMit(id);
    await _mitBeginn(
      {zaehlerId, ?bisher?.zaehlerId},
      () => (_db.update(_db.zaehlerstaende)..where((s) => s.id.equals(id))).write(daten),
    );
  }

  Future<ZaehlerstandZeile?> _standMit(int id) =>
      (_db.select(_db.zaehlerstaende)..where((s) => s.id.equals(id))).getSingleOrNull();

  /// Löscht eine Ablesung; der Stand bei Beginn zieht mit wie bei
  /// [speichereStand].
  Future<void> loescheStand(int id) => _db.transaction(() async {
        final bisher = await _standMit(id);
        if (bisher == null) return;
        await _mitBeginn(
          {bisher.zaehlerId},
          () => (_db.delete(_db.zaehlerstaende)..where((s) => s.id.equals(id))).go(),
        );
      });

  /// Führt [schreiben] aus und zieht danach bei [zaehlerIds] den Stand bei
  /// Beginn nach, wenn sich die Ablesung am Tag davor geändert hat. Ein Vorrat
  /// kennt keinen Zählertausch, sein Beginn bleibt. Ohne eigene Transaktion.
  Future<void> _mitBeginn(Set<int> zaehlerIds, Future<void> Function() schreiben) async {
    final vorher = <({ZaehlerZeile zaehler, DateTime vortag, Vortagsablesung? ablesung})>[];
    for (final id in zaehlerIds) {
      final z = await _zaehlerMit(id);
      final beginn = z?.abrechnungsbeginn;
      if (z == null || z.istVorrat || beginn == null || z.standBeiBeginn == null) continue;
      final vortag = plusTage(beginn, -1);
      vorher.add((zaehler: z, vortag: vortag, ablesung: await _vortagsablesung(id, vortag)));
    }
    await schreiben();
    for (final (:zaehler, :vortag, :ablesung) in vorher) {
      final beginn = mitgezogenerBeginn(
        standBeiBeginn: zaehler.standBeiBeginn,
        vorher: ablesung,
        nachher: await _vortagsablesung(zaehler.id, vortag),
        endstand: await _endstandBis(zaehler.id, vortag),
      );
      if (beginn == null) continue;
      await _schreibeZaehler(zaehler.id, ZaehlerCompanion(standBeiBeginn: Value(beginn)));
    }
  }

  /// Die Zeile, wie die Regeln zur Jahresabrechnung sie lesen.
  static Zaehlerablesung alsAblesung(ZaehlerstandZeile s) =>
      (id: s.id, datum: s.datum, stand: s.stand, neuerStand: s.neuerStand, notiz: s.notiz);

  Future<List<ZaehlerstandZeile>> _staendeVon(int zaehlerId) =>
      (_db.select(_db.zaehlerstaende)..where((s) => s.zaehlerId.equals(zaehlerId))).get();

  /// Die Zeile ohne das, was die Regeln zum Beginn nicht brauchen.
  static Rohablesung alsRohablesung(ZaehlerstandZeile s) =>
      (datum: s.datum, stand: s.stand, neuerStand: s.neuerStand);

  /// Die Abrechnung, wie die Regeln zum Beginn sie lesen.
  static Zaehlerabschnitt alsAbschnitt(ZaehlerabrechnungZeile a) =>
      (id: a.id, bis: a.bis, endstand: a.endstand);

  static Vortagsablesung? _alsVortag(ZaehlerstandZeile? s) =>
      s == null ? null : (stand: s.stand, neuerStand: s.neuerStand);

  Future<Vortagsablesung?> _vortagsablesung(int zaehlerId, DateTime tag) async =>
      _alsVortag(await _standAm(zaehlerId, tag));

  /// Womit es nach einer Abrechnung bis [endstand] weitergeht; [amEndtag] ist
  /// die Ablesung ihres letzten Tages. Ein Vorrat kennt keinen Zählertausch.
  static double? _folgestand(ZaehlerZeile z, ZaehlerstandZeile? amEndtag, double endstand) =>
      z.istVorrat ? endstand : wirksamerStand(_alsVortag(amEndtag), endstand);

  /// Endstand der Abrechnung bis zum [tag]; bei mehreren der der jüngsten.
  Future<double?> _endstandBis(int zaehlerId, DateTime tag) async {
    final abrechnung = await (_db.select(_db.zaehlerabrechnungen)
          ..where((a) => a.zaehlerId.equals(zaehlerId) & a.bis.equalsValue(tag))
          ..orderBy([(a) => OrderingTerm(expression: a.id, mode: OrderingMode.desc)])
          ..limit(1))
        .getSingleOrNull();
    return abrechnung?.endstand;
  }

  /// Setzt den Anfangsstand aus [befund] auf den des neuen Zählers. `false`,
  /// ohne etwas zu schreiben, wenn der Befund inzwischen nicht mehr gilt.
  Future<bool> stelleTauschRichtig(Tauschbefund befund) => _db.transaction(() async {
        final id = befund.zaehlerId;
        final z = await _zaehlerMit(id);
        if (z == null) return false;
        final staende =
            await (_db.select(_db.zaehlerstaende)..where((s) => s.zaehlerId.equals(id))).get();
        final abrechnungen =
            await (_db.select(_db.zaehlerabrechnungen)..where((a) => a.zaehlerId.equals(id)))
                .get();
        final befunde = pruefeTausch(
          zaehler: [
            (
              id: z.id,
              istVorrat: z.istVorrat,
              beginn: z.abrechnungsbeginn,
              standBeiBeginn: z.standBeiBeginn,
            ),
          ],
          staende: [
            for (final s in staende)
              (zaehlerId: id, datum: s.datum, stand: s.stand, neuerStand: s.neuerStand),
          ],
          abrechnungen: [
            for (final a in abrechnungen)
              (
                id: a.id,
                zaehlerId: id,
                von: a.von,
                bis: a.bis,
                anfangsstand: a.anfangsstand,
                endstand: a.endstand,
              ),
          ],
        );
        if (!befunde.contains(befund)) return false;
        if (befund.abrechnungId case final abrechnung?) {
          await (_db.update(_db.zaehlerabrechnungen)..where((a) => a.id.equals(abrechnung)))
              .write(ZaehlerabrechnungenCompanion(anfangsstand: Value(befund.richtig)));
        } else {
          await _schreibeZaehler(id, ZaehlerCompanion(standBeiBeginn: Value(befund.richtig)));
        }
        return true;
      });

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
          abschlaegeJahr: Value(stand.abschlaegeJahr),
          mitgeteiltAm: Value(stand.mitgeteiltAm),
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
                zaehlwerk: Value(teil.zaehlwerk),
                ohneAbzugszaehler: Value(teil.ohneAbzugszaehler),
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
        await _speichereStand(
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
  /// das nächste Abrechnungsjahr um: Es beginnt am Tag nach ihr mit ihrem
  /// Endstand – oder, wurde der Zähler an diesem Tag getauscht, mit dem Stand
  /// des neuen (siehe [beginnNachAbrechnung]). Der Endstand wird außerdem als
  /// Ablesung festgehalten; ändert sich das Ende, zieht sie mit um (siehe
  /// [ablesungenNachAbrechnung]).
  ///
  /// [quote] ist der Anteil des Haushalts, mit dem diese Abrechnung für immer
  /// zählt. Wer ihn nicht nennt, lässt ihn stehen; bei einer neuen zählt sie
  /// dann voll. Die Beträge sind immer die vollen.
  Future<void> speichereAbrechnung({
    required int zaehlerId,
    required DateTime von,
    required DateTime bis,
    required double anfangsstand,
    required double endstand,
    double? kosten,
    double? abschlaege,
    String notiz = '',
    Value<double?> quote = const Value.absent(),
    int? id,
  }) =>
      _db.transaction(() => _speichereAbrechnung(
            zaehlerId: zaehlerId,
            von: von,
            bis: bis,
            anfangsstand: anfangsstand,
            endstand: endstand,
            kosten: kosten,
            abschlaege: abschlaege,
            notiz: notiz,
            quote: quote,
            id: id,
          ));

  Future<void> _speichereAbrechnung({
    required int zaehlerId,
    required DateTime von,
    required DateTime bis,
    required double anfangsstand,
    required double endstand,
    double? kosten,
    double? abschlaege,
    String notiz = '',
    required Value<double?> quote,
    int? id,
  }) async {
    final tabelle = _db.zaehlerabrechnungen;
    final alt =
        id == null ? null : await (_db.select(tabelle)..where((a) => a.id.equals(id))).getSingle();
    final daten = ZaehlerabrechnungenCompanion(
      zaehlerId: Value(zaehlerId),
      von: Value(von),
      bis: Value(bis),
      anfangsstand: Value(anfangsstand),
      endstand: Value(endstand),
      kosten: Value(kosten),
      abschlaege: Value(abschlaege),
      notiz: Value(notiz),
      quote: quote,
    );
    final int eigene;
    if (id == null) {
      eigene = await _db.into(tabelle).insert(daten);
    } else {
      eigene = id;
      await (_db.update(tabelle)..where((a) => a.id.equals(id))).write(daten);
    }

    final zaehler =
        await (_db.select(_db.zaehler)..where((z) => z.id.equals(zaehlerId))).getSingle();
    final andere = await (_db.select(tabelle)
          ..where((a) => a.zaehlerId.equals(zaehlerId) & a.id.equals(eigene).not()))
        .get();
    // Vor dem Umstellen gelesen: Ein Tausch am letzten Tag bestimmt den Stand,
    // mit dem das neue Jahr beginnt.
    final staende = await _staendeVon(zaehlerId);
    final jahr = beginnNachAbrechnung(
      bis: bis,
      endstand: endstand,
      bisherBis: alt?.bis,
      abrechnungsbeginn: zaehler.abrechnungsbeginn,
      abgeschlossenAm: zaehler.abgeschlossenAm,
      istVorrat: zaehler.istVorrat,
      andere: andere.map(alsAbschnitt),
      ablesungen: staende.map(alsRohablesung),
    );
    if (jahr != null) {
      await _schreibeZaehler(
        zaehlerId,
        ZaehlerCompanion(
          abrechnungsbeginn: Value(jahr.beginn),
          standBeiBeginn: Value(jahr.stand),
        ),
      );
    }

    final folge = ablesungenNachAbrechnung(
      vorher: staende.map(alsAblesung),
      bis: bis,
      endstand: endstand,
      bisher: alt == null ? null : (bis: alt.bis, endstand: alt.endstand),
      abgeschlossenAm: zaehler.abgeschlossenAm,
      istVorrat: zaehler.istVorrat,
      andereEnden: [for (final a in andere) a.bis],
    );
    final zeilen = _db.zaehlerstaende;
    if (folge.entfaellt case final eigeneAblesung?) {
      if (folge.entsteht) {
        // Dieselbe Zeile: Wer abgelesen hat und was sonst an ihr steht, bleibt.
        await (_db.update(zeilen)..where((s) => s.id.equals(eigeneAblesung)))
            .write(ZaehlerstaendeCompanion(datum: Value(bis), stand: Value(endstand)));
      } else {
        await (_db.delete(zeilen)..where((s) => s.id.equals(eigeneAblesung))).go();
      }
    } else if (folge.entsteht) {
      await _db.into(zeilen).insert(ZaehlerstaendeCompanion.insert(
            zaehlerId: zaehlerId,
            datum: bis,
            stand: endstand,
            notiz: const Value(notizAbrechnung),
          ));
    }
    if (folge.folgt case final eigeneAblesung?) {
      await (_db.update(zeilen)..where((s) => s.id.equals(eigeneAblesung)))
          .write(ZaehlerstaendeCompanion(stand: Value(endstand)));
    }
  }

  /// Löscht eine Abrechnung. Hat sie das laufende Abrechnungsjahr bestimmt,
  /// beginnt es nach der spätesten verbliebenen oder wieder mit ihrem Zeitraum
  /// (siehe [beginnNachLoeschen]).
  Future<void> loescheAbrechnung(int id) => _db.transaction(() async {
        final tabelle = _db.zaehlerabrechnungen;
        final a = await (_db.select(tabelle)..where((a) => a.id.equals(id))).getSingleOrNull();
        if (a == null) return;
        await (_db.delete(tabelle)..where((z) => z.id.equals(id))).go();
        final zaehler =
            await (_db.select(_db.zaehler)..where((z) => z.id.equals(a.zaehlerId))).getSingle();
        final andere =
            await (_db.select(tabelle)..where((z) => z.zaehlerId.equals(a.zaehlerId))).get();
        final staende = await _staendeVon(a.zaehlerId);
        final danach = beginnNachLoeschen(
          von: a.von,
          bis: a.bis,
          anfangsstand: a.anfangsstand,
          abrechnungsbeginn: zaehler.abrechnungsbeginn,
          istVorrat: zaehler.istVorrat,
          andere: andere.map(alsAbschnitt),
          ablesungen: staende.map(alsRohablesung),
        );
        if (danach == null) return;
        await _schreibeZaehler(
          a.zaehlerId,
          ZaehlerCompanion(
            abrechnungsbeginn: Value(danach.beginn),
            standBeiBeginn: Value(danach.stand),
          ),
        );
      });
}
