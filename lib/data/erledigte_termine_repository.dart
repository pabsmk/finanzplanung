import 'package:drift/drift.dart';

import '../core/excel/datum.dart' show nurDatum;
import '../domain/termine/termine.dart';
import 'db/datenbank.dart';

/// Lesen und Ändern des Verlaufs der erledigten Termine.
///
/// Ein Eintrag bleibt stehen, auch wenn Vertrag, Zähler oder eigener Termin
/// gelöscht werden; einen Fremdschlüssel gibt es nicht, weil die Kennung auf
/// verschiedene Tabellen zeigt. Der Haken an einer Kündigungsfrist und die
/// Prüfung „Frist geprüft“ am Vertrag gehören zusammen: Jede Methode, die
/// beide berührt, ändert sie in einem Zug.
class ErledigteTermineRepository {
  ErledigteTermineRepository(this._db);

  final AppDatenbank _db;

  /// Ob [anlass] als Anlass taugt: leer oder ein Tag `JJJJ-MM-TT`, den es im
  /// Kalender gibt.
  static bool anlassGueltig(String anlass) => anlass.isEmpty || anlassTag(anlass) != null;

  /// Alle erledigten Termine, der zuletzt erledigte zuerst; am selben Tag der
  /// zuletzt angelegte zuerst.
  Stream<List<ErledigterTerminZeile>> beobachte() => (_db.select(_db.erledigteTermine)
        ..orderBy([
          (e) => OrderingTerm(expression: e.erledigtAm, mode: OrderingMode.desc),
          (e) => OrderingTerm(expression: e.id, mode: OrderingMode.desc),
        ]))
      .watch();

  /// Der Eintrag zum Schlüssel [s]; `null`, wenn der Termin nicht abgehakt ist.
  Future<ErledigterTerminZeile?> finde(Terminschluessel s) =>
      (_db.select(_db.erledigteTermine)..where((e) => _zumSchluessel(e, s))).getSingleOrNull();

  /// Hakt den Termin mit dem Schlüssel [schluessel] ab und gibt die Nummer des
  /// Eintrags zurück. Ist er schon abgehakt, ersetzt der neue Haken Datum,
  /// Notiz und die Abschriften; die Nummer bleibt. Ein ungültiger Anlass wirft
  /// [ArgumentError], ohne etwas zu schreiben.
  ///
  /// Eine Kündigungsfrist hakt [fristGeprueftAbhaken] ab: Nur dort wird auch
  /// „Frist geprüft“ am Vertrag gesetzt. Hier bliebe die Warnung am Vertrag
  /// stehen, obwohl der Verlauf den Haken zeigt.
  ///
  /// Einen einmaligen Posten hakt man am Posten ab; dafür wirft dies
  /// [ArgumentError], ohne etwas zu schreiben.
  Future<int> abhaken({
    required Terminschluessel schluessel,
    required DateTime erledigtAm,
    String notiz = '',
    required String bezeichnung,
    required String bereich,
  }) async {
    if (schluessel.art == Terminart.abrechnung) {
      throw ArgumentError.value(
          schluessel.art.name, 'schluessel', 'Einmalige Posten hakt man am Posten ab');
    }
    _pruefeAnlass(schluessel.anlass);
    return _db.transaction(() => _abhaken(
          schluessel,
          erledigtAm: erledigtAm,
          notiz: notiz,
          bezeichnung: bezeichnung,
          bereich: bereich,
        ));
  }

  /// Ändert Datum und Notiz des Eintrags [id]. Wirft [StateError], wenn es
  /// ihn nicht mehr gibt.
  Future<void> aendern(int id, {required DateTime erledigtAm, required String notiz}) async {
    final geaendert = await (_db.update(_db.erledigteTermine)..where((e) => e.id.equals(id)))
        .write(ErledigteTermineCompanion(
      erledigtAm: Value(nurDatum(erledigtAm)),
      notiz: Value(notiz.trim()),
    ));
    if (geaendert == 0) throw StateError('Den erledigten Termin gibt es nicht mehr.');
  }

  /// Nimmt den Haken [id] zurück – auch wenn es seine Quelle nicht mehr gibt –
  /// und gibt die gelöschte Zeile zurück; `null`, wenn es sie nicht gab. Bei
  /// einer Kündigungsfrist nimmt das im selben Zug „Frist geprüft“ am Vertrag
  /// zurück, sofern die Prüfung genau diesem Ende gilt.
  Future<ErledigterTerminZeile?> zuruecknehmen(int id) => _db.transaction(() async {
        final zeile = await (_db.select(_db.erledigteTermine)..where((e) => e.id.equals(id)))
            .getSingleOrNull();
        if (zeile != null) await _zuruecknehmen(zeile);
        return zeile;
      });

  /// Wie [zuruecknehmen], aber über den Schlüssel. Ein ungültiger Anlass wirft
  /// [ArgumentError].
  Future<ErledigterTerminZeile?> zuruecknehmenSchluessel(Terminschluessel s) async {
    _pruefeAnlass(s.anlass);
    return _db.transaction(() async {
      final zeile = await finde(s);
      if (zeile != null) await _zuruecknehmen(zeile);
      return zeile;
    });
  }

