import 'package:drift/drift.dart';

import '../domain/posten/betragsaenderung.dart';
import 'db/datenbank.dart';

/// Einnahme oder Ausgabe – beide sind wiederkehrende Posten und unterscheiden
/// sich nur in der Tabelle und der Kostenart.
enum Postenart { einnahme, ausgabe }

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
}

/// Lesen und Ändern der wiederkehrenden Einnahmen und Ausgaben.
class PostenRepository {
  PostenRepository(this._db);

  final AppDatenbank _db;

  /// Vorgabe für [Ausgaben.art], wenn ein Posten keine Kostenart trägt.
  static const _kostenartVorgabe = 'Fix';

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
                    ),
                ]),
      };

  /// Legt den Posten an (ohne [Posten.id]) oder ändert den vorhandenen.
  Future<void> speichern(Posten p) async {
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
        );
        if (id == null) {
          await _db.into(_db.ausgaben).insert(daten);
        } else {
          await (_db.update(_db.ausgaben)..where((a) => a.id.equals(id))).write(daten);
        }
    }
  }

  /// Gibt dem gespeicherten Posten ab [ab] einen neuen Betrag: Der bisherige
  /// Eintrag endet am Tag davor, ein neuer mit [betrag] beginnt an [ab] und
  /// übernimmt Bezeichnung, Kategorie, Intervall und ein späteres Ende.
  Future<void> betragAendern(Posten bisher, {required double betrag, required DateTime ab}) {
    final teile = teileZeitraum(ende: bisher.ende, ab: ab);
    Posten mit({int? id, required double betrag, DateTime? beginn, DateTime? ende}) => Posten(
          id: id,
          art: bisher.art,
          bezeichnung: bisher.bezeichnung,
          kategorie: bisher.kategorie,
          kostenart: bisher.kostenart,
          betrag: betrag,
          intervall: bisher.intervall,
          beginn: beginn,
          ende: ende,
          notiz: bisher.notiz,
        );
    return _db.transaction(() async {
      await speichern(
        mit(id: bisher.id, betrag: bisher.betrag, beginn: bisher.beginn, ende: teile.endeBisher),
      );
      await speichern(mit(betrag: betrag, beginn: teile.beginnNeu, ende: teile.endeNeu));
    });
  }

  Future<void> loeschen(Posten p) async {
    final id = p.id;
    if (id == null) return;
    switch (p.art) {
      case Postenart.einnahme:
        await (_db.delete(_db.einnahmen)..where((e) => e.id.equals(id))).go();
      case Postenart.ausgabe:
        await (_db.delete(_db.ausgaben)..where((a) => a.id.equals(id))).go();
    }
  }
}
