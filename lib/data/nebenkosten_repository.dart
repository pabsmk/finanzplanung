import 'dart:math' show max;

import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../core/excel/runden.dart';
import '../domain/nebenkosten/kostenkatalog.dart';
import '../domain/nebenkosten/nebenkosten.dart';
import '../domain/nebenkosten/nebenkostenfristen.dart' show prueftermin;
import '../domain/nebenkosten/nebenkostensummen.dart';
import '../domain/nebenkosten/nebenkostentexte.dart' show abrechnungstitel;
import '../domain/nebenkosten/wohnung.dart';
import '../domain/nebenkosten/zeitanteil.dart';
import '../domain/steuer/steuerbelege.dart' show Belegperson;
import '../domain/termine/termine.dart'
    show Terminart, Terminschluessel, anlassText, terminschluessel;
import 'db/datenbank.dart';
import 'erledigte_termine_repository.dart';
import 'seed/nebenkostenarten.dart';
import 'steuer_repository.dart' show centbetrag;
import 'wohnungen_repository.dart'
    show WohnungFehlt, WohnungUngueltig, ersteWohnungSichernIn, wohnungAus;

/// Die Abrechnung, um die es geht, hat inzwischen jemand gelöscht.
class AbrechnungFehlt implements Exception {
  const AbrechnungFehlt();

  @override
  String toString() => 'Diese Abrechnung gibt es nicht mehr.';
}

/// Die gefundenen Steuerbelege gehören inzwischen zu einer Abrechnung, oder es gibt
/// sie nicht mehr.
class NummerVergeben implements Exception {
  const NummerVergeben();

  @override
  String toString() => 'Die Steuerbelege gehören inzwischen zu einer anderen Abrechnung.';
}

/// Es berichtigt immer nur die letzte Fassung.
class SchonBerichtigt implements Exception {
  const SchonBerichtigt();

  @override
  String toString() => 'Zu dieser Abrechnung gibt es schon eine Berichtigung.';
}

/// Eine andere Fassung derselben Abrechnung ist schon festgehalten; mit einer
/// zweiten zählten ihre Beträge nach § 35a doppelt.
class AndereFassungFestgehalten implements Exception {
  const AndereFassungFestgehalten();

  @override
  String toString() => 'Eine andere Fassung dieser Abrechnung ist inzwischen festgehalten.';
}

/// Eine Abrechnung, wie sie in der Datenbank steht: lesbar oder mit dem Grund.
sealed class Eckdatenzeile {
  const Eckdatenzeile(this.id);

  final int id;
}

final class LesbareEckdaten extends Eckdatenzeile {
  LesbareEckdaten(this.zeile) : super(zeile.id);

  final NebenkosteneckdatenZeile zeile;
}

/// Die einzelnen Werte sind, was sich trotz des Fehlers lesen ließ.
final class UnlesbareEckdaten extends Eckdatenzeile {
  const UnlesbareEckdaten(
    super.id,
    this.fehler, {
    this.wohnungId,
    this.abrechnungNr,
    this.berichtigtId,
    this.nummerLesbar = true,
  });

  final Object fehler;
  final int? wohnungId;
  final int? abrechnungNr;
  final int? berichtigtId;

  /// Ob [abrechnungNr] so in der Zeile steht. Sonst ist nicht bekannt, welche
  /// Steuerbelege zu der Abrechnung gehören.
  final bool nummerLesbar;
}

enum Kostenartenwahl { vonDerLetzten, uebliche, keine }

/// Belege einer früheren Abrechnung, zu der es keine Eckdaten mehr gibt.
class Belegfund {
  const Belegfund({
    required this.nummer,
    required this.anzahl,
    required this.summe,
    required this.fristAbgehakt,
  });

  final int nummer;
  final int anzahl;
  final double summe;

  /// Ob es einen Haken an einer Einwendungsfrist gibt, der dazugehören kann.
  final bool fristAbgehakt;
}

/// Beide Tage der Belegeinsicht; ein leeres Feld leert die Spalte.
typedef Einsicht = ({DateTime? verlangtAm, DateTime? genommenAm});

/// Was vor dem Löschen zu nennen ist. Aus Rohwerten, auch für eine nicht
/// lesbare Abrechnung.
typedef Loeschangaben = ({
  int kostenarten,

  /// Ob sich die Nummer und die Belege lesen ließen.
  bool belegeLesbar,
  int belege,
  double belegsumme,

  /// Ob ein einmaliger Posten im Jahresplan aus der Abrechnung stammt.
  bool hatPosten,

  /// Die unmittelbar berichtigte Abrechnung, wenn es sie gibt.
  int? berichtigtId,

  /// Ob eine andere diese berichtigt.
  bool hatNachfolger,
});

/// Was das Speichern der Eckdaten außerdem bewirkt hat: Ein früherer Haken an der
/// Einwendungsfrist kann jetzt zu dieser Abrechnung gehören.
enum Eckdatenfolge { gespeichert, hakenUebernommen }

/// Die Beträge nach § 35a einer Abrechnung.
typedef Paragraf35aAbrechnung = ({int abrechnungId, List<Paragraf35aBetrag> betraege});

/// Wert der Spalte `herkunft` in [Steuerbelege] und an einmaligen Posten für
/// alles, was aus einer Nebenkostenabrechnung stammt.
const belegherkunftNebenkosten = 'nebenkosten';

/// Die erste Abrechnung kann aus Kostenarten allein bestehen: So rechnet die App
/// sie seit jeher, bevor Eckdaten eingetragen sind.
const _ersteId = 1;

/// Die Nummer, die eine leere `abrechnung_nr` bedeutet.
const _ersteAbrechnungNr = 1;

// ---- Lesen ----

/// Die gespeicherten Eckdaten in der Form, mit der gerechnet wird.
Eckdaten eckdatenAus(NebenkosteneckdatenZeile e) => Eckdaten(
      wohnform: Wohnform.von(e.wohnform),
      von: e.von,
      bis: e.bis,
      erhaltenAm: e.erhaltenAm,
      wohnflaeche: e.wohnflaeche,
      wohnflaecheHaus: e.wohnflaecheHaus,
      personen: e.personen,
      personenHaus: e.personenHaus,
      einheiten: e.einheiten,
      vorauszahlungMonat: e.vorauszahlungMonat,
      vergleichswert: e.vergleichswert,
      art: e.art,
      abrechnungVom: e.abrechnungVom,
      zahlungsziel: e.zahlungsziel,
      beglichenAm: e.beglichenAm,
      beschlussAm: e.beschlussAm,
      faelligLautBeschluss: e.faelligLautBeschluss,
      vorauszahlungSumme: e.vorauszahlungSumme,
      vorauszahlungAngerechnet: e.vorauszahlungAngerechnet,
      vorauszahlungRuecklage: e.vorauszahlungRuecklage,
      ergebnisLautAbrechnung: e.ergebnisLautAbrechnung,
      quote: e.quote,
      mitQuote: e.mitQuote,
      meaEigen: e.meaEigen,
      meaGesamt: e.meaGesamt,
      nutzungVon: e.nutzungVon,
      nutzungBis: e.nutzungBis,
      nachMonaten: e.zeitanteilArt == 'monate',
      getragenHaushaltsnah: e.paragraf35aGetragenHaushaltsnah,
      getragenHandwerker: e.paragraf35aGetragenHandwerker,
      einwendungAm: e.einwendungAm,
      erledigtAm: e.erledigtAm,
      einsichtVerlangtAm: e.einsichtVerlangtAm,
      einsichtGenommenAm: e.einsichtGenommenAm,
      einwendungNotiz: e.einwendungNotiz,
      erledigtNotiz: e.erledigtNotiz,
    );

/// Eine gespeicherte Kostenart in der Form, mit der gerechnet wird.
Kostenposition kostenpositionAus(NebenkostenpositionZeile p) => Kostenposition(
      kostenart: p.kostenart,
      umlagefaehig: p.umlagefaehig,
      schluessel: Umlageschluessel.von(p.schluessel),
      kostenHaus: p.kostenHaus,
      vorjahrAnteil: p.vorjahrAnteil,
      art35a: Paragraf35a.von(p.art35a),
      anteil35a: p.anteil35a,
      katalog: Katalogwert.von(p.katalog),
      eigenerWert: p.eigenerWert,
      gesamtwert: p.gesamtwert,
      massEinheit: p.massEinheit,
      anteilLautAbrechnung: p.anteilLautAbrechnung,
      ausRuecklage: p.teil == 'aus_ruecklage',
      zeitanteil: Zeitanteil.von(p.zeitanteil),
      heizkosten: p.heizkosten ?? false,
    );

