import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../domain/konten/konten.dart' show gegenkontoKeines;
import '../domain/kontoimport/kontoimport.dart';
import '../domain/kontoimport/stichwortkaestchen.dart' show Kaestchenangebot;
import '../domain/kontoimport/uebertragswahl.dart' show Aenderungsart, Bewegungsaenderung;
import '../domain/kontoimport/wiedererkennung.dart';
import '../domain/kontoimport/zuordnung_konten.dart' show Knoten, Knotenart;
import 'db/datenbank.dart';
import 'konten_repository.dart';
import 'kredite_repository.dart';
import 'uebertraege_repository.dart';
import 'vertraege_repository.dart';
import 'zahlungsziel.dart';

/// Was aus einer Zeile der Importliste wird: eine Buchung im Haushaltsbuch
/// oder eine Zahlung auf einen Vertrag oder Kredit.
typedef Uebernahme = ({int importId, BuchungenCompanion? buchung, ZahlungenCompanion? zahlung});

/// Eine Zeile der Importliste, die schon erfasst ist und als erledigt gemerkt
/// wird, mit dem Eintrag, der sie erfasst – genau eine der beiden ids ist
/// gesetzt.
typedef Erledigung = ({int importId, int? buchungId, int? zahlungId});

/// Was „Als Stichwort merken“ anlegt: Position 1, ohne die Merkmale „nur der
/// ganze Text“ und „nie als Übertrag“.
typedef GemerktesStichwort = ({
  String stichwort,
  String kategorie,
  String ziel,
  String? zahlungsart,
  String? zuordnung,
  int? gegenkontoId,
});

/// Die angehakten Kästchen einer Wahl, in der Reihenfolge, in der sie
/// geschrieben werden.
typedef Kaestchenwahl = List<Kaestchenangebot>;
const Kaestchenwahl keineKaestchen = [];

/// Ein Schritt aus dem Abschnitt „Übertrag“ des Zeilendialogs oder ein
/// Eintrag des Sammeldialogs. [buchen] sagt je offener Zeile (Schlüssel ist
/// ihre id), was aus ihr wird, wenn eine Änderung sie bucht oder als Zahlung
/// übernimmt; jede andere Änderung braucht dort keinen Eintrag.
typedef Uebertragsschritt = ({
  List<Bewegungsaenderung> aenderungen,
  Map<int, Uebernahme> buchen,
  Kaestchenwahl kaestchen,
});

/// Lesen und Ändern der Stichwörter und der eingelesenen Buchungen des
/// Kontoimports.
class KontoimportRepository {
  KontoimportRepository(this._db);

  final AppDatenbank _db;

  SimpleSelectStatement<$StichworteTable, StichwortZeile> get _stichworte =>
      _db.select(_db.stichworte)
        ..orderBy([
          (s) => OrderingTerm(expression: s.position),
          (s) => OrderingTerm(expression: s.id),
        ]);

  /// Die Stichwörter in der Reihenfolge, in der sie geprüft werden.
  Stream<List<StichwortZeile>> beobachteStichworte() => _stichworte.watch();

