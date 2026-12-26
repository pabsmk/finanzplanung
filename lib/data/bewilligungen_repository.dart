import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../core/excel/runden.dart';
import '../core/format.dart';
import '../domain/zuschuesse/bewilligung.dart';
import 'db/datenbank.dart';

/// Die Bewilligung, die sich ändern soll, hat inzwischen jemand gelöscht.
class BewilligungFehlt implements Exception {
  const BewilligungFehlt();

  @override
  String toString() => 'Die Bewilligung gibt es nicht mehr.';
}

/// Die Einnahme, die verknüpft werden soll, gibt es nicht.
class EinnahmeFehlt implements Exception {
  const EinnahmeFehlt();

  @override
  String toString() => 'Die gewählte Einnahme gibt es nicht mehr. '
      'Wähle eine andere oder „Keine Einnahme“.';
}

/// Die gespeicherte Zeile gehört zu einer Leistung, die die App nicht kennt;
/// ihr Text bleibt, wie er ist.
class UnbekannteLeistung implements Exception {
  const UnbekannteLeistung();

  @override
  String toString() => 'Diese Leistung kennt die App nicht. '
      'Die Bewilligung lässt sich nur löschen.';
}

/// Die Angaben passen nicht zusammen; [grund] ist der Text am Feld.
class BewilligungUngueltig implements Exception {
  const BewilligungUngueltig(this.grund);

  final String grund;

  @override
  String toString() => grund;
}

/// Eine gespeicherte Zeile in der Form, mit der gerechnet wird.
Bewilligung bewilligungAus(BewilligungZeile zeile) {
  DateTime? tag(DateTime? d) => d == null ? null : nurDatum(d);
  return Bewilligung(
    id: zeile.id,
    artText: zeile.art,
    von: tag(zeile.von),
    bis: tag(zeile.bis),
    betragMonat: zeile.betragMonat,
    beantragtAm: tag(zeile.beantragtAm),
    bescheidVom: tag(zeile.bescheidVom),
    einnahmeId: zeile.einnahmeId,
    notiz: zeile.notiz,
  );
}

/// Lesen und Schreiben der Anträge und Bescheide zu Leistungen. Eine Einnahme
/// wird nur verknüpft, nie angelegt oder geändert.
class BewilligungenRepository {
  BewilligungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle Bewilligungen nach Nummer, auch die unbekannter Leistungen.
  Stream<List<Bewilligung>> beobachte() =>
      (_db.select(_db.bewilligungen)..orderBy([(b) => OrderingTerm(expression: b.id)]))
          .watch()
          .map((zeilen) => [for (final z in zeilen) bewilligungAus(z)]);

  /// Legt eine Bewilligung an oder ändert [id] und gibt ihre Nummer zurück.
  /// Geschrieben wird immer die ganze Zeile: Was `null` ist, ist danach leer.
  ///
  /// Ob es die Einnahme gibt, zählt nur, wenn sie neu gewählt ist. Ein
  /// unveränderter Verweis bleibt, auch wenn die Einnahme inzwischen gelöscht
  /// ist – sonst ließe sich an einer solchen Zeile nichts mehr ändern.
  ///
  /// Wirft [BewilligungFehlt], [UnbekannteLeistung], [EinnahmeFehlt] oder
  /// [BewilligungUngueltig], ohne etwas zu schreiben. Nach langen und
  /// überschneidenden Zeiträumen fragt der Dialog.
  Future<int> speichern({
    int? id,
    required Bewilligungsart art,
    DateTime? von,
    DateTime? bis,
    double? betragMonat,
    DateTime? beantragtAm,
    DateTime? bescheidVom,
    int? einnahmeId,
    String notiz = '',
    required DateTime stichtag,
  }) =>
      _db.transaction(() async {
        BewilligungZeile? bisher;
        if (id != null) {
          bisher = await (_db.select(_db.bewilligungen)..where((b) => b.id.equals(id)))
              .getSingleOrNull();
          if (bisher == null) throw const BewilligungFehlt();
          if (Bewilligungsart.aus(bisher.art) == null) throw const UnbekannteLeistung();
        }
        _pruefe(
          von: von,
          bis: bis,
          betragMonat: betragMonat,
          beantragtAm: beantragtAm,
          bescheidVom: bescheidVom,
          stichtag: stichtag,
        );
        if (einnahmeId != null && einnahmeId != bisher?.einnahmeId) {
          final einnahme = await (_db.select(_db.einnahmen)
                ..where((e) => e.id.equals(einnahmeId)))
              .getSingleOrNull();
          if (einnahme == null) throw const EinnahmeFehlt();
        }

        Value<DateTime?> tag(DateTime? d) => Value(d == null ? null : nurDatum(d));
        final daten = BewilligungenCompanion(
          art: Value(art.text),
          von: tag(von),
          bis: tag(bis),
          betragMonat: Value(betragMonat == null ? null : round(betragMonat, 2)),
          beantragtAm: tag(beantragtAm),
          bescheidVom: tag(bescheidVom),
          einnahmeId: Value(einnahmeId),
          notiz: Value(notiz.trim()),
        );
        if (id == null) return _db.into(_db.bewilligungen).insert(daten);
        await (_db.update(_db.bewilligungen)..where((b) => b.id.equals(id))).write(daten);
        return id;
      });

  /// Löscht die Bewilligung [id], auch die einer unbekannten Leistung; gibt es
  /// sie nicht mehr, geschieht nichts. Die Einnahme bleibt, ebenso ein Haken am
  /// Weiterantrag: Der Verlauf erledigter Termine überdauert seine Quellen.
  Future<void> loeschen(int id) =>
      (_db.delete(_db.bewilligungen)..where((b) => b.id.equals(id))).go();

  static void _pruefe({
    required DateTime? von,
    required DateTime? bis,
    required double? betragMonat,
    required DateTime? beantragtAm,
    required DateTime? bescheidVom,
    required DateTime stichtag,
  }) {
    if ((von == null) != (bis == null)) {
      throw const BewilligungUngueltig('Trag beide Tage ein oder lass beide leer');
    }
    if (von == null && beantragtAm == null && bescheidVom == null) {
      throw const BewilligungUngueltig('Trag Antrag, Bescheid oder Zeitraum ein');
    }
    if (von != null && nurDatum(bis!).isBefore(nurDatum(von))) {
      throw const BewilligungUngueltig('Das Ende liegt vor dem Beginn');
    }
    for (final tag in [beantragtAm, bescheidVom]) {
      if (tag != null && nurDatum(tag).isAfter(nurDatum(stichtag))) {
        throw const BewilligungUngueltig('Das Datum liegt in der Zukunft');
      }
    }
    if (betragMonat == null) return;
    if (betragMonat < 0) {
      throw const BewilligungUngueltig('Der Betrag darf nicht negativ sein');
    }
    if (!betragMonat.isFinite || zahlZuGross(zahlText(betragMonat))) {
      throw const BewilligungUngueltig(zahlZuGrossText);
    }
  }
}
