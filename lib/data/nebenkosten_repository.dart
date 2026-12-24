import 'package:drift/drift.dart';

import '../domain/nebenkosten/nebenkosten.dart';
import '../domain/steuer/steuerbelege.dart' show Belegperson;
import 'db/datenbank.dart';
import 'seed/nebenkostenarten.dart';
import 'steuer_repository.dart' show centbetrag;

/// Wert der Spalte `herkunft` in [Steuerbelege] für Belege, die aus der
/// Nebenkostenabrechnung festgehalten sind.
const belegherkunftNebenkosten = 'nebenkosten';

/// Schlüssel der einen Zeile mit den Eckdaten.
const _eckdatenId = 1;

/// Nummer der Abrechnung, solange keine gespeichert ist.
const _ersteAbrechnungNr = 1;

Future<NebenkosteneckdatenZeile?> _eckdaten(AppDatenbank db) =>
    (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(_eckdatenId)))
        .getSingleOrNull();

Future<void> _schreibeEckdaten(AppDatenbank db, NebenkosteneckdatenCompanion daten) async {
  if (await _eckdaten(db) == null) {
    await db
        .into(db.nebenkosteneckdaten)
        .insert(daten.copyWith(id: const Value(_eckdatenId)));
  } else {
    await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(_eckdatenId)))
        .write(daten);
  }
}

/// [daten] mit der Vorauszahlung auf den Cent. Wirft [ArgumentError], wenn ein
/// Betrag oder eine Fläche keine endliche Zahl ist. Der Vergleichswert ist ein
/// Richtwert je m² und bleibt wie die Flächen ungerundet.
NebenkosteneckdatenCompanion _gepruefteEckdaten(NebenkosteneckdatenCompanion daten) {
  for (final (wert, name) in [
    (daten.vergleichswert, 'vergleichswert'),
    (daten.wohnflaeche, 'wohnflaeche'),
    (daten.wohnflaecheHaus, 'wohnflaecheHaus'),
  ]) {
    if (wert.present && !wert.value.isFinite) {
      throw ArgumentError.value(wert.value, name, 'keine endliche Zahl');
    }
  }
  final vorauszahlung = daten.vorauszahlungMonat;
  return vorauszahlung.present
      ? daten.copyWith(
          vorauszahlungMonat: Value(centbetrag(vorauszahlung.value, 'vorauszahlungMonat')),
        )
      : daten;
}

/// Die Beträge auf den Cent, haushaltsnahe Dienstleistungen zuerst; eine Art
/// ohne Betrag über 0 € fehlt.
List<Paragraf35aBetrag> _aufCent(List<Paragraf35aBetrag> betraege) => [
      for (final art in const [Paragraf35a.haushaltsnah, Paragraf35a.handwerker])
        if (centbetrag(
          betraege.where((b) => b.art == art).fold(0, (summe, b) => summe + b.betrag),
          'betraege',
        )
            case final betrag when betrag > 0)
          (art: art, betrag: betrag),
    ];

/// Legt die Belege der laufenden Abrechnung an und merkt sich den Tag; ohne
/// Beträge oder nach dem ersten Mal geschieht nichts. Ergibt die Zahl der
/// Belege. Ohne eigene Transaktion.
Future<int> _halteParagraf35aFestIn(
  AppDatenbank db, {
  required int steuerjahr,
  required List<Paragraf35aBetrag> betraege,
  required DateTime am,
}) async {
  final zeilen = _aufCent(betraege);
  final eckdaten = await _eckdaten(db);
  if (zeilen.isEmpty || eckdaten?.paragraf35aFestgehaltenAm != null) return 0;
  final nr = eckdaten?.abrechnungNr ?? _ersteAbrechnungNr;
  final von = eckdaten?.von;
  final bis = eckdaten?.bis;
  for (final (:art, :betrag) in zeilen) {
    final texte = belegtexte35a(art);
    await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: eckdaten?.erhaltenAm ?? am,
          beschreibung: texte.beschreibung,
          steuerkategorie: texte.kategorie,
          person: Value(Belegperson.gemeinsam.bezeichnung),
          betrag: betrag,
          notiz: Value(belegnotiz35a(von: von, bis: bis)),
          herkunft: const Value(belegherkunftNebenkosten),
          nebenkostenNr: Value(nr),
          zeitraumVon: Value(von),
          zeitraumBis: Value(bis),
          // Immer ausdrücklich: Ein später berichtigtes Datum soll den Betrag
          // nicht in ein anderes Steuerjahr schieben.
          steuerjahr: Value(steuerjahr),
        ));
  }
  await _schreibeEckdaten(
    db,
    NebenkosteneckdatenCompanion(
      abrechnungNr: Value(nr),
      paragraf35aFestgehaltenAm: Value(am),
    ),
  );
  return zeilen.length;
}