  /// Legt ein Stichwort an oder ändert das mit [id]. [position] zählt ab 1;
  /// ohne Angabe kommt ein neues Stichwort ans Ende und ein vorhandenes
  /// bleibt, wo es ist. Die übrigen rücken auf. [zahlungsart] und
  /// [zuordnung] – der gemerkte Vertrag oder Kredit – werden immer beide
  /// geschrieben; ohne Angabe leert eine Änderung sie. Ebenso schreibt es
  /// immer [gegenkontoId], [nurText] und [keinUebertrag]; ein ausgeschaltetes
  /// Merkmal steht als NULL in der Datei. Wer ein Stichwort nur ändert und
  /// diese Werte behalten will, reicht die gespeicherten durch.
  Future<void> stichwortSpeichern({
    int? id,
    required String stichwort,
    required String kategorie,
    required String ziel,
    String? zahlungsart,
    String? zuordnung,
    int? position,
    int? gegenkontoId,
    bool nurText = false,
    bool keinUebertrag = false,
  }) =>
      _db.transaction(() async {
        final reihenfolge = [for (final s in await _stichworte.get()) s.id];
        final int eigene;
        if (id == null) {
          eigene = await _db.into(_db.stichworte).insert(StichworteCompanion.insert(
                position: reihenfolge.length + 1,
                stichwort: stichwort,
                kategorie: kategorie,
                ziel: Value(ziel),
                zahlungsart: Value(zahlungsart),
                zuordnung: Value(zuordnung),
                gegenkontoId: Value(gegenkontoId),
                nurText: Value(nurText ? true : null),
                keinUebertrag: Value(keinUebertrag ? true : null),
              ));
        } else {
          await (_db.update(_db.stichworte)..where((s) => s.id.equals(id))).write(
            StichworteCompanion(
              stichwort: Value(stichwort),
              kategorie: Value(kategorie),
              ziel: Value(ziel),
              zahlungsart: Value(zahlungsart),
              zuordnung: Value(zuordnung),
              gegenkontoId: Value(gegenkontoId),
              nurText: Value(nurText ? true : null),
              keinUebertrag: Value(keinUebertrag ? true : null),
            ),
          );
          eigene = id;
        }
        final bisher = reihenfolge.indexOf(eigene);
        if (bisher >= 0) reihenfolge.removeAt(bisher);
        final stelle = position == null
            ? (bisher >= 0 ? bisher : reihenfolge.length)
            : (position - 1).clamp(0, reihenfolge.length);
        reihenfolge.insert(stelle, eigene);
        await _nummeriere(reihenfolge);
      });

  /// So viele Stichwörter haben sich den Vertrag ([kredit] false) bzw. den
  /// Kredit ([kredit] true) mit dem Namen [name] gemerkt.
  Future<int> stichwoerterAuf({required bool kredit, required String name}) async {
    final anzahl = _db.stichworte.id.count();
    final abfrage = _db.selectOnly(_db.stichworte)
      ..addColumns([anzahl])
      ..where(_db.stichworte.zuordnung.equals(name) &
          _db.stichworte.zahlungsart.equals(kredit ? zahlungsartKreditrate : zahlungsartVertrag));
    return (await abfrage.getSingle()).read(anzahl)!;
  }

  /// Löscht ein Stichwort; die folgenden rücken auf.
  Future<void> stichwortLoeschen(int id) => _db.transaction(() async {
        await (_db.delete(_db.stichworte)..where((s) => s.id.equals(id))).go();
        await _nummeriere([for (final s in await _stichworte.get()) s.id]);
      });

  /// Schreibt die Positionen 1, 2, 3 … in der Reihenfolge der [ids].
  Future<void> _nummeriere(List<int> ids) async {
    for (final (i, id) in ids.indexed) {
      await (_db.update(_db.stichworte)..where((s) => s.id.equals(id)))
          .write(StichworteCompanion(position: Value(i + 1)));
    }
  }

  /// Legt die Stichwörter der Finanzmappe an – für eine leere Liste.
  Future<void> standardlisteAnlegen() => _db.stichwortlisteAnlegen();

  /// Die eingelesenen Buchungen, die älteste zuerst.
  Stream<List<ImportZeile>> beobachteImport() => (_db.select(_db.importzeilen)
        ..orderBy([
          (z) => OrderingTerm(expression: z.buchungstag),
          (z) => OrderingTerm(expression: z.id),
        ]))
      .watch();

  /// Alle Einträge des Importverlaufs, nach id.
  Stream<List<ImportverlaufZeile>> beobachteVerlauf() =>
      (_db.select(_db.importverlauf)..orderBy([(v) => OrderingTerm(expression: v.id)])).watch();

