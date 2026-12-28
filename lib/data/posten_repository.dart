import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/datenpruefung/datenpruefung.dart' show Prueftabelle;
import '../domain/posten/betragsaenderung.dart';
import '../domain/posten/zusammenfuehren.dart';
import '../domain/verlauf/verlauf.dart';
import 'db/datenbank.dart';

/// Einnahme oder Ausgabe – beide sind wiederkehrende Posten und unterscheiden
/// sich nur in der Tabelle und der Kostenart.
enum Postenart { einnahme, ausgabe }

/// Kostenart der festen Ausgaben; nur sie gleicht der Abgleich mit dem
/// Haushaltsbuch ab (Groß- und Kleinschreibung zählt).
const kostenartFix = 'Fix';

/// Ein wiederkehrender Posten (Zeile aus tblEinnahmen oder tblAusgaben).
class Posten {
  const Posten({
    this.id,
    required this.art,
    required this.bezeichnung,
    required this.kategorie,
    this.kostenart,
    required this.betrag,
    required this.intervall,
    this.beginn,
    this.ende,
    this.notiz = '',
    this.zielkontoId,
  });

  /// `null`, solange der Posten noch nicht gespeichert ist.
  final int? id;
  final Postenart art;
  final String bezeichnung;
  final String kategorie;

  /// „Fix“ oder „Variabel“; nur bei Ausgaben.
  final String? kostenart;
  final double betrag;
  final String intervall;
  final DateTime? beginn;
  final DateTime? ende;
  final String notiz;

  /// Nur bei Ausgaben: das eigene Konto, auf dem das Geld liegen bleibt (etwa
  /// eine Sparrate aufs Tagesgeld), sonst `null`. Es gilt für den ganzen
  /// Betragsverlauf. Einnahmen haben nie eines.
  final int? zielkontoId;
}

/// Lesen und Ändern der wiederkehrenden Einnahmen und Ausgaben.
class PostenRepository {
  PostenRepository(this._db);

  final AppDatenbank _db;

  /// Vorgabe für [Ausgaben.art], wenn ein Posten keine Kostenart trägt.
  static const _kostenartVorgabe = kostenartFix;

  /// Die Betragsänderungen je Posten-id, je Posten die früheste zuerst.
  /// Posten ohne Betragsänderungen fehlen in der Map.
  Stream<Map<int, List<Stand<double>>>> beobachteStaende(Postenart art) {
    Map<int, List<Stand<double>>> gruppiert(Iterable<(int, DateTime, double)> zeilen) {
      final staende = <int, List<Stand<double>>>{};
      for (final (id, gueltigAb, betrag) in zeilen) {
        (staende[id] ??= []).add(Stand(gueltigAb: gueltigAb, wert: betrag));
      }
      return staende;
    }

    return switch (art) {
      Postenart.einnahme => (_db.select(_db.einnahmenstaende)
            ..orderBy([
              (s) => OrderingTerm(expression: s.einnahmeId),
              (s) => OrderingTerm(expression: s.gueltigAb),
            ]))
          .watch()
          .map((zeilen) =>
              gruppiert([for (final z in zeilen) (z.einnahmeId, z.gueltigAb, z.betrag)])),
      Postenart.ausgabe => (_db.select(_db.ausgabenstaende)
            ..orderBy([
              (s) => OrderingTerm(expression: s.ausgabeId),
              (s) => OrderingTerm(expression: s.gueltigAb),
            ]))
          .watch()
          .map((zeilen) =>
              gruppiert([for (final z in zeilen) (z.ausgabeId, z.gueltigAb, z.betrag)])),
    };
  }