/// Was die Wohnung von der Abrechnung [e] wissen muss. [offene35a] sagt, ob sie
/// Beträge nach § 35a hat, die nicht festgehalten sind; das ergibt erst die
/// Rechnung mit den Kostenarten.
Abrechnungsangaben abrechnungsangabenAus(
  NebenkosteneckdatenZeile e, {
  required bool offene35a,
}) {
  final nutzung = Wohnform.von(e.wohnform);
  return (
    id: e.id,
    nutzung: nutzung,
    wohnflaeche: e.wohnflaeche,
    wohnflaecheHaus: e.wohnflaecheHaus,
    personen: e.personen,
    personenHaus: e.personenHaus,
    quote: e.quote,
    meaEigen: e.meaEigen,
    meaGesamt: e.meaGesamt,
    bis: e.bis,
    bezeichnung: abrechnungstitel(Eckdaten(wohnform: nutzung, art: e.art, bis: e.bis)),
    festgehalten35a: e.paragraf35aFestgehaltenAm != null,
    offene35a: offene35a,
  );
}

int? _ganzeZahl(Object? wert) => wert is int ? wert : null;

/// Alle Abrechnungen nach der Nummer, jede für sich gelesen: Eine beschädigte
/// Zeile nimmt die übrigen nicht mit.
Selectable<Eckdatenzeile> _eckdatenzeilen(AppDatenbank db) => db
    .customSelect(
      'SELECT * FROM nebenkosteneckdaten ORDER BY id',
      readsFrom: {db.nebenkosteneckdaten},
    )
    .map((zeile) {
      final roh = zeile.data;
      try {
        return LesbareEckdaten(db.nebenkosteneckdaten.map(roh));
      } catch (fehler) {
        final nummer = roh['abrechnung_nr'];
        return UnlesbareEckdaten(
          zeile.read<int>('id'),
          fehler,
          wohnungId: _ganzeZahl(roh['objekt_id']),
          abrechnungNr: _ganzeZahl(nummer),
          berichtigtId: _ganzeZahl(roh['berichtigt_id']),
          nummerLesbar: nummer == null || nummer is int,
        );
      }
    });

typedef _Verweis = ({int id, int? berichtigtId});

Iterable<_Verweis> _verweise(Iterable<Eckdatenzeile> alle) => [
      for (final a in alle)
        (
          id: a.id,
          berichtigtId: _berichtigtId(a),
        ),
    ];

int? _berichtigtId(Eckdatenzeile? zeile) => switch (zeile) {
      null => null,
      LesbareEckdaten(:final zeile) => zeile.berichtigtId,
      UnlesbareEckdaten(:final berichtigtId) => berichtigtId,
    };

/// Ob eine andere aus [alle] die Abrechnung [id] berichtigt. Wie beim Zählen gilt
/// nur ein Verweis, der wirkt.
bool _istErsetzt(int id, List<Eckdatenzeile> alle) =>
    alle.any((a) => a.id == id) && !zaehlendeAbrechnungen(_verweise(alle)).contains(id);

/// Ob es die Zeile [id] gibt, auch wenn sie sich nicht lesen lässt.
Future<bool> _gibtEs(AppDatenbank db, int id) async =>
    await (db.selectOnly(db.nebenkosteneckdaten)
          ..addColumns([db.nebenkosteneckdaten.id])
          ..where(db.nebenkosteneckdaten.id.equals(id)))
        .getSingleOrNull() !=
    null;

