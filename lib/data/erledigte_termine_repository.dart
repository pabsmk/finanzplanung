import 'package:drift/drift.dart';

import '../core/excel/datum.dart' show nurDatum;
import '../domain/steuer/erklaerung.dart' show erklaerungAusKennung;
import '../domain/steuer/steuerbelege.dart' show Belegperson;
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

  /// Ob [zeile] der frühere Haken einer Steuererklärung ist, der zum Stand ihres
  /// Jahres gehört. Lässt sich das Jahr an der Kennung nicht ablesen, gehört er
  /// zu keiner und ist ein Eintrag wie jeder andere.
  static bool gehoertZurErklaerung(ErledigterTerminZeile zeile) =>
      zeile.art == Terminart.steuererklaerung.name &&
      zeile.anlass.isEmpty &&
      erklaerungAusKennung(zeile.kennung)?.person == Belegperson.gemeinsam;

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
  /// Einen einmaligen Posten hakt man am Posten ab, die Steuererklärung an der
  /// Erklärung und eine Vorauszahlung an der Rate; dafür wirft dies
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
    if (schluessel.art == Terminart.steuererklaerung) throw _anDerErklaerung();
    if (schluessel.art == Terminart.steuervorauszahlung) throw _anDerRate();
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
  /// ihn nicht mehr gibt, und [ArgumentError], wenn der Haken zu einer
  /// Steuererklärung gehört ([gehoertZurErklaerung]).
  Future<void> aendern(int id, {required DateTime erledigtAm, required String notiz}) =>
      _db.transaction(() async {
        final zeile = await _zeile(id);
        if (zeile == null) throw StateError('Den erledigten Termin gibt es nicht mehr.');
        if (gehoertZurErklaerung(zeile)) throw _anDerErklaerung();
        await (_db.update(_db.erledigteTermine)..where((e) => e.id.equals(id)))
            .write(ErledigteTermineCompanion(
          erledigtAm: Value(nurDatum(erledigtAm)),
          notiz: Value(notiz.trim()),
        ));
      });

  /// Nimmt den Haken [id] zurück – auch wenn es seine Quelle nicht mehr gibt –
  /// und gibt die gelöschte Zeile zurück; `null`, wenn es sie nicht gab. Bei
  /// einer Kündigungsfrist nimmt das im selben Zug „Frist geprüft“ am Vertrag
  /// zurück, sofern die Prüfung genau diesem Ende gilt.
  ///
  /// Gehört der Haken zu einer Steuererklärung ([gehoertZurErklaerung]), wirft
  /// dies [ArgumentError], ohne etwas zu schreiben.
  Future<ErledigterTerminZeile?> zuruecknehmen(int id) => _db.transaction(() async {
        final zeile = await _zeile(id);
        if (zeile == null) return null;
        if (gehoertZurErklaerung(zeile)) throw _anDerErklaerung();
        await _zuruecknehmen(zeile);
        return zeile;
      });

  /// Wie [zuruecknehmen], aber über den Schlüssel. Auch ein ungültiger Anlass
  /// wirft [ArgumentError], ebenso jeder Schlüssel einer Steuererklärung oder
  /// einer Vorauszahlung.
  Future<ErledigterTerminZeile?> zuruecknehmenSchluessel(Terminschluessel s) async {
    if (s.art == Terminart.steuererklaerung) throw _anDerErklaerung();
    if (s.art == Terminart.steuervorauszahlung) throw _anDerRate();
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

  Future<ErledigterTerminZeile?> _zeile(int id) =>
      (_db.select(_db.erledigteTermine)..where((e) => e.id.equals(id))).getSingleOrNull();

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

  /// Ob eine Steuererklärung abgegeben ist, sagt allein ihr eigener Stand; ein
  /// Haken daneben widerspräche ihm. Die früheren Haken ändert nur noch das
  /// Repository der Steuererklärungen.
  static ArgumentError _anDerErklaerung() => ArgumentError.value(Terminart.steuererklaerung.name,
      'schluessel', 'Die Steuererklärung hakt man an der Erklärung ab');

  /// Ob eine Vorauszahlung bezahlt ist, sagt allein ihre Rate. Einen Eintrag
  /// dieser Art schreibt die App nie; einer von anderswo lässt sich über seine
  /// Nummer ändern und entfernen.
  static ArgumentError _anDerRate() => ArgumentError.value(Terminart.steuervorauszahlung.name,
      'schluessel', 'Eine Vorauszahlung hakt man an der Rate ab');

  static void _pruefeAnlass(String anlass) {
    if (!anlassGueltig(anlass)) {
      throw ArgumentError.value(anlass, 'anlass', 'kein Tag JJJJ-MM-TT');
    }
  }
}