  Stream<List<Posten>> beobachte(Postenart art) => switch (art) {
        Postenart.einnahme => (_db.select(_db.einnahmen)
              ..orderBy([(e) => OrderingTerm(expression: e.bezeichnung.lower())]))
            .watch()
            .map((zeilen) => [
                  for (final z in zeilen)
                    Posten(
                      id: z.id,
                      art: Postenart.einnahme,
                      bezeichnung: z.bezeichnung,
                      kategorie: z.kategorie,
                      betrag: z.betrag,
                      intervall: z.intervall,
                      beginn: z.beginn,
                      ende: z.ende,
                      notiz: z.notiz,
                    ),
                ]),
        Postenart.ausgabe => (_db.select(_db.ausgaben)
              ..orderBy([(a) => OrderingTerm(expression: a.bezeichnung.lower())]))
            .watch()
            .map((zeilen) => [
                  for (final z in zeilen)
                    Posten(
                      id: z.id,
                      art: Postenart.ausgabe,
                      bezeichnung: z.bezeichnung,
                      kategorie: z.kategorie,
                      kostenart: z.art,
                      betrag: z.betrag,
                      intervall: z.intervall,
                      beginn: z.beginn,
                      ende: z.ende,
                      notiz: z.notiz,
                      zielkontoId: z.zielkontoId,
                    ),
                ]),
      };

  /// Legt den Posten an (ohne [Posten.id]) oder ändert den vorhandenen.
  ///
  /// Das Zielkonto einer Ausgabe schreibt es nur mit [mitZielkonto] – dann
  /// genau den Wert aus [Posten.zielkontoId], auch `null` zum Entfernen.
  /// Sonst bleibt die Spalte, wie sie ist (beim Anlegen leer): So verliert
  /// kein Aufrufer, der das Zielkonto nicht kennt, ein gespeichertes still.
  /// Bei Einnahmen schreibt es nie eines.
  Future<void> speichern(Posten p, {bool mitZielkonto = false}) async {
    final id = p.id;
    switch (p.art) {
      case Postenart.einnahme:
        final daten = EinnahmenCompanion(
          bezeichnung: Value(p.bezeichnung),
          kategorie: Value(p.kategorie),
          betrag: Value(p.betrag),
          intervall: Value(p.intervall),
          beginn: Value(p.beginn),
          ende: Value(p.ende),
          notiz: Value(p.notiz),
        );
        if (id == null) {
          await _db.into(_db.einnahmen).insert(daten);
        } else {
          await (_db.update(_db.einnahmen)..where((e) => e.id.equals(id))).write(daten);
        }
      case Postenart.ausgabe:
        final daten = AusgabenCompanion(
          bezeichnung: Value(p.bezeichnung),
          kategorie: Value(p.kategorie),
          art: Value(p.kostenart ?? _kostenartVorgabe),
          betrag: Value(p.betrag),
          intervall: Value(p.intervall),
          beginn: Value(p.beginn),
          ende: Value(p.ende),
          notiz: Value(p.notiz),
          zielkontoId: mitZielkonto ? Value(p.zielkontoId) : const Value.absent(),
        );
        if (id == null) {
          await _db.into(_db.ausgaben).insert(daten);
        } else {
          await (_db.update(_db.ausgaben)..where((a) => a.id.equals(id))).write(daten);
        }
    }
  }