Future<NebenkosteneckdatenZeile?> _eckdaten(AppDatenbank db, int id) =>
    (db.select(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).getSingleOrNull();

Future<int> _anzahlPositionen(AppDatenbank db, Expression<bool> wo) async {
  final anzahl = db.nebenkostenpositionen.id.count();
  final zeile = await (db.selectOnly(db.nebenkostenpositionen)
        ..addColumns([anzahl])
        ..where(wo))
      .getSingle();
  return zeile.read(anzahl)!;
}

Future<List<NebenkostenpositionZeile>> _positionenVon(AppDatenbank db, int eckdatenId) =>
    (db.select(db.nebenkostenpositionen)
          ..where((_) => _gehoertZu(db, eckdatenId))
          ..orderBy([(p) => OrderingTerm(expression: p.id)]))
        .get();

Expression<bool> _gehoertZu(AppDatenbank db, int eckdatenId) => eckdatenId == _ersteId
    ? _zurErsten(db)
    : db.nebenkostenpositionen.eckdatenId.equals(eckdatenId);

/// Eine Position ohne Zuordnung gehört zur ersten Abrechnung.
Expression<bool> _zurErsten(AppDatenbank db) {
  final spalte = db.nebenkostenpositionen.eckdatenId;
  return spalte.isNull() | spalte.equals(_ersteId);
}

/// Die Eckdaten [id]; `null`, wenn es zur ersten Abrechnung nur Kostenarten gibt.
/// Wirft [AbrechnungFehlt], wenn es sie gar nicht gibt. Ohne eigene Transaktion.
Future<NebenkosteneckdatenZeile?> vorhandeneEckdatenIn(AppDatenbank db, int id) async {
  final zeile = await _eckdaten(db, id);
  if (zeile != null) return zeile;
  if (id == _ersteId && await _anzahlPositionen(db, _zurErsten(db)) > 0) return null;
  throw const AbrechnungFehlt();
}

/// Die Eckdaten [id] zum Schreiben. Hat die erste Abrechnung bisher nur
/// Kostenarten, bekommt sie ihre Zeile. Wirft [AbrechnungFehlt], wenn es die
/// Abrechnung nicht gibt. Ohne eigene Transaktion.
Future<NebenkosteneckdatenZeile> eckdatenSichernIn(AppDatenbank db, int id) async {
  final zeile = await vorhandeneEckdatenIn(db, id);
  if (zeile != null) return zeile;
  await sichereEckdatenIn(db, wohnungId: await ersteWohnungSichernIn(db));
  return (await _eckdaten(db, id))!;
}

/// Legt die Zeile der ersten Abrechnung an, wenn es Kostenarten gibt, denen sie
/// fehlt; sonst geschieht nichts. Ohne eigene Transaktion.
///
/// Geschrieben wird außer der id nur [wohnungId]. Mit den Vorgaben der Tabelle
/// rechnet die App solche Kostenarten schon; Nutzung, Fläche oder Personen der
/// Wohnung änderten Beträge, ohne dass jemand etwas eingegeben hat.
Future<void> sichereEckdatenIn(AppDatenbank db, {required int wohnungId}) async {
  if (await _gibtEs(db, _ersteId)) return;
  if (await _anzahlPositionen(db, _zurErsten(db)) == 0) return;
  await db.into(db.nebenkosteneckdaten).insert(
        NebenkosteneckdatenCompanion(id: const Value(_ersteId), objektId: Value(wohnungId)),
      );
}

/// Der Schlüssel des Hakens an der Prüfung von [e]; `null`, wenn es dafür keinen
/// Termin gibt.
Terminschluessel? schluesselDerPruefung(NebenkosteneckdatenZeile e) =>
    switch (prueftermin(id: e.id, eckdaten: eckdatenAus(e))) {
      final termin? => terminschluessel(termin),
      null => null,
    };

Future<void> _schreibe(AppDatenbank db, int id, NebenkosteneckdatenCompanion daten) =>
    (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).write(daten);

/// Hängt bei abgeschlossener Prüfung den Haken von [alt] an den Prüftermin von
/// [neu]; gibt es keinen mehr, verschwindet er. Ohne eigene Transaktion.
Future<void> _fuehrePruefhakenMitIn(
  AppDatenbank db,
  NebenkosteneckdatenZeile alt,
  NebenkosteneckdatenZeile neu,
) async {
  final vorher = schluesselDerPruefung(alt);
  if (neu.erledigtAm == null || vorher == null) return;
  await hakenUmhaengenIn(db, vorher, schluesselDerPruefung(neu));
}

// ---- Prüfen ----

/// Wirft [ArgumentError], wenn eine Kommazahl in [daten] keine endliche ist.
void _pruefeEndlich(UpdateCompanion<Object?> daten) {
  for (final MapEntry(key: spalte, value: wert) in daten.toColumns(false).entries) {
    if (wert case Variable(value: final double zahl) when !zahl.isFinite) {
      throw ArgumentError.value(zahl, spalte, 'keine endliche Zahl');
    }
  }
}

/// Ein Betrag auf den Cent. Steht er schon so in der Datenbank, bleibt er: Wer
/// unverändert speichert, ändert keine Zahl.
Value<double> _cent(Value<double> wert, String name, double? bisher) =>
    wert.present && wert.value != bisher ? Value(centbetrag(wert.value, name)) : wert;

Value<double?> _centOderLeer(Value<double?> wert, String name, [double? bisher]) =>
    switch (wert) {
      Value(present: true, value: final betrag?) when betrag != bisher =>
        Value(centbetrag(betrag, name)),
      _ => wert,
    };

/// [daten] mit jedem Betrag auf den Cent. Flächen, Anteile und der
/// Vergleichswert – ein Richtwert je m² – bleiben ungerundet, ebenso die
/// Vorauszahlung im Monat: Als Betrag im Jahr eingegeben ist sie ein Zwölftel, und
/// aus 1.000 € im Jahr würden sonst 999,96 €. Wirft [ArgumentError], wenn eine Zahl
/// keine endliche ist.
NebenkosteneckdatenCompanion _gepruefteEckdaten(NebenkosteneckdatenCompanion daten) {
  _pruefeEndlich(daten);
  return daten.copyWith(
    vorauszahlungSumme: _centOderLeer(daten.vorauszahlungSumme, 'vorauszahlungSumme'),
    vorauszahlungAngerechnet:
        _centOderLeer(daten.vorauszahlungAngerechnet, 'vorauszahlungAngerechnet'),
    vorauszahlungRuecklage:
        _centOderLeer(daten.vorauszahlungRuecklage, 'vorauszahlungRuecklage'),
    ergebnisLautAbrechnung:
        _centOderLeer(daten.ergebnisLautAbrechnung, 'ergebnisLautAbrechnung'),
    paragraf35aGetragenHaushaltsnah: _centOderLeer(
      daten.paragraf35aGetragenHaushaltsnah,
      'paragraf35aGetragenHaushaltsnah',
    ),
    paragraf35aGetragenHandwerker:
        _centOderLeer(daten.paragraf35aGetragenHandwerker, 'paragraf35aGetragenHandwerker'),
  );
}

/// Ebenso für eine Kostenart; [bisher] ist sie, wie sie gespeichert ist.
NebenkostenpositionenCompanion _gepruefteKostenart(
  NebenkostenpositionenCompanion daten, [
  NebenkostenpositionZeile? bisher,
]) {
  _pruefeEndlich(daten);
  return daten.copyWith(
    kostenHaus: _cent(daten.kostenHaus, 'kostenHaus', bisher?.kostenHaus),
    vorjahrAnteil: _centOderLeer(daten.vorjahrAnteil, 'vorjahrAnteil', bisher?.vorjahrAnteil),
    anteilLautAbrechnung: _centOderLeer(
      daten.anteilLautAbrechnung,
      'anteilLautAbrechnung',
      bisher?.anteilLautAbrechnung,
    ),
  );
}

/// [daten], bei einer Angabe zur [einsicht] mit beiden Tagen.
NebenkosteneckdatenCompanion mitEinsicht(
  NebenkosteneckdatenCompanion daten,
  Einsicht? einsicht,
) =>
    einsicht == null
        ? daten
        : daten.copyWith(
            einsichtVerlangtAm: Value(einsicht.verlangtAm),
            einsichtGenommenAm: Value(einsicht.genommenAm),
          );

/// Eine Notiz ohne Text steht leer in der Datenbank.
Value<String?> notizOderLeer(String notiz) {
  final text = notiz.trim();
  return Value(text.isEmpty ? null : text);
}

// ---- Nummern ----

/// Die Zahl hinter einer Kennung; `null`, wenn sie nicht genau so geschrieben
/// ist, wie die App es tut. „01“ gehört zu keiner Abrechnung.
int? _nummerAus(String? kennung) {
  final nummer = int.tryParse(kennung ?? '');
  return nummer != null && nummer > 0 && '$nummer' == kennung ? nummer : null;
}

/// Die höchste Nummer, die je eine Abrechnung hatte, soweit davon noch etwas
/// zeugt: eine Zeile, eine Kostenart, ein Beleg, ein Haken, ein einmaliger Posten
/// oder die gemerkte. 0, wenn es noch keine gab.
Future<int> _hoechsteNummer(AppDatenbank db) async {
  // Was keine ganze Zahl ist, zählt nicht; eine leere Nummer heißt 1.
  final zahlen = await db.customSelect(
    'SELECT MAX(n) AS n FROM ('
    'SELECT id AS n FROM nebenkosteneckdaten '
    'UNION ALL SELECT COALESCE(abrechnung_nr, $_ersteAbrechnungNr) FROM nebenkosteneckdaten '
    'UNION ALL SELECT berichtigt_id FROM nebenkosteneckdaten '
    'UNION ALL SELECT COALESCE(eckdaten_id, $_ersteId) FROM nebenkostenpositionen '
    'UNION ALL SELECT nebenkosten_nr FROM steuerbelege'
    ") WHERE typeof(n) = 'integer'",
  ).getSingle();

  final haken = db.erledigteTermine;
  final kennungen = await (db.selectOnly(haken)
        ..addColumns([haken.art, haken.kennung])
        ..where(haken.art.isIn(
          [Terminart.einwendungsfrist.name, Terminart.beschlussPruefen.name],
        )))
      .get();
  final posten = db.abrechnungen;
  final herkunft = await (db.selectOnly(posten)
        ..addColumns([posten.herkunftKennung])
        ..where(posten.herkunft.equals(belegherkunftNebenkosten)))
      .get();
  final gemerkt = await (db.select(db.einstellungen)
        ..where((e) => e.schluessel.equals(Einstellung.nebenkostenHoechsteNr.schluessel)))
      .getSingleOrNull();

  return [
    ?zahlen.read<int?>('n'),
    ?int.tryParse(gemerkt?.wert ?? ''),
    for (final k in kennungen)
      // Ohne Kennung gehört der Haken an der Einwendungsfrist zur ersten.
      ?k.read(haken.kennung) == '' && k.read(haken.art) == Terminart.einwendungsfrist.name
          ? _ersteId
          : _nummerAus(k.read(haken.kennung)),
    for (final p in herkunft) ?_nummerAus(p.read(posten.herkunftKennung)),
  ].fold<int>(0, (hoechste, n) => n > hoechste ? n : hoechste);
}

/// Vergibt die nächste Nummer und merkt sie als höchste. Keine kehrt wieder: Sonst
/// gälten Belege und Haken einer gelöschten Abrechnung für die neue. Ohne eigene
/// Transaktion.
Future<int> naechsteAbrechnungsnummer(AppDatenbank db) async {
  final nummer = await _hoechsteNummer(db) + 1;
  await db.setzeEinstellung(Einstellung.nebenkostenHoechsteNr, '$nummer');
  return nummer;
}

/// Die Belegnummern aller Abrechnungen, soweit sie sich lesen lassen – auch die
/// der ersten, wenn es zu ihr nur Kostenarten gibt.
Future<Set<int>> _vergebeneNummern(AppDatenbank db, List<Eckdatenzeile> alle) async => {
      for (final a in alle)
        if (_belegnummer(a) case (:final nummer, lesbar: true)) nummer ?? _ersteAbrechnungNr,
      if (!alle.any((a) => a.id == _ersteId) && await _anzahlPositionen(db, _zurErsten(db)) > 0)
        _ersteAbrechnungNr,
    };

// ---- Belege nach § 35a ----

/// Ob [beleg] zur Abrechnung mit der Belegnummer [abrechnungNr] gehört; leer
/// heißt 1. Dieselbe Zuordnung wie [belegeDerAbrechnung], für schon gelesene
/// Belege.
bool belegGehoertZu(SteuerbelegZeile beleg, int? abrechnungNr) =>
    beleg.herkunft == belegherkunftNebenkosten &&
    beleg.nebenkostenNr == (abrechnungNr ?? _ersteAbrechnungNr);

Expression<bool> _belegeMitNummer($SteuerbelegeTable b, int? abrechnungNr) =>
    b.herkunft.equals(belegherkunftNebenkosten) &
    b.nebenkostenNr.equals(abrechnungNr ?? _ersteAbrechnungNr);

/// Die Steuerbelege der Abrechnung mit der Belegnummer [abrechnungNr]; leer heißt
/// 1. Neben [belegGehoertZu] ordnet keine andere Stelle Belege und Abrechnungen
/// einander zu.
Future<List<SteuerbelegZeile>> belegeDerAbrechnung(AppDatenbank db, int? abrechnungNr) =>
    (db.select(db.steuerbelege)
          ..where((b) => _belegeMitNummer(b, abrechnungNr))
          ..orderBy([(b) => OrderingTerm(expression: b.id)]))
        .get();

Future<void> _loescheBelege(AppDatenbank db, int? abrechnungNr) =>
    (db.delete(db.steuerbelege)..where((b) => _belegeMitNummer(b, abrechnungNr))).go();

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

/// Legt die Belege der Abrechnung [e] an und merkt sich den Tag; ohne Beträge
/// oder nach dem ersten Mal geschieht nichts. Ergibt die Zahl der Belege. Ohne
/// eigene Transaktion.
Future<int> _halteParagraf35aFestIn(
  AppDatenbank db,
  NebenkosteneckdatenZeile e, {
  required int steuerjahr,
  required List<Paragraf35aBetrag> betraege,
  required DateTime am,
}) async {
  final zeilen = _aufCent(betraege);
  if (zeilen.isEmpty || e.paragraf35aFestgehaltenAm != null) return 0;
  final nr = e.abrechnungNr ?? _ersteAbrechnungNr;
  for (final (:art, :betrag) in zeilen) {
    final texte = belegtexte35a(art);
    await db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: eckdatenAus(e).stichtag35a ?? am,
          beschreibung: texte.beschreibung,
          steuerkategorie: texte.kategorie,
          person: Value(Belegperson.gemeinsam.bezeichnung),
          betrag: betrag,
          notiz: Value(belegnotiz35a(von: e.von, bis: e.bis)),
          herkunft: const Value(belegherkunftNebenkosten),
          nebenkostenNr: Value(nr),
          zeitraumVon: Value(e.von),
          zeitraumBis: Value(e.bis),
          // Immer ausdrücklich: Ein später berichtigtes Datum soll den Betrag
          // nicht in ein anderes Steuerjahr schieben.
          steuerjahr: Value(steuerjahr),
        ));
  }
  await _schreibe(
    db,
    e.id,
    NebenkosteneckdatenCompanion(
      abrechnungNr: Value(nr),
      paragraf35aFestgehaltenAm: Value(am),
    ),
  );
  return zeilen.length;
}