/// Hält die Beträge nach § 35a für die Erklärung von [steuerjahr] fest, wenn
/// die Abrechnung in diesem Jahr zugegangen und noch nichts festgehalten ist;
/// sonst geschieht nichts. Darf beliebig oft gerufen werden und ergibt die
/// Zahl der angelegten Belege. Ohne eigene Transaktion – für Vorgänge, die
/// noch mehr schreiben.
Future<int> halteParagraf35aFuerAbgabeIn(
  AppDatenbank db, {
  required int steuerjahr,
  required List<Paragraf35aBetrag> betraege,
  required DateTime am,
}) async {
  if ((await _eckdaten(db))?.erhaltenAm?.year != steuerjahr) return 0;
  return _halteParagraf35aFestIn(db, steuerjahr: steuerjahr, betraege: betraege, am: am);
}

/// Lesen und Ändern der Nebenkostenabrechnung: Eckdaten und Kostenpositionen.
class NebenkostenRepository {
  NebenkostenRepository(this._db);

  final AppDatenbank _db;

  /// Die Eckdaten; `null`, solange noch nichts gespeichert ist.
  Stream<NebenkosteneckdatenZeile?> beobachteEckdaten() =>
      (_db.select(_db.nebenkosteneckdaten)..where((e) => e.id.equals(_eckdatenId)))
          .watchSingleOrNull();

  /// Speichert die Eckdaten; nicht genannte Felder behalten ihren Wert.
  Future<void> speichereEckdaten(NebenkosteneckdatenCompanion daten) =>
      _schreibeEckdaten(_db, daten);

  /// Hält die Beträge nach § 35a der laufenden Abrechnung als Steuerbelege für
  /// [steuerjahr] fest: je Art mit einem Betrag über 0 € einen, datiert auf den
  /// Zugang der Abrechnung, ohne ihn auf [am]. Ergibt die Zahl der Belege; 0,
  /// wenn es keine Beträge gibt oder schon festgehalten ist.
  Future<int> halteParagraf35aFest({
    required int steuerjahr,
    required List<Paragraf35aBetrag> betraege,
    required DateTime am,
  }) =>
      _db.transaction(
        () => _halteParagraf35aFestIn(_db, steuerjahr: steuerjahr, betraege: betraege, am: am),
      );

  /// Löscht die festgehaltenen Belege der laufenden Abrechnung, auch geänderte;
  /// danach gelten wieder die Beträge der Abrechnung selbst. Belege früherer
  /// Abrechnungen bleiben.
  Future<void> loeseParagraf35a() => _db.transaction(() async {
        final nr = (await _eckdaten(_db))?.abrechnungNr ?? _ersteAbrechnungNr;
        await (_db.delete(_db.steuerbelege)
              ..where((b) =>
                  b.herkunft.equals(belegherkunftNebenkosten) & b.nebenkostenNr.equals(nr)))
            .go();
        await (_db.update(_db.nebenkosteneckdaten)..where((e) => e.id.equals(_eckdatenId)))
            .write(const NebenkosteneckdatenCompanion(paragraf35aFestgehaltenAm: Value(null)));
      });