  /// Speichert für den Posten [postenId] eine Betragsänderung: [betrag] gilt
  /// ab dem Monatsersten von [gueltigAb]. Eine Änderung, die schon in diesem
  /// Monat liegt, wird ersetzt; mit [bisherAb] wird die Änderung an diesem
  /// Tag verschoben. Beginn und Ende prüft das nicht – eine Änderung außerhalb
  /// der Laufzeit bleibt gespeichert und zählt nur nicht. Gibt es den Posten
  /// nicht (mehr), wirft es einen [StateError] und schreibt nichts, damit keine
  /// Änderung ohne Posten zurückbleibt.
  Future<void> standSpeichern(
    Postenart art,
    int postenId, {
    required DateTime gueltigAb,
    required double betrag,
    DateTime? bisherAb,
  }) {
    final ab = aenderungstag(gueltigAb);
    // Die Tage stehen als JJJJ-MM-TT in der Datenbank; als Text verglichen
    // liegt so jeder Tag des Monats zwischen dem ersten und dem letzten.
    const tage = DatumConverter();
    final von = tage.toSql(ab);
    final bis = tage.toSql(eomonth(ab));
    return _db.transaction(() async {
      switch (art) {
        case Postenart.einnahme:
          final zeile = _db.select(_db.einnahmen)..where((e) => e.id.equals(postenId));
          if (await zeile.getSingleOrNull() == null) {
            throw StateError('Die Einnahme $postenId gibt es nicht.');
          }
          final staende = _db.einnahmenstaende;
          if (bisherAb != null) {
            await (_db.delete(staende)
                  ..where((s) => s.einnahmeId.equals(postenId))
                  ..where((s) => s.gueltigAb.equalsValue(nurDatum(bisherAb))))
                .go();
          }
          await (_db.delete(staende)
                ..where((s) => s.einnahmeId.equals(postenId))
                ..where((s) => s.gueltigAb.isBetweenValues(von, bis)))
              .go();
          await _db.into(staende).insert(EinnahmenstaendeCompanion.insert(
                einnahmeId: postenId,
                gueltigAb: ab,
                betrag: betrag,
              ));
        case Postenart.ausgabe:
          final zeile = _db.select(_db.ausgaben)..where((a) => a.id.equals(postenId));
          if (await zeile.getSingleOrNull() == null) {
            throw StateError('Die Ausgabe $postenId gibt es nicht.');
          }
          final staende = _db.ausgabenstaende;
          if (bisherAb != null) {
            await (_db.delete(staende)
                  ..where((s) => s.ausgabeId.equals(postenId))
                  ..where((s) => s.gueltigAb.equalsValue(nurDatum(bisherAb))))
                .go();
          }
          await (_db.delete(staende)
                ..where((s) => s.ausgabeId.equals(postenId))
                ..where((s) => s.gueltigAb.isBetweenValues(von, bis)))
              .go();
          await _db.into(staende).insert(AusgabenstaendeCompanion.insert(
                ausgabeId: postenId,
                gueltigAb: ab,
                betrag: betrag,
              ));
      }
    });
  }

  /// Löscht die Betragsänderung des Postens [postenId] am Tag [gueltigAb];
  /// gibt es dort keine, geschieht nichts.
  Future<void> standLoeschen(Postenart art, int postenId, DateTime gueltigAb) async {
    final tag = nurDatum(gueltigAb);
    switch (art) {
      case Postenart.einnahme:
        await (_db.delete(_db.einnahmenstaende)
              ..where((s) => s.einnahmeId.equals(postenId))
              ..where((s) => s.gueltigAb.equalsValue(tag)))
            .go();
      case Postenart.ausgabe:
        await (_db.delete(_db.ausgabenstaende)
              ..where((s) => s.ausgabeId.equals(postenId))
              ..where((s) => s.gueltigAb.equalsValue(tag)))
            .go();
    }
  }

  /// Gibt dem gespeicherten Posten ab dem Monat von [ab] einen neuen Betrag:
  /// Er bekommt dort eine Betragsänderung, die Zeile des Postens selbst bleibt,
  /// wie sie ist. Ein Posten ohne id wirft einen [ArgumentError].
  Future<void> betragAendern(
    Posten bisher, {
    required double betrag,
    required DateTime ab,
  }) async {
    final id = bisher.id;
    if (id == null) {
      throw ArgumentError.value(bisher.bezeichnung, 'bisher', 'Der Posten hat noch keine id.');
    }
    await standSpeichern(bisher.art, id, gueltigAb: ab, betrag: betrag);
  }

  /// Wie viele Vorauszahlungen (Ausgabe) oder bewilligte Leistungen (Einnahme)
  /// auf den Posten [id] verweisen.
  Future<int> anzahlVerweise(Postenart art, int id) async {
    final anzahl = countAll();
    final abfrage = switch (art) {
      Postenart.einnahme => _db.selectOnly(_db.bewilligungen)
        ..where(_db.bewilligungen.einnahmeId.equals(id)),
      Postenart.ausgabe => _db.selectOnly(_db.steuervorauszahlungen)
        ..where(_db.steuervorauszahlungen.ausgabeId.equals(id)),
    }
      ..addColumns([anzahl]);
    return (await abfrage.getSingle()).read(anzahl)!;
  }

