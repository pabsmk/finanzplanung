import 'package:drift/drift.dart';

import '../core/excel/datum.dart' show nurDatum;
import '../domain/steuer/erklaerung.dart' show erklaerungAusKennung;
import '../domain/steuer/steuerbelege.dart' show Belegperson;
import '../domain/termine/termine.dart';
import 'db/datenbank.dart';
import 'nebenkosten_repository.dart'
    show
        Einsicht,
        eckdatenSichernIn,
        mitEinsicht,
        notizOderLeer,
        schluesselDerPruefung,
        vorhandeneEckdatenIn;

/// Lesen und Ändern des Verlaufs der erledigten Termine.
///
/// Ein Eintrag bleibt stehen, auch wenn Vertrag, Zähler oder eigener Termin
/// gelöscht werden; einen Fremdschlüssel gibt es nicht, weil die Kennung auf
/// verschiedene Tabellen zeigt. Der Haken an einer Kündigungsfrist und die
/// Prüfung „Frist geprüft“ am Vertrag gehören zusammen: Jede Methode, die
/// beide berührt, ändert sie in einem Zug. Ebenso der Haken an der Prüfung einer
/// Abrechnung der Nebenkosten und ihr Prüfstand.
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
  /// Erklärung, eine Vorauszahlung an der Rate und die Prüfung einer Abrechnung
  /// der Nebenkosten mit [pruefungAbschliessen]; dafür wirft dies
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
    if (schluessel.art
        case Terminart.einwendungsfrist || Terminart.beschlussPruefen) {
      throw ArgumentError.value(schluessel.art.name, 'schluessel',
          'Die Prüfung schließt man an der Abrechnung ab');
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
  /// ihn nicht mehr gibt, und [ArgumentError], wenn der Haken zu einer
  /// Steuererklärung gehört ([gehoertZurErklaerung]). Ist damit die Prüfung einer
  /// Abrechnung abgeschlossen, bekommt sie Datum und Notiz ebenfalls.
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
        final abrechnung = await _abrechnungZu(zeile);
        if (abrechnung?.erledigtAm != null) {
          await _schreibePruefstand(abrechnung!.id, am: erledigtAm, notiz: notiz);
        }
      });

  /// Nimmt den Haken [id] zurück – auch wenn es seine Quelle nicht mehr gibt –
  /// und gibt die gelöschte Zeile zurück; `null`, wenn es sie nicht gab. Bei
  /// einer Kündigungsfrist nimmt das im selben Zug „Frist geprüft“ am Vertrag
  /// zurück, sofern die Prüfung genau diesem Ende gilt; bei einer Abrechnung ist
  /// ihre Prüfung wieder offen.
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

  /// Schließt die Prüfung der Abrechnung [eckdatenId] ab, mit [einsicht] samt
  /// beiden Tagen der Belegeinsicht. Hat sie einen Prüftermin, steht er unter
  /// [bezeichnung] abgehakt im Verlauf, auch wenn die Frist längst vorbei ist;
  /// ohne ihn bleibt [bezeichnung] unbenutzt. Wirft `AbrechnungFehlt`, wenn es die
  /// Abrechnung nicht gibt.
  Future<void> pruefungAbschliessen({
    required int eckdatenId,
    required DateTime am,
    required String bezeichnung,
    String notiz = '',
    Einsicht? einsicht,
  }) =>
      _db.transaction(() async {
        final e = await eckdatenSichernIn(_db, eckdatenId);
        await _schreibePruefstand(eckdatenId, am: am, notiz: notiz, einsicht: einsicht);
        final schluessel = schluesselDerPruefung(e);
        if (schluessel == null) return;
        await _abhaken(
          schluessel,
          erledigtAm: am,
          notiz: notiz,
          bezeichnung: bezeichnung,
          bereich: Terminquelle.nebenkosten.bereich,
        );
      });

  /// Öffnet die Prüfung der Abrechnung [eckdatenId] wieder und nimmt den Haken an
  /// ihrem Prüftermin zurück. Hat die erste Abrechnung bisher nur Kostenarten,
  /// geschieht nichts.
  Future<void> pruefungOeffnen(int eckdatenId) => _db.transaction(() async {
        final e = await vorhandeneEckdatenIn(_db, eckdatenId);
        if (e == null) return;
        await _schreibePruefstand(eckdatenId, am: null, notiz: '');
        final schluessel = schluesselDerPruefung(e);
        if (schluessel == null) return;
        await (_db.delete(_db.erledigteTermine)..where((t) => _zumSchluessel(t, schluessel)))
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

  Future<void> _schreibePruefstand(
    int eckdatenId, {
    required DateTime? am,
    required String notiz,
    Einsicht? einsicht,
  }) =>
      (_db.update(_db.nebenkosteneckdaten)..where((e) => e.id.equals(eckdatenId))).write(
        mitEinsicht(
          NebenkosteneckdatenCompanion(
            erledigtAm: Value(am == null ? null : nurDatum(am)),
            erledigtNotiz: notizOderLeer(notiz),
          ),
          einsicht,
        ),
      );

  /// Die Abrechnung, zu deren heutigem Prüftermin der Haken [zeile] gehört. Lässt
  /// sie sich nicht lesen, hat aber einen Prüfstand, wirft dies den Lesefehler:
  /// Sonst wäre der Haken geändert und die Prüfung bliebe, wie sie war.
  Future<NebenkosteneckdatenZeile?> _abrechnungZu(ErledigterTerminZeile zeile) async {
    final schluessel = schluesselAus(
      art: zeile.art,
      kennung: zeile.kennung,
      anlass: zeile.anlass,
    );
    if (schluessel == null) return null;
    final id = switch ((schluessel.art, int.tryParse(schluessel.kennung))) {
      (Terminart.einwendungsfrist, _) when schluessel.kennung.isEmpty => 1,
      (Terminart.einwendungsfrist || Terminart.beschlussPruefen, final nummer?) => nummer,
      _ => null,
    };
    if (id == null) return null;
    final eckdaten = _db.nebenkosteneckdaten;
    try {
      final e = await (_db.select(eckdaten)..where((e) => e.id.equals(id))).getSingleOrNull();
      // Der Vergleich der Schlüssel verwirft auch „01“ und „1“ an der ersten.
      return e != null && schluesselDerPruefung(e) == schluessel ? e : null;
    } catch (_) {
      final roh = await _db.customSelect(
        'SELECT erledigt_am FROM nebenkosteneckdaten WHERE id = ?',
        variables: [Variable.withInt(id)],
      ).getSingle();
      if (roh.data['erledigt_am'] == null) return null;
      rethrow;
    }
  }

  Future<void> _zuruecknehmen(ErledigterTerminZeile zeile) async {
    final abrechnung = await _abrechnungZu(zeile);
    if (abrechnung != null) await _schreibePruefstand(abrechnung.id, am: null, notiz: '');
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

Expression<bool> _zumSchluessel($ErledigteTermineTable e, Terminschluessel s) =>
    e.art.equals(s.art.name) & e.kennung.equals(s.kennung) & e.anlass.equals(s.anlass);

ErledigteTermineCompanion _mitSchluessel(Terminschluessel s) => ErledigteTermineCompanion(
      art: Value(s.art.name),
      kennung: Value(s.kennung),
      anlass: Value(s.anlass),
    );

/// Gibt dem Haken [alt] den Schlüssel [neu]; ohne [neu] verschwindet er. Steht
/// dort schon einer, weicht dieser, und der eigene behält seine Nummer. Ohne
/// eigene Transaktion.
Future<void> hakenUmhaengenIn(
  AppDatenbank db,
  Terminschluessel alt,
  Terminschluessel? neu,
) async {
  final haken = db.erledigteTermine;
  final eigener = await (db.select(haken)..where((e) => _zumSchluessel(e, alt)))
      .getSingleOrNull();
  if (eigener == null || alt == neu) return;
  await (db.delete(haken)..where((e) => _zumSchluessel(e, neu ?? alt))).go();
  if (neu == null) return;
  await (db.update(haken)..where((e) => e.id.equals(eigener.id))).write(_mitSchluessel(neu));
}

/// Die Haken an einer Einwendungsfrist ohne Kennung, die zu keiner heutigen
/// Abrechnung gehören. Den Schlüssel ohne Kennung trägt sonst nur die erste.
Future<List<ErledigterTerminZeile>> freieHakenOhneKennung(AppDatenbank db) async {
  final haken = await (db.select(db.erledigteTermine)
        ..where((e) => e.art.equals(Terminart.einwendungsfrist.name) & e.kennung.equals('')))
      .get();
  if (haken.isEmpty) return const [];
  final NebenkosteneckdatenZeile? erste;
  try {
    erste = await (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(1)))
        .getSingleOrNull();
  } catch (_) {
    // Jeder kann zu ihr gehören, solange ihr Prüftermin nicht bekannt ist.
    return const [];
  }
  final vergeben = erste == null ? null : schluesselDerPruefung(erste);
  return [
    for (final h in haken)
      if (vergeben == null || !_istHaken(h, vergeben)) h,
  ];
}

bool _istHaken(ErledigterTerminZeile h, Terminschluessel s) =>
    h.art == s.art.name && h.kennung == s.kennung && h.anlass == s.anlass;

/// Gibt einem früheren Haken ohne Kennung am selben Tag den Schlüssel [neu] der
/// Abrechnung [eckdatenId] und sagt, ob es einen gab. Er behält Nummer, Datum und
/// Notiz. Hat die Abrechnung schon einen eigenen, auch an einem anderen Tag, bleibt
/// es bei dem. Ohne eigene Transaktion.
Future<bool> altenHakenUebernehmenIn(
  AppDatenbank db, {
  required int eckdatenId,
  required Terminschluessel neu,
}) async {
  if (eckdatenId == 1 || neu.art != Terminart.einwendungsfrist) return false;
  final eigene = await (db.select(db.erledigteTermine)
        ..where((e) => e.art.equals(neu.art.name) & e.kennung.equals(neu.kennung)))
      .get();
  if (eigene.isNotEmpty) return false;
  final alter =
      (await freieHakenOhneKennung(db)).where((h) => h.anlass == neu.anlass).firstOrNull;
  if (alter == null) return false;
  await (db.update(db.erledigteTermine)..where((e) => e.id.equals(alter.id)))
      .write(_mitSchluessel(neu));
  return true;
}
