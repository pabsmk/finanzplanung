import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/posten/betragsaenderung.dart';
import 'belegverweise.dart';
import 'db/datenbank.dart';
import 'konten_repository.dart' show bestandskontoIdLesen;
import 'kredite_repository.dart' show gezahltVonGemeinsam;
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

extension VertragNotiz on VertragZeile {
  /// Die Notiz; eine fehlende gilt als leer, beide werden nie unterschieden.
  String get notizText => notiz ?? '';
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

  /// Alle Beitragsänderungen, nach Vertrag und dann nach dem Tag, ab dem sie
  /// gelten.
  Stream<List<BeitragsaenderungZeile>> beobachteBeitragsaenderungen() =>
      (_db.select(_db.beitragsaenderungen)
            ..orderBy([
              (b) => OrderingTerm(expression: b.vertragId),
              (b) => OrderingTerm(expression: b.gueltigAb),
            ]))
          .watch();

  /// Legt einen Vertrag an oder ändert [bisher].
  ///
  /// Wird ein Vertrag umbenannt, ziehen seine Zahlungen, die Handwahl
  /// offener Importzeilen und die Stichwörter, die sich ihn gemerkt haben, mit
  /// um. Wirft [VertragsnameVergeben], wenn der Name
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
        await (_db.update(_db.stichworte)..where((s) => _gemerktAuf(s, bisher.name)))
            .write(StichworteCompanion(zuordnung: Value(name)));
      }
    });
  }

  /// Speichert eine Beitragsänderung des Vertrags [vertragId], die ab dem
  /// Monatsersten des Monats von [gueltigAb] gilt. Mit [bisherAb] ersetzt sie
  /// die Beitragsänderung an diesem Tag; eine andere im selben Monat ersetzt
  /// sie ebenfalls. Beginn und Ende des Vertrags prüft sie nicht: Eine
  /// Beitragsänderung außerhalb der Laufzeit bleibt gespeichert und zählt nur
  /// nicht. Wirft [StateError], wenn es den Vertrag nicht gibt.
  Future<void> beitragSpeichern(
    int vertragId, {
    required DateTime gueltigAb,
    required double betrag,
    required bool erhoehungDurchAnbieter,
    DateTime? bisherAb,
  }) {
    final ab = aenderungstag(gueltigAb);
    return _db.transaction(() async {
      final vertrag = await (_db.select(_db.vertraege)..where((v) => v.id.equals(vertragId)))
          .getSingleOrNull();
      if (vertrag == null) throw StateError('Den Vertrag mit der id $vertragId gibt es nicht.');

      // Je Vertrag und Tag gibt es höchstens eine Beitragsänderung; ersetzt
      // wird deshalb durch Löschen und Einfügen.
      if (bisherAb != null) await beitragLoeschen(vertragId, bisherAb);
      const tag = DatumConverter();
      await (_db.delete(_db.beitragsaenderungen)
            ..where((b) =>
                b.vertragId.equals(vertragId) &
                b.gueltigAb.isBetweenValues(tag.toSql(ab), tag.toSql(eomonth(ab)))))
          .go();
      await _db.into(_db.beitragsaenderungen).insert(BeitragsaenderungenCompanion.insert(
            vertragId: vertragId,
            gueltigAb: ab,
            betrag: betrag,
            erhoehungDurchAnbieter: Value(erhoehungDurchAnbieter),
          ));
    });
  }

  /// Löscht die Beitragsänderung des Vertrags [vertragId] an genau diesem
  /// Tag, auch wenn er kein Monatserster ist. Gibt es keine, geschieht nichts.
  Future<void> beitragLoeschen(int vertragId, DateTime gueltigAb) =>
      (_db.delete(_db.beitragsaenderungen)
            ..where((b) =>
                b.vertragId.equals(vertragId) & b.gueltigAb.equalsValue(nurDatum(gueltigAb))))
          .go();

  /// Setzt nur das Feld „Frist geprüft“ am Vertrag auf das kündbare Ende
  /// [bis]; `null` leert es. Sonst ändert sie nichts am Vertrag und schreibt
  /// nichts in den Verlauf der erledigten Termine. Die App hakt eine
  /// Kündigungsfrist deshalb über `ErledigteTermineRepository.fristGeprueftAbhaken`
  /// ab und nimmt sie über `pruefungZuruecknehmen` zurück – nur so bleiben
  /// Vertrag und Verlauf gleich.
  Future<void> fristGeprueftSetzen(int vertragId, DateTime? bis) =>
      (_db.update(_db.vertraege)..where((v) => v.id.equals(vertragId)))
          .write(VertraegeCompanion(fristGeprueftBis: Value(bis)));

  /// Löscht den Vertrag samt seinen erfassten Zahlungen und Beitragsänderungen.
  /// Offene Importzeilen, die ihm von Hand zugeordnet waren, stehen danach
  /// wieder auf „nach Vorschlag“; Stichwörter, die sich ihn gemerkt haben,
  /// verlieren ihre Zuordnung. Steuerbelege zu den Zahlungen bleiben und
  /// zählen weiter, nur ihre Verbindung löst sich. Zähler und Wohnungen, die
  /// ihn als ihre Zahlung nennen, stehen danach ohne Vertrag da.
  Future<void> loeschen(VertragZeile vertrag) {
    return _db.transaction(() async {
      // Nur die Nummern: Auch eine Zahlung mit unlesbarem Datum lässt sich löschen.
      final nummer = _db.zahlungen.id;
      final nummern = await (_db.selectOnly(_db.zahlungen)
            ..addColumns([nummer])
            ..where(_zahlungVon(_db.zahlungen, vertrag.name)))
          .map((z) => z.read(nummer)!)
          .get();
      await loeseBelegeIn(_db, zahlungen: nummern);
      await (_db.delete(_db.zahlungen)..where((z) => _zahlungVon(z, vertrag.name))).go();
      await (_db.update(_db.importzeilen)..where((i) => _handwahlAuf(i, vertrag.name)))
          .write(const ImportzeilenCompanion(zahlungsart: Value(''), zuordnung: Value('')));
      await (_db.update(_db.stichworte)..where((s) => _gemerktAuf(s, vertrag.name)))
          .write(const StichworteCompanion(zahlungsart: Value(null), zuordnung: Value(null)));
      await (_db.delete(_db.beitragsaenderungen)..where((b) => b.vertragId.equals(vertrag.id)))
          .go();
      await (_db.update(_db.zaehler)..where((z) => z.vertragId.equals(vertrag.id)))
          .write(const ZaehlerCompanion(vertragId: Value(null)));
      await (_db.update(_db.objekte)..where((o) => o.zahlungVertragId.equals(vertrag.id)))
          .write(const ObjekteCompanion(zahlungVertragId: Value(null)));
      await (_db.delete(_db.vertraege)..where((v) => v.id.equals(vertrag.id))).go();
    });
  }

  /// Erfasst eine Zahlung auf den Vertrag mit dem Namen [vertrag]. Wirft
  /// [ZahlungszielFehlt], wenn es ihn nicht gibt. Die Zahlung steht beim Konto
  /// [kontoId], ohne es beim Konto aus der Umstellung (leer, wenn es keines
  /// gibt). Gezahlt hat sie der Inhaber dieses Kontos, ohne Konto „Gemeinsam“.
  /// Mit [eingang] zählt sie auf dem Konto als Eingang.
  Future<void> zahlungErfassen({
    required String vertrag,
    required DateTime datum,
    required double betrag,
    String notiz = '',
    int? kontoId,
    bool eingang = false,
  }) {
    return _db.transaction(() async {
      await pruefeZahlungsziel(_db, kredit: false, name: vertrag);
      final konto = kontoId ?? await bestandskontoIdLesen(_db);
      final inhaber = konto == null
          ? null
          : (await (_db.select(_db.konten)..where((k) => k.id.equals(konto))).getSingleOrNull())
              ?.inhaber;
      await _db.into(_db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: zahlungsartVertrag,
            zuordnung: vertrag,
            betrag: betrag,
            gezahltVon: Value(inhaber ?? gezahltVonGemeinsam),
            notiz: Value(notiz),
            kontoId: Value(konto),
            zufluss: eingang ? const Value(true) : const Value.absent(),
          ));
    });
  }

  /// Bedingung: Zahlung gehört zum Vertrag mit diesem Namen.
  Expression<bool> _zahlungVon($ZahlungenTable z, String vertragsname) =>
      z.zuordnung.equals(vertragsname) & z.zahlungsart.equals(zahlungsartVertrag);

  /// Bedingung: Die Importzeile ist von Hand diesem Vertrag zugeordnet.
  Expression<bool> _handwahlAuf($ImportzeilenTable i, String vertragsname) =>
      i.zuordnung.equals(vertragsname) & i.zahlungsart.equals(zahlungsartVertrag);

  /// Das Stichwort hat sich den Vertrag [vertragsname] gemerkt.
  Expression<bool> _gemerktAuf($StichworteTable s, String vertragsname) =>
      s.zuordnung.equals(vertragsname) & s.zahlungsart.equals(zahlungsartVertrag);
}