  /// Löscht den Posten samt seinen Betragsänderungen – in einem Zug. Was auf
  /// ihn verweist, bleibt und verliert nur den Verweis: Vorauszahlungen und
  /// Wohnungen stehen danach ohne Ausgabe da, bewilligte Leistungen und Renten
  /// ohne Einnahme, Zähler ohne die eine oder die andere.
  Future<void> loeschen(Posten p) async {
    final id = p.id;
    if (id == null) return;
    await _db.transaction(() async {
      switch (p.art) {
        case Postenart.einnahme:
          await _einnahmeverweise(von: id, nach: null);
          await (_db.delete(_db.einnahmenstaende)..where((s) => s.einnahmeId.equals(id))).go();
          await (_db.delete(_db.einnahmen)..where((e) => e.id.equals(id))).go();
        case Postenart.ausgabe:
          await _ausgabenverweise(von: id, nach: null);
          await (_db.delete(_db.ausgabenstaende)..where((s) => s.ausgabeId.equals(id))).go();
          await (_db.delete(_db.ausgaben)..where((a) => a.id.equals(id))).go();
      }
    });
  }

  /// Führt die früher geteilten Einträge [ids] – in Kettenreihenfolge, wie
  /// „Daten prüfen“ sie meldet – zu einem Eintrag mit Betragsverlauf zusammen
  /// und gibt zurück, wie viele Zeilen dabei wegfallen.
  ///
  /// Das erste Glied bleibt mit allem, was es trägt, bekommt das Ende des
  /// letzten und die Notizen aller Glieder. Jedes weitere Glied wird zu einer
  /// Betragsänderung ab seinem Beginn – auch bei gleichem Betrag, damit die
  /// Rechnung genau dieselbe bleibt –, seine eigenen Betragsänderungen hängen
  /// am ersten. Dorthin zeigt danach auch alles, was auf ein weiteres Glied
  /// verwies: Vorauszahlungen, Wohnungen und Zähler bei Ausgaben, bewilligte
  /// Leistungen, Renten und Zähler bei Einnahmen. Sind die Einträge keine
  /// zusammenführbare Kette mehr, wirft es [PostenketteGeaendert] und ändert
  /// nichts.
  ///
  /// Eine Kette bilden nur Ausgaben mit demselben Zielkonto (oder alle ohne):
  /// Das Zielkonto gilt für den ganzen Verlauf, also bleibt es nach dem
  /// Zusammenführen eindeutig dasjenige aller Glieder. Die Wohnung dagegen
  /// trennt keine Kette: Es gilt die des ersten Glieds, das eine nennt.
  Future<int> zusammenfuehren(Postenart art, List<int> ids) => _db.transaction(() async {
        final (posten, staende) = await _postenMitStaenden(art);
        final jeZielkonto = <int?, List<Posten>>{};
        for (final p in posten) {
          (jeZielkonto[p.zielkontoId] ??= []).add(p);
        }
        final ketten = [
          for (final gruppe in jeZielkonto.values)
            ...zusammenfuehrbareKetten([
              for (final p in gruppe) _pruefposten(p, staende[p.id] ?? const []),
            ]),
        ];
        bool gleich(List<Pruefposten> kette) =>
            kette.length == ids.length &&
            [for (final (i, g) in kette.indexed) g.id == ids[i]].every((ja) => ja);
        if (!ketten.any(gleich)) throw const PostenketteGeaendert();

        final glieder = [for (final id in ids) posten.firstWhere((p) => p.id == id)];
        final erstesId = ids.first;
        final notizen = <String>[];
        for (final g in glieder) {
          final notiz = g.notiz.trim();
          if (notiz.isNotEmpty && !notizen.contains(notiz)) notizen.add(notiz);
        }
        final ende = Value(glieder.last.ende);
        final notiz = Value(notizen.join(' · '));
        var geloescht = 0;
        switch (art) {
          case Postenart.einnahme:
            await (_db.update(_db.einnahmen)..where((e) => e.id.equals(erstesId)))
                .write(EinnahmenCompanion(ende: ende, notiz: notiz));
            for (final g in glieder.skip(1)) {
              await (_db.update(_db.einnahmenstaende)..where((s) => s.einnahmeId.equals(g.id!)))
                  .write(EinnahmenstaendeCompanion(einnahmeId: Value(erstesId)));
              await _db.into(_db.einnahmenstaende).insert(EinnahmenstaendeCompanion.insert(
                    einnahmeId: erstesId,
                    gueltigAb: nurDatum(g.beginn!),
                    betrag: g.betrag,
                  ));
              await _einnahmeverweise(von: g.id!, nach: erstesId);
              geloescht +=
                  await (_db.delete(_db.einnahmen)..where((e) => e.id.equals(g.id!))).go();
            }
          case Postenart.ausgabe:
            await (_db.update(_db.ausgaben)..where((a) => a.id.equals(erstesId)))
                .write(AusgabenCompanion(
              ende: ende,
              notiz: notiz,
              objektId: Value(await _wohnungDerKette(ids)),
            ));
            for (final g in glieder.skip(1)) {
              await (_db.update(_db.ausgabenstaende)..where((s) => s.ausgabeId.equals(g.id!)))
                  .write(AusgabenstaendeCompanion(ausgabeId: Value(erstesId)));
              await _db.into(_db.ausgabenstaende).insert(AusgabenstaendeCompanion.insert(
                    ausgabeId: erstesId,
                    gueltigAb: nurDatum(g.beginn!),
                    betrag: g.betrag,
                  ));
              await _ausgabenverweise(von: g.id!, nach: erstesId);
              geloescht +=
                  await (_db.delete(_db.ausgaben)..where((a) => a.id.equals(g.id!))).go();
            }
        }
        return geloescht;
      });