  /// Nimmt eingelesene Buchungen in die Importliste auf – ohne Einlesevorgang
  /// und ohne Konto. Die App liest über [dateiEinlesen] ein.
  @visibleForTesting
  Future<void> einlesen(List<ImportzeilenCompanion> zeilen) =>
      _db.batch((b) => b.insertAll(_db.importzeilen, zeilen));

  /// Speichert einen Einlesevorgang des Kontos [kontoId] samt seinen
  /// [zeilen] in der Importliste und gibt die id des Einlesevorgangs zurück.
  /// Die Werte von [lauf] kommen fertig vom Einlesedialog. Die Einträge aus
  /// [wiederAufgenommen], die für dieses Konto als entfernt gemerkt sind,
  /// werden vergessen – ihr Umsatz steht ja wieder in der Liste. Alles oder
  /// nichts; ohne Zeilen entsteht kein Einlesevorgang.
  Future<int> dateiEinlesen({
    required int kontoId,
    required ImportlaeufeCompanion lauf,
    required List<Umsatz> zeilen,
    required List<int> wiederAufgenommen,
  }) async {
    if (zeilen.isEmpty) {
      throw ArgumentError.value(zeilen, 'zeilen', 'Ohne Umsatz gibt es keinen Einlesevorgang');
    }
    return _db.transaction(() async {
      final laufId =
          await _db.into(_db.importlaeufe).insert(lauf.copyWith(kontoId: Value(kontoId)));
      for (final u in zeilen) {
        await _db.into(_db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: u.buchungstag,
              verwendungszweck: u.text,
              betrag: u.betrag,
              kontoId: Value(kontoId),
              importlaufId: Value(laufId),
            ));
      }
      if (wiederAufgenommen.isNotEmpty) {
        await (_db.delete(_db.importverlauf)
              ..where((v) =>
                  v.id.isIn(wiederAufgenommen) &
                  v.status.equals(verlaufEntfernt) &
                  v.kontoId.equals(kontoId)))
            .go();
      }
      return laufId;
    });
  }

  /// Ändert die von Hand gewählten Angaben einer Zeile der Importliste.
  Future<void> zeileAendern(int id, ImportzeilenCompanion daten) =>
      (_db.update(_db.importzeilen)..where((z) => z.id.equals(id))).write(daten);

  Future<void> zeileLoeschen(int id) =>
      (_db.delete(_db.importzeilen)..where((z) => z.id.equals(id))).go();

  /// Nimmt die Zeile [id] aus der Importliste und merkt sie sich als
  /// entfernt, damit das nächste Einlesen sie überspringt. Wirft
  /// [ImportzeileFehlt], wenn sie nicht mehr in der Liste steht.
  Future<void> zeileEntfernen(int id, {required DateTime verarbeitetAm}) =>
      _db.transaction(() async {
        final zeile = await _zeileLesen(id);
        await _merken(zeile, status: verlaufEntfernt, verarbeitetAm: verarbeitetAm);
        await (_db.delete(_db.importzeilen)..where((z) => z.id.equals(id))).go();
      });

  /// Leert die Importliste, mit [kontoId] nur die Zeilen dieses Kontos –
  /// beim Konto aus der Umstellung auch die ohne Konto. Buchungen und
  /// Zahlungen bleiben unberührt. Gibt die Zahl der gelöschten Zeilen zurück.
  Future<int> listeLeeren({int? kontoId}) async {
    if (kontoId == null) return _db.delete(_db.importzeilen).go();
    final mitLeeren = kontoId == await bestandskontoIdLesen(_db);
    return (_db.delete(_db.importzeilen)
          ..where((z) => mitLeeren
              ? z.kontoId.equals(kontoId) | z.kontoId.isNull()
              : z.kontoId.equals(kontoId)))
        .go();
  }

  /// Schreibt die [zeilen] ins Haushaltsbuch bzw. zu den Zahlungen, nimmt
  /// sie aus der Importliste und merkt sie sich als übernommen – alles oder
  /// nichts. Wirft [ZahlungszielFehlt], wenn es den Vertrag oder Kredit einer
  /// Zahlung nicht gibt, und [ImportzeileFehlt], wenn eine der Zeilen nicht
  /// mehr in der Importliste steht – sie ist dann schon übernommen oder
  /// entfernt.
  Future<void> uebernehmen(List<Uebernahme> zeilen, {required DateTime verarbeitetAm}) =>
      _db.transaction(() async {
        for (final z in zeilen) {
          final zahlung = z.zahlung;
          if (zahlung != null) {
            await pruefeZahlungsziel(
              _db,
              // Wie die Importliste es liest: Was kein Vertrag ist, ist ein Kredit.
              kredit: zahlung.zahlungsart.value != zahlungsartVertrag,
              name: zahlung.zuordnung.value,
            );
          }
          final zeile = await _zeileLesen(z.importId);
          // Vor dem Buchen aus der Liste nehmen: Steht die Zeile nicht mehr
          // darin, buchte ein zweites Übernehmen dieselbe Buchung noch einmal.
          final entfernt =
              await (_db.delete(_db.importzeilen)..where((i) => i.id.equals(z.importId))).go();
          if (entfernt == 0) throw ImportzeileFehlt(z.importId);
          int? buchungId;
          int? zahlungId;
          if (z.buchung != null) buchungId = await _db.into(_db.buchungen).insert(z.buchung!);
          if (zahlung != null) zahlungId = await _db.into(_db.zahlungen).insert(zahlung);
          await _merken(
            zeile,
            status: verlaufUebernommen,
            verarbeitetAm: verarbeitetAm,
            buchungId: buchungId,
            zahlungId: zahlungId,
          );
        }
      });

  /// Wie [uebernehmen]; danach bekommt jede schon gebuchte Buchung aus
  /// [gegenkonten] ihr Gegenkonto – alles oder nichts. Eine Buchung, die es
  /// nicht mehr gibt oder die inzwischen ein Gegenkonto hat, bleibt still
  /// unberührt.
  Future<void> uebernehmenMitGegenkonten(
    List<Uebernahme> zeilen,
    List<Bewegungsaenderung> gegenkonten, {
    required DateTime verarbeitetAm,
  }) =>
      _db.transaction(() async {
        await uebernehmen(zeilen, verarbeitetAm: verarbeitetAm);
        final offen = <Bewegungsaenderung>[];
        for (final a in gegenkonten) {
          if (a.seite.art != Knotenart.buchung) {
            throw ArgumentError.value(a.seite, 'gegenkonten', 'Nur Buchungen bekommen hier ein '
                'Gegenkonto.');
          }
          final buchung = await (_db.select(_db.buchungen)
                ..where((b) => b.id.equals(a.seite.id)))
              .getSingleOrNull();
          if (buchung != null && buchung.gegenkontoId == null) offen.add(a);
        }
        if (offen.isNotEmpty) await UebertraegeRepository(_db).aenderungenSchreiben(offen);
      });

  /// Speichert die von Hand gewählten Angaben der Zeile [id], danach die
  /// angehakten [kaestchen] in ihrer Reihenfolge und zuletzt das [gemerkt]e
  /// Stichwort an Position 1 – alles oder nichts. Legt ein Kästchen schon ein
  /// neues Stichwort mit demselben Text an, entsteht es nur einmal. Wirft
  /// [ImportzeileFehlt], wenn die Zeile nicht mehr in der Importliste steht,
  /// und [ZahlungszielFehlt], wenn es den Vertrag eines Kästchens nicht gibt.
  Future<void> zeileSpeichern(
    int id,
    ImportzeilenCompanion daten, {
    Kaestchenwahl kaestchen = keineKaestchen,
    GemerktesStichwort? gemerkt,
  }) =>
      _db.transaction(() async {
        await _zeileLesen(id);
        await zeileAendern(id, daten);
        await _kaestchenSchreiben(kaestchen);
        if (gemerkt != null && !_alsKaestchenNeu(gemerkt.stichwort, kaestchen)) {
          await stichwortSpeichern(
            stichwort: gemerkt.stichwort,
            kategorie: gemerkt.kategorie,
            ziel: gemerkt.ziel,
            zahlungsart: gemerkt.zahlungsart,
            zuordnung: gemerkt.zuordnung,
            gegenkontoId: gemerkt.gegenkontoId,
            position: 1,
          );
        }
      });

  /// Schreibt einen Schritt aus dem Abschnitt „Übertrag“ oder einen Eintrag
  /// des Sammeldialogs – alles oder nichts: erst alle Änderungen an schon
  /// gebuchten Umsätzen, dann die offenen Zeilen in der Reihenfolge der
  /// Liste, zuletzt die angehakten Kästchen. Vor dem ersten Schreiben prüft
  /// es, dass jede Zeile noch in der Importliste steht ([ImportzeileFehlt])
  /// und jede Buchung und Zahlung noch da ist ([BewegungFehlt]).
  Future<void> uebertragSchreiben(Uebertragsschritt schritt, {required DateTime verarbeitetAm}) =>
      _db.transaction(() async {
        final gebucht = <Bewegungsaenderung>[];
        final offen = <Bewegungsaenderung>[];
        for (final a in schritt.aenderungen) {
          final seite = a.seite;
          switch (seite.art) {
            case Knotenart.zeile:
              final buchen =
                  a.art == Aenderungsart.zeileBuchen || a.art == Aenderungsart.zeileAlsZahlung;
              if (!buchen && a.art != Aenderungsart.zeileKeinUebertrag) {
                throw ArgumentError.value(a.art, 'aenderungen', 'Keine Änderung einer Zeile.');
              }
              if (buchen && !schritt.buchen.containsKey(seite.id)) {
                throw ArgumentError.value(seite.id, 'buchen', 'Es fehlt, was aus der Zeile wird.');
              }
              await _zeileLesen(seite.id);
              offen.add(a);
            case Knotenart.buchung:
              final da = await (_db.select(_db.buchungen)..where((b) => b.id.equals(seite.id)))
                  .getSingleOrNull();
              if (da == null) throw BewegungFehlt(seite);
              gebucht.add(a);
            case Knotenart.zahlung:
              final da = await (_db.select(_db.zahlungen)..where((z) => z.id.equals(seite.id)))
                  .getSingleOrNull();
              if (da == null) throw BewegungFehlt(seite);
              gebucht.add(a);
          }
        }
        if (gebucht.isNotEmpty) await UebertraegeRepository(_db).aenderungenSchreiben(gebucht);
        for (final a in offen) {
          await _zeileAendern(a, schritt.buchen, verarbeitetAm: verarbeitetAm);
        }
        await _kaestchenSchreiben(schritt.kaestchen);
      });

  /// Hängt den Eintrag [eintrag] – eine Buchung oder Zahlung, die der Nutzer
  /// von Hand auf einem anderen Konto eingetragen hat – auf das Konto der
  /// Zeile [importId] um: Er bekommt Konto und Tag der Zeile, sonst nichts.
  /// Die Zeile ist danach mit ihm erledigt. Alles oder nichts; wirft
  /// [ImportzeileFehlt] bzw. [BewegungFehlt], wenn Zeile oder Eintrag fehlen.
  Future<void> gleichenUmsatzUmhaengen({
    required int importId,
    required Knoten eintrag,
    required DateTime verarbeitetAm,
  }) =>
      _db.transaction(() async {
        if (eintrag.art == Knotenart.zeile) {
          throw ArgumentError.value(eintrag, 'eintrag', 'Umgehängt wird nur ein Eintrag.');
        }
        final zeile = await _zeileLesen(importId);
        final konto = zeile.kontoId ?? await bestandskontoIdLesen(_db);
        final int geaendert;
        if (eintrag.art == Knotenart.buchung) {
          geaendert = await (_db.update(_db.buchungen)..where((b) => b.id.equals(eintrag.id)))
              .write(BuchungenCompanion(kontoId: Value(konto), datum: Value(zeile.buchungstag)));
        } else {
          geaendert = await (_db.update(_db.zahlungen)..where((z) => z.id.equals(eintrag.id)))
              .write(ZahlungenCompanion(kontoId: Value(konto), datum: Value(zeile.buchungstag)));
        }
        if (geaendert == 0) throw BewegungFehlt(eintrag);
        await _merken(
          zeile,
          status: verlaufErledigt,
          verarbeitetAm: verarbeitetAm,
          buchungId: eintrag.art == Knotenart.buchung ? eintrag.id : null,
          zahlungId: eintrag.art == Knotenart.zahlung ? eintrag.id : null,
        );
        await (_db.delete(_db.importzeilen)..where((z) => z.id.equals(importId))).go();
      });

  /// Schreibt eine Änderung an einer offenen Zeile: Buchen und als Zahlung
  /// übernehmen wie [uebernehmen] mit dem Eintrag aus [buchen]; „kein
  /// Übertrag“ merkt an der Zeile nur, dass sie kein Gegenkonto hat.
  Future<void> _zeileAendern(
    Bewegungsaenderung a,
    Map<int, Uebernahme> buchen, {
    required DateTime verarbeitetAm,
  }) async {
    final id = a.seite.id;
    switch (a.art) {
      case Aenderungsart.zeileBuchen || Aenderungsart.zeileAlsZahlung:
        await uebernehmen([buchen[id]!], verarbeitetAm: verarbeitetAm);
      case Aenderungsart.zeileKeinUebertrag:
        final geaendert = await (_db.update(_db.importzeilen)..where((z) => z.id.equals(id)))
            .write(const ImportzeilenCompanion(gegenkontoManuell: Value(gegenkontoKeines)));
        if (geaendert == 0) throw ImportzeileFehlt(id);
      case Aenderungsart.nurGegenkonto ||
            Aenderungsart.umstellen ||
            Aenderungsart.zahlungZuUmbuchung:
        throw ArgumentError.value(a.art, 'a', 'Keine Änderung einer Zeile.');
    }
  }

  /// Schreibt die angehakten Kästchen in ihrer Reihenfolge; vor einem
  /// Vertrag prüft es, dass es ihn noch gibt.
  Future<void> _kaestchenSchreiben(Kaestchenwahl kaestchen) async {
    final uebertraege = UebertraegeRepository(_db);
    for (final k in kaestchen) {
      final vertrag = k.vertrag;
      if (vertrag != null) await pruefeZahlungsziel(_db, kredit: false, name: vertrag.vertrag);
      await uebertraege.kaestchenSchreiben(k);
    }
  }

  /// Legt eines der [kaestchen] schon ein neues Stichwort mit dem Text
  /// [stichwort] an (ohne Rücksicht auf Groß- und Kleinschreibung)?
  static bool _alsKaestchenNeu(String stichwort, Kaestchenwahl kaestchen) {
    final text = stichwort.trim().toLowerCase();
    return kaestchen.any((k) {
      final s = k.stichwort;
      return s != null && s.ersetztId == null && k.anzeigetext.trim().toLowerCase() == text;
    });
  }

  /// Nimmt die [zeilen] aus der Importliste und merkt sie sich als erledigt,
  /// jede mit dem Eintrag, der sie schon erfasst – alles oder nichts. Wirft
  /// [ImportzeileFehlt], wenn eine nicht mehr in der Liste steht. Gibt die
  /// Zahl der gemerkten Zeilen zurück.
  Future<int> alsErledigtMerken(List<Erledigung> zeilen, {required DateTime verarbeitetAm}) =>
      _db.transaction(() async {
        for (final e in zeilen) {
          final zeile = await _zeileLesen(e.importId);
          await _merken(
            zeile,
            status: verlaufErledigt,
            verarbeitetAm: verarbeitetAm,
            buchungId: e.buchungId,
            zahlungId: e.zahlungId,
          );
          await (_db.delete(_db.importzeilen)..where((z) => z.id.equals(e.importId))).go();
        }
        return zeilen.length;
      });

  /// Nimmt den Einlesevorgang [laufId] zurück: Seine offenen Zeilen und was
  /// aus ihm als entfernt gemerkt war, verschwinden mit ihm. Übernommenes
  /// und Erledigtes bleibt gemerkt, Buchungen und Zahlungen bleiben. Gibt die
  /// Zahl der gelöschten offenen Zeilen zurück; einen unbekannten
  /// Einlesevorgang lässt sie unberührt.
  Future<int> laufZuruecknehmen(int laufId) => _db.transaction(() async {
        final lauf = await (_db.select(_db.importlaeufe)..where((l) => l.id.equals(laufId)))
            .getSingleOrNull();
        if (lauf == null) return 0;
        final zeilen = await (_db.delete(_db.importzeilen)
              ..where((z) => z.importlaufId.equals(laufId)))
            .go();
        await (_db.delete(_db.importverlauf)
              ..where((v) => v.importlaufId.equals(laufId) & v.status.equals(verlaufEntfernt)))
            .go();
        await (_db.delete(_db.importlaeufe)..where((l) => l.id.equals(laufId))).go();
        return zeilen;
      });

  Future<ImportZeile> _zeileLesen(int id) async {
    final zeile = await (_db.select(_db.importzeilen)..where((z) => z.id.equals(id)))
        .getSingleOrNull();
    if (zeile == null) throw ImportzeileFehlt(id);
    return zeile;
  }

  /// Schreibt einen Eintrag des Importverlaufs mit Konto, Einlesevorgang,
  /// Tag, Text und Betrag der [zeile]. Eine leere Kontospalte heißt „das
  /// Konto aus der Umstellung“; fehlt auch das, gehört die Zeile zu keinem
  /// Konto, und es gibt nichts zu merken.
  Future<void> _merken(
    ImportZeile zeile, {
    required String status,
    required DateTime verarbeitetAm,
    int? buchungId,
    int? zahlungId,
  }) async {
    final konto = zeile.kontoId ?? await bestandskontoIdLesen(_db);
    if (konto == null) return;
    await _db.into(_db.importverlauf).insert(ImportverlaufCompanion.insert(
          kontoId: konto,
          importlaufId: Value(zeile.importlaufId),
          buchungstag: zeile.buchungstag,
          verwendungszweck: zeile.verwendungszweck,
          betrag: zeile.betrag,
          status: status,
          buchungId: Value(buchungId),
          zahlungId: Value(zahlungId),
          verarbeitetAm: verarbeitetAm,
        ));
  }
}

/// Eine Zeile soll übernommen werden, die nicht mehr in der Importliste
/// steht. Übernommen ist dann nichts.
class ImportzeileFehlt implements Exception {
  const ImportzeileFehlt(this.importId);

  final int importId;

  @override
  String toString() => 'Die Buchung steht nicht mehr in der Importliste.';
}

/// Eine Buchung oder Zahlung, die ein Übertrag ändern soll, gibt es nicht
/// mehr. Geändert ist dann nichts.
class BewegungFehlt implements Exception {
  const BewegungFehlt(this.knoten);

  final Knoten knoten;

  @override
  String toString() => 'Ein Umsatz auf dem anderen Konto ist inzwischen geändert oder gelöscht.';
}