  /// Hakt die Kündigungsfrist des Vertrags [vertragId] zum Ende
  /// [kuendbaresEnde] ab und hält am Vertrag „Frist geprüft“ für dieses Ende
  /// fest – beides in einem Zug, mit und ohne Verlängerung. Gibt die Nummer
  /// des Eintrags zurück. Wirft [StateError], wenn es den Vertrag nicht gibt.
  Future<int> fristGeprueftAbhaken({
    required int vertragId,
    required DateTime kuendbaresEnde,
    required DateTime erledigtAm,
    String notiz = '',
    required String bezeichnung,
  }) {
    final ende = nurDatum(kuendbaresEnde);
    return _db.transaction(() async {
      final geaendert = await (_db.update(_db.vertraege)..where((v) => v.id.equals(vertragId)))
          .write(VertraegeCompanion(fristGeprueftBis: Value(ende)));
      if (geaendert == 0) throw StateError('Den Vertrag mit der id $vertragId gibt es nicht.');
      return _abhaken(
        (art: Terminart.kuendigungsfrist, kennung: '$vertragId', anlass: anlassText(ende)),
        erledigtAm: erledigtAm,
        notiz: notiz,
        bezeichnung: bezeichnung,
        bereich: Terminquelle.vertraege.bereich,
      );
    });
  }

  /// Nimmt „Frist geprüft“ am Vertrag [vertragId] zurück und im selben Zug
  /// den Haken an der Kündigungsfrist zu genau diesem Ende, falls es ihn gibt.
  /// Ohne Prüfung geschieht nichts.
  Future<void> pruefungZuruecknehmen(int vertragId) => _db.transaction(() async {
        final vertrag = await (_db.select(_db.vertraege)..where((v) => v.id.equals(vertragId)))
            .getSingleOrNull();
        final bisher = vertrag?.fristGeprueftBis;
        if (bisher == null) return;
        await (_db.update(_db.vertraege)..where((v) => v.id.equals(vertragId)))
            .write(const VertraegeCompanion(fristGeprueftBis: Value(null)));
        await (_db.delete(_db.erledigteTermine)
              ..where((e) => _zumSchluessel(e, (
                    art: Terminart.kuendigungsfrist,
                    kennung: '$vertragId',
                    anlass: anlassText(bisher),
                  ))))
            .go();
      });

  // Die privaten Hilfen öffnen keinen eigenen Zug; sie laufen im Zug der
  // öffentlichen Methode, die sie ruft.

  /// Erst lesen, dann ändern oder anlegen: So behält ein erneuter Haken seine
  /// Nummer. Ein Upsert nähme ohne ausdrückliches Ziel den Primärschlüssel.
  Future<int> _abhaken(
    Terminschluessel s, {
    required DateTime erledigtAm,
    required String notiz,
    required String bezeichnung,
    required String bereich,
  }) async {
    final daten = ErledigteTermineCompanion(
      art: Value(s.art.name),
      kennung: Value(s.kennung),
      anlass: Value(s.anlass),
      erledigtAm: Value(nurDatum(erledigtAm)),
      notiz: Value(notiz.trim()),
      bezeichnung: Value(bezeichnung),
      bereich: Value(bereich),
    );
    final bisher = await finde(s);
    if (bisher == null) return _db.into(_db.erledigteTermine).insert(daten);
    await (_db.update(_db.erledigteTermine)..where((e) => e.id.equals(bisher.id))).write(daten);
    return bisher.id;
  }

  Future<void> _zuruecknehmen(ErledigterTerminZeile zeile) async {
    await (_db.delete(_db.erledigteTermine)..where((e) => e.id.equals(zeile.id))).go();
    // Die Kennung zählt nur in der Schreibweise, die auch der Schlüssel des
    // Vertrags trägt; „01“ oder „+1“ gehören nicht zu Vertrag 1.
    final vertragId = int.tryParse(zeile.kennung);
    final ende = anlassTag(zeile.anlass);
    if (zeile.art != Terminart.kuendigungsfrist.name ||
        vertragId == null ||
        '$vertragId' != zeile.kennung ||
        ende == null) {
      return;
    }
    // Eine Prüfung für ein anderes Ende gehört nicht zu diesem Haken.
    await (_db.update(_db.vertraege)
          ..where((v) => v.id.equals(vertragId) & v.fristGeprueftBis.equalsValue(ende)))
        .write(const VertraegeCompanion(fristGeprueftBis: Value(null)));
  }

  static Expression<bool> _zumSchluessel($ErledigteTermineTable e, Terminschluessel s) =>
      e.art.equals(s.art.name) & e.kennung.equals(s.kennung) & e.anlass.equals(s.anlass);

  static void _pruefeAnlass(String anlass) {
    if (!anlassGueltig(anlass)) {
      throw ArgumentError.value(anlass, 'anlass', 'kein Tag JJJJ-MM-TT');
    }
  }
}