  // Die drei Hilfen öffnen keinen eigenen Zug; sie laufen in dem der
  // öffentlichen Methode, die sie ruft.

  /// Die Wohnung der ersten Ausgabe aus [ids], die eine nennt, in der
  /// Reihenfolge von [ids]; `null`, wenn keine eine nennt.
  Future<int?> _wohnungDerKette(List<int> ids) async {
    final zeilen = await (_db.select(_db.ausgaben)..where((a) => a.id.isIn(ids))).get();
    final wohnungen = {for (final z in zeilen) z.id: z.objektId};
    return ids.map((id) => wohnungen[id]).nonNulls.firstOrNull;
  }

  /// Setzt jeden Verweis auf die Ausgabe [von] auf [nach]: Vorauszahlungen,
  /// Zähler und Wohnungen.
  Future<void> _ausgabenverweise({required int von, required int? nach}) async {
    await (_db.update(_db.steuervorauszahlungen)..where((r) => r.ausgabeId.equals(von)))
        .write(SteuervorauszahlungenCompanion(ausgabeId: Value(nach)));
    await (_db.update(_db.zaehler)..where((z) => z.ausgabeId.equals(von)))
        .write(ZaehlerCompanion(ausgabeId: Value(nach)));
    await (_db.update(_db.objekte)..where((o) => o.zahlungAusgabeId.equals(von)))
        .write(ObjekteCompanion(zahlungAusgabeId: Value(nach)));
  }