/// Hält die Beträge nach § 35a jeder Abrechnung fest, die nach der gespeicherten
/// Zeile zur Erklärung von [steuerjahr] gehört: Sie ist lesbar und zählt, ihr
/// Stichtag liegt in dem Jahr, der Haushalt wohnt dort selbst, und weder sie
/// noch eine Fassung davor ist festgehalten. Alles andere bleibt still, wie es
/// ist. Darf beliebig oft gerufen werden und ergibt die Zahl der angelegten
/// Belege. Ohne eigene Transaktion – für Vorgänge, die noch mehr schreiben.
Future<int> halteParagraf35aFuerAbgabeIn(
  AppDatenbank db, {
  required int steuerjahr,
  required List<Paragraf35aAbrechnung> abrechnungen,
  required DateTime am,
}) async {
  var belege = 0;
  for (final (:abrechnungId, :betraege) in abrechnungen) {
    // Je Abrechnung neu gelesen: Die davor kann gerade festgehalten sein.
    final alle = await _eckdatenzeilen(db).get();
    final zeile = alle.whereType<LesbareEckdaten>().where((a) => a.id == abrechnungId);
    if (zeile.isEmpty) continue;
    final e = zeile.single.zeile;
    final verweise = _verweise(alle);
    final lage = paragraf35aLage(
      festgehalten: e.paragraf35aFestgehaltenAm != null,
      zaehlt: zaehlendeAbrechnungen(verweise).contains(e.id),
      selbstBewohnt: await _selbstBewohnt(db, e.objektId),
      urspruenglicheFestgehalten:
          await _istFestgehalten(db, berichtigteKette(e.id, verweise)),
      stichtag: eckdatenAus(e).stichtag35a,
    );
    if (lage != Paragraf35aLage.offen) continue;
    if (eckdatenAus(e).stichtag35a?.year != steuerjahr) continue;
    belege += await _halteParagraf35aFestIn(
      db,
      e,
      steuerjahr: steuerjahr,
      betraege: betraege,
      am: am,
    );
  }
  return belege;
}

/// Ohne Wohnung und bei einem Verweis ins Leere gilt „selbst bewohnt“.
Future<bool> _selbstBewohnt(AppDatenbank db, int? wohnungId) async {
  if (wohnungId == null) return true;
  final wohnung = await (db.select(db.objekte)..where((o) => o.id.equals(wohnungId)))
      .getSingleOrNull();
  return wohnung?.selbstBewohnt ?? true;
}

/// Ob eine der [abrechnungen] festgehalten ist, auch eine nicht lesbare.
Future<bool> _istFestgehalten(AppDatenbank db, List<int> abrechnungen) async {
  final e = db.nebenkosteneckdaten;
  final festgehalten = await (db.selectOnly(e)
        ..addColumns([e.id])
        ..where(e.id.isIn(abrechnungen) & e.paragraf35aFestgehaltenAm.isNotNull()))
      .get();
  return festgehalten.isNotEmpty;
}

/// Alle übrigen Fassungen der Abrechnung [id]: die ursprüngliche und jede ihrer
/// Berichtigungen, unmittelbar oder über Stufen.
List<int> _andereFassungen(int id, Iterable<_Verweis> alle) {
  int urspruengliche(int nummer) => berichtigteKette(nummer, alle).lastOrNull ?? nummer;
  final erste = urspruengliche(id);
  return [
    for (final a in alle)
      if (a.id != id && urspruengliche(a.id) == erste) a.id,
  ];
}

// ---- Wohnung und Vorlage ----

/// Die Wohnung [id]; ohne jede Wohnung die erste, die dafür entsteht. Ohne
/// eigene Transaktion.
Future<Wohnung> _wohnungZumAnlegen(AppDatenbank db, int? id) async {
  final ObjektZeile? zeile;
  if (id == null) {
    final vorhanden = await (db.select(db.objekte)..limit(1)).get();
    if (vorhanden.isNotEmpty) throw const WohnungFehlt();
    final erste = await ersteWohnungSichernIn(db);
    zeile = await (db.select(db.objekte)..where((o) => o.id.equals(erste))).getSingle();
  } else {
    zeile = await (db.select(db.objekte)..where((o) => o.id.equals(id))).getSingleOrNull();
  }
  return zeile == null ? throw const WohnungFehlt() : wohnungAus(zeile);
}

/// Die Abrechnung, von der eine neue übernimmt: die zählende, lesbare derselben
/// Wohnung und Art mit dem spätesten Ende, bei gleichem die zuletzt angelegte.
/// Ohne Ende nur, wenn keine eins hat.
NebenkosteneckdatenZeile? _vorlage(
  List<Eckdatenzeile> alle, {
  required int wohnungId,
  required Abrechnungsart art,
}) {
  final zaehlend = zaehlendeAbrechnungen(_verweise(alle));
  NebenkosteneckdatenZeile? vorlage;
  for (final a in alle.whereType<LesbareEckdaten>()) {
    final e = a.zeile;
    if (e.objektId != wohnungId || !zaehlend.contains(e.id)) continue;
    if (eckdatenAus(e).wirksameArt != art) continue;
    final bisher = vorlage?.bis;
    final bis = e.bis;
    if (bis == null ? bisher == null : bisher == null || !bis.isBefore(bisher)) vorlage = e;
  }
  return vorlage;
}