  /// Beginnt eine neue Abrechnung mit [eckdaten]; nicht genannte Felder
  /// behalten ihren Wert. Sie bekommt die nächste Nummer, und nach § 35a ist
  /// für sie nichts festgehalten.
  ///
  /// Mit [vorherFesthalten] hält sie zuerst die Beträge der bisherigen
  /// Abrechnung fest, unter deren Nummer und mit deren Tagen. Mit
  /// [anteileAlsVorjahr] – Nummer der Position und ihr bisheriger eigener
  /// Anteil – wird der Anteil zum Vorjahr und die Kosten des Hauses werden 0;
  /// ein Anteil von 0 heißt „kein Vorjahr“. Ergibt die Zahl der angelegten
  /// Belege.
  ///
  /// Ist ein Betrag oder eine Fläche keine endliche Zahl, gibt es einen
  /// [ArgumentError], und nichts ist geschrieben.
  Future<int> beginneAbrechnung(
    NebenkosteneckdatenCompanion eckdaten, {
    ({int steuerjahr, List<Paragraf35aBetrag> betraege})? vorherFesthalten,
    Map<int, double>? anteileAlsVorjahr,
    required DateTime am,
  }) async {
    final neu = _gepruefteEckdaten(eckdaten);
    final vorjahr = {
      for (final MapEntry(key: id, value: anteil) in (anteileAlsVorjahr ?? const {}).entries)
        id: centbetrag(anteil, 'anteileAlsVorjahr'),
    };
    return _db.transaction(() async {
      final belege = vorherFesthalten == null
          ? 0
          : await _halteParagraf35aFestIn(
              _db,
              steuerjahr: vorherFesthalten.steuerjahr,
              betraege: vorherFesthalten.betraege,
              am: am,
            );
      for (final MapEntry(key: id, value: anteil) in vorjahr.entries) {
        await (_db.update(_db.nebenkostenpositionen)..where((p) => p.id.equals(id))).write(
          NebenkostenpositionenCompanion(
            vorjahrAnteil: Value(anteil == 0 ? null : anteil),
            kostenHaus: const Value(0),
          ),
        );
      }
      final nr = (await _eckdaten(_db))?.abrechnungNr ?? _ersteAbrechnungNr;
      await _schreibeEckdaten(
        _db,
        neu.copyWith(
          abrechnungNr: Value(nr + 1),
          paragraf35aFestgehaltenAm: const Value(null),
        ),
      );
      return belege;
    });
  }

  /// Die festgehaltenen Belege der laufenden Abrechnung, in der Reihenfolge,
  /// in der sie angelegt wurden.
  Stream<List<SteuerbelegZeile>> beobachteFestgehaltene35a() {
    final eckdaten = _db.nebenkosteneckdaten;
    final nr = subqueryExpression<int>(
      _db.selectOnly(eckdaten)
        ..addColumns([eckdaten.abrechnungNr])
        ..where(eckdaten.id.equals(_eckdatenId)),
    );
    return (_db.select(_db.steuerbelege)
          ..where((b) =>
              b.herkunft.equals(belegherkunftNebenkosten) &
              b.nebenkostenNr.equalsExp(coalesce([nr, const Constant(_ersteAbrechnungNr)])))
          ..orderBy([(b) => OrderingTerm(expression: b.id)]))
        .watch();
  }

  /// Alle Kostenpositionen in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<NebenkostenpositionZeile>> beobachtePositionen() =>
      (_db.select(_db.nebenkostenpositionen)..orderBy([(p) => OrderingTerm(expression: p.id)]))
          .watch();

  /// Legt eine Position an oder ändert die mit [id].
  Future<void> speicherePosition(NebenkostenpositionenCompanion daten, {int? id}) async {
    if (id == null) {
      await _db.into(_db.nebenkostenpositionen).insert(daten);
    } else {
      await (_db.update(_db.nebenkostenpositionen)..where((p) => p.id.equals(id))).write(daten);
    }
  }

  Future<void> loeschePosition(int id) =>
      (_db.delete(_db.nebenkostenpositionen)..where((p) => p.id.equals(id))).go();

  /// Legt die üblichen Kostenarten der Betriebskostenabrechnung ohne Beträge
  /// an – als Vorlage zum Ausfüllen.
  Future<void> standardkostenartenAnlegen() => _db.batch((b) {
        b.insertAll(_db.nebenkostenpositionen, [
          for (final art in nebenkostenarten)
            NebenkostenpositionenCompanion.insert(
              kostenart: art.kostenart,
              betrkv: Value(art.betrkv == '–' ? '' : art.betrkv),
              umlagefaehig: Value(art.umlagefaehig),
              schluessel: art.schluessel,
              art35a: Value(art.art35a),
              anteil35a: Value(art.anteil35a),
            ),
        ]);
      });
}