  /// Setzt jeden Verweis auf die Einnahme [von] auf [nach]: bewilligte
  /// Leistungen, Zähler und Renten. Die drei Renten einer Person jede für
  /// sich, denn sie dürfen verschiedene Einnahmen nennen.
  Future<void> _einnahmeverweise({required int von, required int? nach}) async {
    await (_db.update(_db.bewilligungen)..where((b) => b.einnahmeId.equals(von)))
        .write(BewilligungenCompanion(einnahmeId: Value(nach)));
    await (_db.update(_db.zaehler)..where((z) => z.einnahmeId.equals(von)))
        .write(ZaehlerCompanion(einnahmeId: Value(nach)));
    await (_db.update(_db.rentenangaben)..where((r) => r.gesetzlicheEinnahmeId.equals(von)))
        .write(RentenangabenCompanion(gesetzlicheEinnahmeId: Value(nach)));
    await (_db.update(_db.rentenangaben)..where((r) => r.betriebsEinnahmeId.equals(von)))
        .write(RentenangabenCompanion(betriebsEinnahmeId: Value(nach)));
    await (_db.update(_db.rentenangaben)..where((r) => r.privateEinnahmeId.equals(von)))
        .write(RentenangabenCompanion(privateEinnahmeId: Value(nach)));
  }

  /// Alle Posten der [art] nach id samt ihren Betragsänderungen – direkt aus
  /// den Tabellen gelesen, damit es auch in einer Transaktion den Stand darin
  /// sieht.
  Future<(List<Posten>, Map<int, List<Stand<double>>>)> _postenMitStaenden(
    Postenart art,
  ) async {
    final staende = <int, List<Stand<double>>>{};
    void merke(int id, DateTime gueltigAb, double betrag) =>
        (staende[id] ??= []).add(Stand(gueltigAb: gueltigAb, wert: betrag));
    switch (art) {
      case Postenart.einnahme:
        for (final s in await _db.select(_db.einnahmenstaende).get()) {
          merke(s.einnahmeId, s.gueltigAb, s.betrag);
        }
        final zeilen = await (_db.select(_db.einnahmen)
              ..orderBy([(e) => OrderingTerm(expression: e.id)]))
            .get();
        return (
          [
            for (final z in zeilen)
              Posten(
                id: z.id,
                art: art,
                bezeichnung: z.bezeichnung,
                kategorie: z.kategorie,
                betrag: z.betrag,
                intervall: z.intervall,
                beginn: z.beginn,
                ende: z.ende,
                notiz: z.notiz,
              ),
          ],
          staende,
        );
      case Postenart.ausgabe:
        for (final s in await _db.select(_db.ausgabenstaende).get()) {
          merke(s.ausgabeId, s.gueltigAb, s.betrag);
        }
        final zeilen = await (_db.select(_db.ausgaben)
              ..orderBy([(a) => OrderingTerm(expression: a.id)]))
            .get();
        return (
          [
            for (final z in zeilen)
              Posten(
                id: z.id,
                art: art,
                bezeichnung: z.bezeichnung,
                kategorie: z.kategorie,
                kostenart: z.art,
                betrag: z.betrag,
                intervall: z.intervall,
                beginn: z.beginn,
                ende: z.ende,
                notiz: z.notiz,
                zielkontoId: z.zielkontoId,
              ),
          ],
          staende,
        );
    }
  }

  /// Der Posten [p] so, wie „Daten prüfen“ ihn ansieht – dieselbe Rechnung
  /// wie dort, damit beide dieselben Ketten finden.
  static Pruefposten _pruefposten(Posten p, List<Stand<double>> staende) => (
        tabelle: p.art == Postenart.einnahme ? Prueftabelle.einnahmen : Prueftabelle.ausgaben,
        id: p.id!,
        bezeichnung: p.bezeichnung,
        kategorie: p.kategorie,
        kostenart: p.kostenart,
        intervall: p.intervall,
        betrag: p.betrag,
        beginn: p.beginn,
        ende: p.ende,
        staende: staende.length,
        ruhend: Verlauf(ausgangswert: p.betrag, staende: staende)
            .zerlege(beginn: p.beginn, ende: p.ende)
            .ruhend
            .isNotEmpty,
      );
}

/// Die Einträge, die zusammengeführt werden sollten, sind inzwischen keine
/// zusammenführbare Kette mehr – etwa weil einer geändert oder gelöscht wurde.
class PostenketteGeaendert implements Exception {
  const PostenketteGeaendert();

  @override
  String toString() => 'Die Einträge haben sich geändert – es wurde nichts zusammengeführt.';
}