/// Die Eckdaten einer neuen Abrechnung: Was die Wohnung sagt, kommt von ihr, was
/// das Haus und die Rechnung betrifft, aus der [vorlage]. Ergebnis, Fristen,
/// Prüfstand und § 35a beginnen leer.
///
/// Der Haushalt ist nie größer als das Haus: Sonst zählte eine Kostenart mehr als
/// die Kosten des ganzen Hauses, ohne dass jemand etwas eingegeben hat. Personen
/// im Haus sind mindestens die im Haushalt; eine zu kleine Fläche des Hauses
/// bleibt leer und gilt damit als nicht eingetragen.
NebenkosteneckdatenCompanion _neueEckdaten({
  required Wohnung wohnung,
  required Abrechnungsart art,
  required Tagesspanne? zeitraum,
  required NebenkosteneckdatenZeile? vorlage,
}) {
  final v = vorlage;
  final vorher = switch (v) {
    NebenkosteneckdatenZeile(:final von?, :final bis?) => (von: von, bis: bis),
    _ => null,
  };
  // Eine Summe gilt für ihren Zeitraum; für einen kürzeren wäre sie zu hoch.
  final summenGelten = vorher != null && zeitraum != null && gleichLang(vorher, zeitraum);
  DateTime? imZeitraum(DateTime? tag) => tag == null ||
          zeitraum == null ||
          tag.isBefore(zeitraum.von) ||
          tag.isAfter(zeitraum.bis)
      ? null
      : tag;
  final wohnflaeche = wohnung.wohnflaeche ?? v?.wohnflaeche;
  final flaecheHaus = v?.wohnflaecheHaus;
  final flaechePasst =
      wohnflaeche == null || flaecheHaus == null || wohnflaeche <= flaecheHaus;
  // Fehlt die Zahl, gibt es auch keine Vorlage: Dann gilt für beide dieselbe
  // Vorgabe der Tabelle.
  final personen = wohnung.personen ?? v?.personen;
  return NebenkosteneckdatenCompanion(
    objektId: Value(wohnung.id),
    art: Value(art.wert),
    wohnform: Value(wohnung.nutzung.bezeichnung),
    von: Value(zeitraum?.von),
    bis: Value(zeitraum?.bis),
    wohnflaeche: Value.absentIfNull(wohnflaeche),
    personen: Value.absentIfNull(personen),
    meaEigen: Value(wohnung.meaEigen ?? v?.meaEigen),
    meaGesamt: Value(wohnung.meaGesamt ?? v?.meaGesamt),
    wohnflaecheHaus: Value.absentIfNull(flaechePasst ? flaecheHaus : null),
    personenHaus:
        personen == null ? const Value.absent() : Value(max(personen, v?.personenHaus ?? 0)),
    einheiten: Value.absentIfNull(v?.einheiten),
    vergleichswert: Value.absentIfNull(v?.vergleichswert),
    vorauszahlungMonat: v == null
        ? const Value.absent()
        : Value(centbetrag(v.vorauszahlungMonat, 'vorauszahlungMonat')),
    quote: Value(wohnung.wirksameQuote),
    mitQuote: Value(v?.mitQuote),
    zeitanteilArt: Value(v?.zeitanteilArt),
    nutzungVon: Value(imZeitraum(wohnung.eingezogenAm)),
    nutzungBis: Value(imZeitraum(wohnung.beendetAm)),
    vorauszahlungSumme: Value(summenGelten ? v?.vorauszahlungSumme : null),
    vorauszahlungRuecklage: Value(summenGelten ? v?.vorauszahlungRuecklage : null),
  );
}

/// Eine Kostenart der Vorlage für eine neue Abrechnung: ohne Beträge, sonst
/// gleich.
NebenkostenpositionenCompanion _uebernommeneKostenart(NebenkostenpositionZeile p) =>
    p.toCompanion(false).copyWith(
          id: const Value.absent(),
          kostenHaus: const Value(0),
          anteilLautAbrechnung: const Value(null),
          vorjahrAnteil: const Value(null),
        );

/// Die üblichen Kostenarten ohne Beträge, als Vorlage zum Ausfüllen: bei einer
/// Abrechnung nur über Heizkosten die drei dazu, bei Betriebskosten die
/// übrigen.
List<NebenkostenpositionenCompanion> _ueblicheKostenarten({
  required Abrechnungsart art,
  required Wohnform nutzung,
  required DateTime? zeitraumVon,
}) =>
    [
      for (final ueblich in nebenkostenarten)
        if (katalogwertZuName(ueblich.kostenart)! case final katalog
            when switch (art) {
              Abrechnungsart.heizkosten => katalog.heizkosten,
              Abrechnungsart.betriebskosten => !katalog.heizkosten,
              _ => true,
            })
          () {
            final vorgabe = kostenvorgabe(katalog, nutzung: nutzung, zeitraumVon: zeitraumVon);
            return NebenkostenpositionenCompanion.insert(
              kostenart: ueblich.kostenart,
              betrkv: Value(vorgabe.fundstelle),
              umlagefaehig: Value(vorgabe.mitzaehlen),
              schluessel:
                  vorgabeschluessel(nutzung, Umlageschluessel.von(ueblich.schluessel))
                      .bezeichnung,
              art35a: Value(vorgabe.art35a.bezeichnung),
              anteil35a: Value(vorgabe.anteil35a),
              katalog: Value(katalog.wert),
              heizkosten: Value(vorgabe.heizkosten ? true : null),
            );
          }(),
    ];

Future<void> _legeKostenartenAn(
  AppDatenbank db,
  int eckdatenId,
  List<NebenkostenpositionenCompanion> kostenarten,
) =>
    db.batch((b) => b.insertAll(db.nebenkostenpositionen, [
          for (final k in kostenarten) k.copyWith(eckdatenId: Value(eckdatenId)),
        ]));

/// Übernimmt, was sich an der Wohnung geändert hat, in [abrechnungen]; alles
/// andere und jede weitere Abrechnung bleiben. Mit der Nutzung wechselt der
/// Prüftermin; der Haken einer abgeschlossenen Prüfung zieht mit. Ohne eigene
/// Transaktion: Der Aufrufer nimmt bei einem Fehler auch die Änderung der Wohnung
/// zurück.
///
/// Wirft [AbrechnungFehlt] oder, wenn Personen oder Fläche nicht zum ganzen
/// Haus passen, [WohnungUngueltig]. Belege nach § 35a bleiben, wie sie sind.
Future<void> uebernehmeWohnungsaenderungIn(
  AppDatenbank db,
  List<int> abrechnungen,
  Wohnungsaenderung aenderung,
) async {
  for (final id in abrechnungen) {
    final zeile = await _eckdaten(db, id);
    if (zeile == null) throw const AbrechnungFehlt();
    // Nach offenen Beträgen nach § 35a fragt hier niemand.
    final bisher = abrechnungsangabenAus(zeile, offene35a: false);
    final hindernis = uebernahmehindernis(bisher, aenderung, mitName: abrechnungen.length > 1);
    if (hindernis != null) throw WohnungUngueltig(hindernis);
    if (!aenderung.aendert(bisher)) continue;

    final nutzung = aenderung.nutzung;
    final danach = nutzung ?? bisher.nutzung;
    final arten = Abrechnungsart.fuer(danach);
    final Wohnungsaenderung(:wohnflaeche, :personen, :quote, :anteile) = aenderung;
    await (db.update(db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).write(
      NebenkosteneckdatenCompanion(
        wohnform: nutzung == null ? const Value.absent() : Value(nutzung.bezeichnung),
        art: nutzung == null || arten.any((a) => a.wert == zeile.art)
            ? const Value.absent()
            : Value(arten.first.wert),
        wohnflaeche: wohnflaeche == null ? const Value.absent() : Value(wohnflaeche),
        personen: personen == null ? const Value.absent() : Value(personen),
        // Ein Anteil gehört zum Eigentum: Wird gemietet, fällt er weg, und an
        // einer gemieteten Wohnung entsteht keiner.
        quote: switch (danach) {
          Wohnform.miete => nutzung == null ? const Value.absent() : const Value(null),
          _ => quote == null ? const Value.absent() : Value(quote.wert),
        },
        meaEigen: anteile == null ? const Value.absent() : Value(anteile.eigen),
        meaGesamt: anteile == null ? const Value.absent() : Value(anteile.gesamt),
      ),
    );
    await _fuehrePruefhakenMitIn(db, zeile, (await _eckdaten(db, id))!);
  }
}

/// Lesen und Ändern der Abrechnungen: Eckdaten, Kostenarten und was mit ihnen
/// festgehalten wird. Jeder Vorgang schreibt ganz oder gar nicht.
class NebenkostenRepository {
  NebenkostenRepository(this._db);

  final AppDatenbank _db;

  // ---- Lesen ----

  /// Alle Abrechnungen nach der Nummer, auch nicht lesbare.
  Stream<List<Eckdatenzeile>> beobachteAbrechnungen() => _eckdatenzeilen(_db).watch();

  /// Alle Kostenarten in der Reihenfolge, in der sie angelegt wurden.
  Stream<List<NebenkostenpositionZeile>> beobachtePositionen() =>
      (_db.select(_db.nebenkostenpositionen)..orderBy([(p) => OrderingTerm(expression: p.id)]))
          .watch();

  /// Die festgehaltenen Belege aller Abrechnungen, in der Reihenfolge, in der
  /// sie angelegt wurden; welche zu einer gehören, sagt [belegGehoertZu].
  Stream<List<SteuerbelegZeile>> beobachteFestgehaltene35a() => (_db.select(_db.steuerbelege)
        ..where((b) => b.herkunft.equals(belegherkunftNebenkosten))
        ..orderBy([(b) => OrderingTerm(expression: b.id)]))
      .watch();

  /// Belege für genau diesen Zeitraum, die zu keiner vorhandenen Abrechnung
  /// gehören; bei mehreren Nummern die höchste. `null`, wenn es keine gibt.
  Future<Belegfund?> sucheBelege(Tagesspanne zeitraum) => _db.transaction(() async {
        final alle = await _eckdatenzeilen(_db).get();
        final vergeben = await _vergebeneNummern(_db, alle);
        final von = nurDatum(zeitraum.von);
        final bis = nurDatum(zeitraum.bis);
        final notiz = belegnotiz35a(von: von, bis: bis);
        // Die Notiz kann jemand geändert haben; sie zählt nur ohne die Spalten.
        bool passt(SteuerbelegZeile b) => b.zeitraumVon == null && b.zeitraumBis == null
            ? b.notiz.contains(notiz)
            : b.zeitraumVon == von && b.zeitraumBis == bis;

        final belege = await (_db.select(_db.steuerbelege)
              ..where((b) =>
                  b.herkunft.equals(belegherkunftNebenkosten) & b.nebenkostenNr.isNotNull()))
            .get();
        final passend = [
          for (final b in belege)
            if (!vergeben.contains(b.nebenkostenNr) && passt(b)) b,
        ];
        if (passend.isEmpty) return null;
        final nummer =
            passend.map((b) => b.nebenkostenNr!).reduce((a, b) => a > b ? a : b);
        final gefunden = [for (final b in passend) if (b.nebenkostenNr == nummer) b];
        final fristen = {for (final b in gefunden) anlassText(edate(b.datum, 12))};
        return Belegfund(
          nummer: nummer,
          anzahl: gefunden.length,
          summe: _summe(gefunden),
          fristAbgehakt: (await freieHakenOhneKennung(_db))
              .any((haken) => fristen.contains(haken.anlass)),
        );
      });

  // ---- Anlegen ----

  /// Legt eine Abrechnung an und ergibt ihre Nummer. Ohne [wohnungId] gehört sie
  /// zur ersten Wohnung, die dafür entsteht; das geht nur, solange es keine gibt.
  /// Vorlage und Wohnung liest der Vorgang selbst.
  ///
  /// Mit [alteNummer] bekommt sie die Belege einer früheren Abrechnung: Ihre
  /// Beträge nach § 35a stehen dann schon in der Steuer. Wirft [NummerVergeben],
  /// wenn diese inzwischen zu einer anderen gehören oder gelöscht sind.
  Future<int> legeAbrechnungAn({
    required int? wohnungId,
    required Abrechnungsart art,
    required Tagesspanne zeitraum,
    required Kostenartenwahl kostenarten,
    int? alteNummer,
    required DateTime am,
  }) async {
    final spanne = (von: nurDatum(zeitraum.von), bis: nurDatum(zeitraum.bis));
    if (spanne.bis.isBefore(spanne.von)) {
      throw ArgumentError.value(zeitraum, 'zeitraum', 'Das Ende liegt vor dem Beginn');
    }
    return _db.transaction(() async {
      final wohnung = await _wohnungZumAnlegen(_db, wohnungId);
      if (!Abrechnungsart.fuer(wohnung.nutzung).contains(art)) {
        throw ArgumentError.value(art.wert, 'art', 'Passt nicht zur Nutzung der Wohnung');
      }
      await sichereEckdatenIn(_db, wohnungId: await ersteWohnungSichernIn(_db));
      final alle = await _eckdatenzeilen(_db).get();
      DateTime? festgehaltenAm;
      if (alteNummer != null) {
        final belege = await belegeDerAbrechnung(_db, alteNummer);
        if (belege.isEmpty || (await _vergebeneNummern(_db, alle)).contains(alteNummer)) {
          throw const NummerVergeben();
        }
        // Wann wirklich festgehalten wurde, weiß niemand mehr. Mit dem Tag der
        // Belege gelten sie nicht als geändert.
        festgehaltenAm = belege.map((b) => b.datum).reduce((a, b) => a.isAfter(b) ? a : b);
      }
      final vorlage = _vorlage(alle, wohnungId: wohnung.id, art: art);
      final id = await _legeAn(
        _neueEckdaten(wohnung: wohnung, art: art, zeitraum: spanne, vorlage: vorlage)
            .copyWith(paragraf35aFestgehaltenAm: Value(festgehaltenAm)),
        abrechnungNr: alteNummer,
      );
      await _legeKostenartenAn(_db, id, switch (kostenarten) {
        Kostenartenwahl.keine => const [],
        Kostenartenwahl.uebliche => _ueblicheKostenarten(
            art: art,
            nutzung: wohnung.nutzung,
            zeitraumVon: spanne.von,
          ),
        Kostenartenwahl.vonDerLetzten => [
            if (vorlage != null)
              for (final p in await _positionenVon(_db, vorlage.id)) _uebernommeneKostenart(p),
          ],
      });
      return id;
    });
  }

  /// Schreibt eine neue Zeile unter der nächsten Nummer.
  Future<int> _legeAn(NebenkosteneckdatenCompanion daten, {int? abrechnungNr}) async {
    final id = await naechsteAbrechnungsnummer(_db);
    await _db.into(_db.nebenkosteneckdaten).insert(
          _gepruefteEckdaten(daten).copyWith(
            id: Value(id),
            abrechnungNr: Value(abrechnungNr ?? id),
          ),
        );
    return id;
  }

  /// Legt zu [urspruenglichId] eine Berichtigung an und ergibt ihre Nummer. Sie
  /// beginnt mit allen Angaben und Kosten der ursprünglichen; nur was die neue
  /// Abrechnung selbst nennt oder erst mit ihrer Prüfung entsteht, ist leer. Die
  /// ursprüngliche bleibt unverändert.
  Future<int> legeBerichtigungAn(int urspruenglichId) => _db.transaction(() async {
        final alt = await vorhandeneEckdatenIn(_db, urspruenglichId);
        if (alt == null || alt.von == null || alt.bis == null) {
          throw ArgumentError.value(urspruenglichId, 'urspruenglichId', 'ohne Zeitraum');
        }
        final alle = await _eckdatenzeilen(_db).get();
        if (_istErsetzt(alt.id, alle)) throw const SchonBerichtigt();
        const leer = Value<Never>.absent();
        final id = await _legeAn(alt.toCompanion(false).copyWith(
              berichtigtId: Value(alt.id),
              ergebnisLautAbrechnung: leer,
              abrechnungVom: leer,
              erhaltenAm: leer,
              zahlungsziel: leer,
              beglichenAm: leer,
              beschlussAm: leer,
              faelligLautBeschluss: leer,
              einwendungAm: leer,
              einwendungNotiz: leer,
              erledigtAm: leer,
              erledigtNotiz: leer,
              einsichtVerlangtAm: leer,
              einsichtGenommenAm: leer,
              paragraf35aFestgehaltenAm: leer,
              paragraf35aGetragenHaushaltsnah: leer,
              paragraf35aGetragenHandwerker: leer,
              verbrauchsanteilHeizung: leer,
              verbrauchsanteilWarmwasser: leer,
              verbrauchGeschaetzt: leer,
              kuerzungNichtNachVerbrauch: leer,
              kuerzungNichtFernablesbar: leer,
              kuerzungOhneInformation: leer,
              co2MengeKg: leer,
              co2Kosten: leer,
              co2AnteilGenannt: leer,
              co2StufeGenannt: leer,
              co2GrundlagenGenannt: leer,
            ));
        await _legeKostenartenAn(_db, id, [
          for (final p in await _positionenVon(_db, alt.id))
            p.toCompanion(false).copyWith(id: leer, anteilLautAbrechnung: leer),
        ]);
        return id;
      });

  /// Legt die erste Abrechnung einer Wohnung ohne Zeitraum an, mit den Angaben
  /// der Wohnung und den üblichen Kostenarten, und ergibt ihre Nummer. Wirft
  /// [StateError], wenn die Wohnung schon eine hat.
  Future<int> legeUeblicheKostenartenAn({required int? wohnungId}) =>
      _db.transaction(() async {
        final wohnung = await _wohnungZumAnlegen(_db, wohnungId);
        final eckdaten = _db.nebenkosteneckdaten;
        final vorhanden = await (_db.selectOnly(eckdaten)
              ..addColumns([eckdaten.id])
              ..where(eckdaten.objektId.equals(wohnung.id)))
            .get();
        final ersteOhneZeile =
            !await _gibtEs(_db, _ersteId) && await _anzahlPositionen(_db, _zurErsten(_db)) > 0;
        if (vorhanden.isNotEmpty || ersteOhneZeile) {
          throw StateError('Zu dieser Wohnung gibt es schon eine Abrechnung.');
        }
        final art = Abrechnungsart.fuer(wohnung.nutzung).first;
        final id = await _legeAn(
          _neueEckdaten(wohnung: wohnung, art: art, zeitraum: null, vorlage: null),
        );
        await _legeKostenartenAn(
          _db,
          id,
          _ueblicheKostenarten(art: art, nutzung: wohnung.nutzung, zeitraumVon: null),
        );
        return id;
      });

  /// Gibt der Abrechnung [eckdatenId] die üblichen Kostenarten. Hat sie schon
  /// welche, geschieht nichts.
  Future<void> ergaenzeUeblicheKostenarten(int eckdatenId) => _db.transaction(() async {
        final e = await vorhandeneEckdatenIn(_db, eckdatenId);
        if (e == null || (await _positionenVon(_db, eckdatenId)).isNotEmpty) return;
        final nutzung = Wohnform.von(e.wohnform);
        await _legeKostenartenAn(
          _db,
          eckdatenId,
          _ueblicheKostenarten(
            art: Abrechnungsart.wirksam(e.art, nutzung),
            nutzung: nutzung,
            zeitraumVon: e.von,
          ),
        );
      });

  // ---- Ändern ----

  /// Speichert die Eckdaten [id]. Nicht genannte Felder behalten ihren Wert, die
  /// Art folgt der Nutzung, und der Haken an der Prüfung zieht mit. Festgehaltene
  /// Belege ändern sich nie.
  ///
  /// Ein eingetragener Beginn oder ein eingetragenes Ende lässt sich ändern, aber
  /// nicht leeren: Ohne Zeitraum gehörte die Abrechnung zu keinem Jahr mehr.
  Future<Eckdatenfolge> speichereEckdaten(int id, NebenkosteneckdatenCompanion daten) async {
    final neu = _gepruefteEckdaten(daten);
    return _db.transaction(() async {
      final alt = await eckdatenSichernIn(_db, id);
      for (final (name, bisher, wert) in [
        ('von', alt.von, neu.von),
        ('bis', alt.bis, neu.bis),
      ]) {
        if (bisher != null && wert.present && wert.value == null) {
          throw ArgumentError.value(null, name, 'Ein eingetragener Tag wird nicht geleert');
        }
      }
      final nutzung = Wohnform.von(neu.wohnform.present ? neu.wohnform.value : alt.wohnform);
      final art = Abrechnungsart.wirksam(neu.art.present ? neu.art.value : alt.art, nutzung);
      await _schreibe(_db, id, neu.copyWith(id: Value(id), art: Value(art.wert)));
      return _fuehreHakenMit(alt, (await _eckdaten(_db, id))!);
    });
  }

  /// Hängt den Haken an der Prüfung um, wenn sich ihr Tag oder ihre Art ändert.
  /// Ist sie noch offen, kann ein früherer Haken jetzt zu ihr gehören.
  Future<Eckdatenfolge> _fuehreHakenMit(
    NebenkosteneckdatenZeile alt,
    NebenkosteneckdatenZeile neu,
  ) async {
    await _fuehrePruefhakenMitIn(_db, alt, neu);
    final nachher = schluesselDerPruefung(neu);
    return neu.erledigtAm == null &&
            nachher != null &&
            nachher != schluesselDerPruefung(alt) &&
            await altenHakenUebernehmenIn(_db, eckdatenId: neu.id, neu: nachher)
        ? Eckdatenfolge.hakenUebernommen
        : Eckdatenfolge.gespeichert;
  }

  /// Legt eine Kostenart der Abrechnung [eckdatenId] an oder ändert die mit [id]
  /// und ergibt ihre Nummer. Wirft [StateError], wenn es diese dort nicht gibt.
  Future<int> speicherePosition(
    NebenkostenpositionenCompanion daten, {
    required int eckdatenId,
    int? id,
  }) async {
    return _db.transaction(() async {
      await eckdatenSichernIn(_db, eckdatenId);
      NebenkostenpositionZeile? bisher;
      if (id != null) {
        final vorhanden = await _positionenVon(_db, eckdatenId);
        bisher = vorhanden.where((p) => p.id == id).firstOrNull;
        if (bisher == null) {
          throw StateError('Diese Kostenart gibt es in der Abrechnung nicht mehr.');
        }
      }
      final neu =
          _gepruefteKostenart(daten, bisher).copyWith(eckdatenId: Value(eckdatenId));
      if (id == null) return _db.into(_db.nebenkostenpositionen).insert(neu);
      await (_db.update(_db.nebenkostenpositionen)..where((p) => p.id.equals(id))).write(neu);
      return id;
    });
  }

  Future<void> loeschePosition(int id) =>
      (_db.delete(_db.nebenkostenpositionen)..where((p) => p.id.equals(id))).go();

  // ---- Löschen ----

  /// Die Zeile [id], lesbar oder nicht; `null`, wenn es zur ersten Abrechnung nur
  /// Kostenarten gibt. Wirft [AbrechnungFehlt], wenn es sie gar nicht gibt.
  Future<Eckdatenzeile?> _zeileZumLoeschen(int id) async {
    final alle = await _eckdatenzeilen(_db).get();
    final zeile = alle.where((a) => a.id == id).firstOrNull;
    // Wirft für jede andere Nummer als die erste ohne Zeile.
    if (zeile == null) await vorhandeneEckdatenIn(_db, id);
    return zeile;
  }

  /// Was vor dem Löschen der Abrechnung [id] zu nennen ist.
  Future<Loeschangaben> loeschangaben(int id) => _db.transaction(() async {
        final zeile = await _zeileZumLoeschen(id);
        final (:nummer, :lesbar) = _belegnummer(zeile);
        List<SteuerbelegZeile>? belege;
        if (lesbar) {
          try {
            belege = await belegeDerAbrechnung(_db, nummer);
          } catch (_) {
            // Das Löschen geht auch ohne die Belege; der Dialog nennt es.
          }
        }
        final alle = await _eckdatenzeilen(_db).get();
        final posten = await (_db.selectOnly(_db.abrechnungen)
              ..addColumns([_db.abrechnungen.id])
              ..where(_postenAus(id)))
            .get();
        return (
          kostenarten: await _anzahlPositionen(_db, _gehoertZu(_db, id)),
          belegeLesbar: belege != null,
          belege: belege?.length ?? 0,
          belegsumme: _summe(belege ?? const []),
          hatPosten: posten.isNotEmpty,
          berichtigtId: berichtigteKette(id, _verweise(alle)).firstOrNull,
          hatNachfolger: _istErsetzt(id, alle),
        );
      });

  /// Löscht die Abrechnung [id] mit ihren Kostenarten, auch eine nicht lesbare;
  /// mit [belegeMitloeschen] auch ihre Steuerbelege. Was sie berichtigt hat,
  /// berichtigt danach ihre Nachfolgerin. Haken bleiben im Verlauf; der an der
  /// Prüfung der ersten trägt danach ihre Nummer.
  Future<void> loescheAbrechnung(int id, {bool belegeMitloeschen = false}) =>
      _db.transaction(() async {
        final zeile = await _zeileZumLoeschen(id);
        // Der Haken der ersten trägt keine Kennung. Ohne ihre Nummer gälte er
        // danach als früherer Haken, und eine andere Abrechnung mit demselben Tag
        // übernähme ihn.
        if (zeile case LesbareEckdaten(zeile: final e)) {
          final schluessel = schluesselDerPruefung(e);
          if (schluessel != null && schluessel.kennung.isEmpty) {
            await hakenUmhaengenIn(
              _db,
              schluessel,
              (art: schluessel.art, kennung: '$id', anlass: schluessel.anlass),
            );
          }
        }
        // Danach wäre nicht mehr bekannt, dass es diese Nummer gab.
        await _db.setzeEinstellung(
          Einstellung.nebenkostenHoechsteNr,
          '${await _hoechsteNummer(_db)}',
        );
        if (belegeMitloeschen) {
          final (:nummer, :lesbar) = _belegnummer(zeile);
          if (!lesbar) {
            throw StateError('Welche Steuerbelege zu der Abrechnung gehören, ist nicht lesbar.');
          }
          await _loescheBelege(_db, nummer);
        }
        // Mit geleertem Verweis zählten sonst zwei Fassungen derselben Kette.
        final berichtigt = _berichtigtId(zeile);
        await (_db.update(_db.nebenkosteneckdaten)..where((e) => e.berichtigtId.equals(id)))
            .write(NebenkosteneckdatenCompanion(
          berichtigtId: Value(berichtigt == id ? null : berichtigt),
        ));
        // Nannten sich zwei gegenseitig, nennt die übrige jetzt sich selbst.
        if (berichtigt != null) {
          await (_db.update(_db.nebenkosteneckdaten)
                ..where((e) => e.id.equals(berichtigt) & e.berichtigtId.equals(berichtigt)))
              .write(const NebenkosteneckdatenCompanion(berichtigtId: Value(null)));
        }
        await (_db.update(_db.abrechnungen)..where((_) => _postenAus(id)))
            .write(const AbrechnungenCompanion(
          herkunft: Value(null),
          herkunftKennung: Value(null),
          herkunftBetrag: Value(null),
          herkunftFaelligAm: Value(null),
        ));
        await (_db.delete(_db.nebenkostenpositionen)..where((_) => _gehoertZu(_db, id))).go();
        await (_db.delete(_db.nebenkosteneckdaten)..where((e) => e.id.equals(id))).go();
      });

  Expression<bool> _postenAus(int id) =>
      _db.abrechnungen.herkunft.equals(belegherkunftNebenkosten) &
      _db.abrechnungen.herkunftKennung.equals('$id');

  // ---- § 35a ----

  /// Hält die [betraege] nach § 35a der Abrechnung [eckdatenId] als Steuerbelege
  /// für [steuerjahr] fest: je Art mit einem Betrag über 0 € einen, datiert auf
  /// den Tag, an dem das Steuerjahr hängt, ohne ihn auf [am]. Ergibt die Zahl der
  /// Belege; 0, wenn es keine Beträge gibt oder schon festgehalten ist.
  ///
  /// Mit [ersetzen] verschwinden vorher die Belege jeder Fassung, die diese
  /// unmittelbar oder über Stufen berichtigt. Ist eine andere Fassung
  /// festgehalten, wirft es [AndereFassungFestgehalten], und nichts ändert sich:
  /// Sonst zählten die Beträge doppelt. Das gilt ohne [ersetzen] für jede andere,
  /// mit [ersetzen] für jede, die nicht vor dieser liegt – eine spätere oder eine
  /// zweite Berichtigung derselben Abrechnung.
  Future<int> halteParagraf35aFest({
    required int eckdatenId,
    required int steuerjahr,
    required List<Paragraf35aBetrag> betraege,
    required DateTime am,
    bool ersetzen = false,
  }) =>
      _db.transaction(() async {
        final e = await eckdatenSichernIn(_db, eckdatenId);
        if (_aufCent(betraege).isEmpty || e.paragraf35aFestgehaltenAm != null) return 0;
        final alle = await _eckdatenzeilen(_db).get();
        final verweise = _verweise(alle);
        final zuErsetzen = ersetzen ? berichtigteKette(eckdatenId, verweise) : const <int>[];
        final uebrige = [
          for (final id in _andereFassungen(eckdatenId, verweise))
            if (!zuErsetzen.contains(id)) id,
        ];
        if (await _istFestgehalten(_db, uebrige)) throw const AndereFassungFestgehalten();
        for (final id in zuErsetzen) {
          final frueher = alle.where((a) => a.id == id).firstOrNull;
          if (frueher == null) continue;
          final (:nummer, :lesbar) = _belegnummer(frueher);
          // Ihre Belege blieben sonst neben den neuen stehen.
          if (!lesbar) {
            throw StateError('Die Belege der ursprünglichen Abrechnung sind nicht lesbar.');
          }
          await _loescheBelege(_db, nummer);
          await _schreibe(_db, id, _nichtFestgehalten);
        }
        return _halteParagraf35aFestIn(
          _db,
          e,
          steuerjahr: steuerjahr,
          betraege: betraege,
          am: am,
        );
      });

  /// Löscht die festgehaltenen Belege der Abrechnung [eckdatenId], auch
  /// geänderte; danach gelten wieder die Beträge der Abrechnung selbst. Belege
  /// anderer Abrechnungen bleiben.
  Future<void> loeseParagraf35a(int eckdatenId) => _db.transaction(() async {
        final e = await vorhandeneEckdatenIn(_db, eckdatenId);
        if (e == null) return;
        await _loescheBelege(_db, e.abrechnungNr);
        await _schreibe(_db, eckdatenId, _nichtFestgehalten);
      });

  // ---- Einwendung ----

  /// Hält eine Einwendung gegen die Abrechnung [eckdatenId] fest; mit [einsicht]
  /// auch beide Tage der Belegeinsicht. Das gibt es nur bei einer gemieteten
  /// Wohnung.
  Future<void> halteEinwendungFest({
    required int eckdatenId,
    required DateTime am,
    String notiz = '',
    Einsicht? einsicht,
  }) =>
      _db.transaction(() async {
        final e = await eckdatenSichernIn(_db, eckdatenId);
        if (Wohnform.von(e.wohnform) != Wohnform.miete) {
          throw ArgumentError.value(eckdatenId, 'eckdatenId', 'Die Wohnung ist nicht gemietet');
        }
        await _schreibe(
          _db,
          eckdatenId,
          mitEinsicht(
            NebenkosteneckdatenCompanion(
              einwendungAm: Value(nurDatum(am)),
              einwendungNotiz: notizOderLeer(notiz),
            ),
            einsicht,
          ),
        );
      });

  Future<void> entferneEinwendung(int eckdatenId) => _db.transaction(() async {
        if (await vorhandeneEckdatenIn(_db, eckdatenId) == null) return;
        await _schreibe(
          _db,
          eckdatenId,
          const NebenkosteneckdatenCompanion(
            einwendungAm: Value(null),
            einwendungNotiz: Value(null),
          ),
        );
      });
}

const _nichtFestgehalten = NebenkosteneckdatenCompanion(paragraf35aFestgehaltenAm: Value(null));

double _summe(List<SteuerbelegZeile> belege) =>
    round(belege.fold<double>(0, (summe, b) => summe + b.betrag), 2);

/// Unter welcher Nummer die Belege der Abrechnung stehen, und ob das bekannt ist.
({int? nummer, bool lesbar}) _belegnummer(Eckdatenzeile? zeile) => switch (zeile) {
      null => (nummer: null, lesbar: true),
      LesbareEckdaten(:final zeile) => (nummer: zeile.abrechnungNr, lesbar: true),
      UnlesbareEckdaten(:final abrechnungNr, :final nummerLesbar) => (
          nummer: abrechnungNr,
          lesbar: nummerLesbar,
        ),
    };
