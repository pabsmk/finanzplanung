import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/steuer/erklaerung.dart' show personAusText;
import '../domain/steuer/steuerbelege.dart' show Belegperson;
import '../domain/steuer/vorauszahlungen.dart';
import 'db/datenbank.dart';
import 'steuer_repository.dart' show centbetrag;

/// Was sich an einer Rate bearbeiten lässt. Der Tag der Zahlung gehört nicht
/// dazu.
class Ratenangaben {
  const Ratenangaben({
    required this.steuerjahr,
    required this.person,
    required this.faelligAm,
    required this.betraege,
    this.ausgabeId,
    this.notiz = '',
  });

  final int steuerjahr;
  final Belegperson person;

  /// Der Tag aus dem Bescheid, nie der verschobene Werktag.
  final DateTime faelligAm;
  final Steuerbetraege betraege;
  final int? ausgabeId;
  final String notiz;
}

/// Eine neue Rate; [bezahltAm] nur, wenn sie schon gezahlt ist.
typedef NeueRate = ({Ratenangaben angaben, DateTime? bezahltAm});

/// Für dasselbe Steuerjahr, dieselbe Person und denselben Tag gibt es schon
/// eine Rate.
class RateVorhanden implements Exception {
  const RateVorhanden(this.raten);

  /// Die vorhandenen Raten nach Zahltag und Nummer. Stehen zwei gleiche in einer
  /// Eingabe, ist auch die erste davon dabei, noch ohne gespeicherte Nummer (0).
  final List<Vorauszahlung> raten;

  @override
  String toString() => 'Für diesen Tag gibt es schon eine Rate.';
}

/// Die Rate, die sich ändern soll, gibt es nicht (mehr).
class VorauszahlungFehlt implements Exception {
  const VorauszahlungFehlt();

  @override
  String toString() => 'Diese Vorauszahlung gibt es nicht mehr.';
}

/// Die Ausgabe, die einer Rate zugeordnet werden soll, gibt es nicht (mehr).
class AusgabeFehlt implements Exception {
  const AusgabeFehlt();

  @override
  String toString() => 'Die zugeordnete Ausgabe gibt es nicht mehr.';
}

/// Die Vorauszahlungen ans Finanzamt.
///
/// Jeder Vorgang ist ein Zug: Scheitert ein Teil, bleibt alles wie vorher. Ob
/// eine Rate bezahlt ist, steht nur hier an der Rate, nie im Verlauf der
/// erledigten Termine. Dass ein Tag der Zahlung nicht in der Zukunft liegt, prüft
/// der Dialog.
class VorauszahlungenRepository {
  VorauszahlungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle gespeicherten Raten nach dem Tag aus dem Bescheid, dann nach Nummer.
  Stream<List<SteuervorauszahlungZeile>> beobachte() => (_db.select(_db.steuervorauszahlungen)
        ..orderBy([
          (r) => OrderingTerm(expression: r.faelligAm),
          (r) => OrderingTerm(expression: r.id),
        ]))
      .watch();

  /// Legt alle [raten] an oder keine und gibt ihre Nummern zurück.
  ///
  /// Ein negativer oder nicht endlicher Betrag ergibt einen [ArgumentError].
  /// Wirft [AusgabeFehlt] und, ohne [auchDoppelte], [RateVorhanden] – auch wenn
  /// zwei der [raten] gleich sind.
  Future<List<int>> anlegen(List<NeueRate> raten, {bool auchDoppelte = false}) =>
      _db.transaction(() async {
        final zeilen = [
          for (final r in raten)
            _spalten(r.angaben).copyWith(bezahltAm: Value(_tag(r.bezahltAm))),
        ];
        for (final ausgabe in {for (final r in raten) ?r.angaben.ausgabeId}) {
          await _pruefeAusgabe(ausgabe);
        }
        if (!auchDoppelte) {
          final gespeichert = await _alle();
          final neue = [for (final r in raten) _ungespeichert(r)];
          final doppelt = <Vorauszahlung>{
            for (final (i, r) in raten.indexed) ...[
              ..._gleiche(gespeichert, r.angaben),
              ..._gleiche(neue.take(i), r.angaben).take(1),
            ],
          };
          if (doppelt.isNotEmpty) throw RateVorhanden(ratenSortiert(doppelt));
        }
        return [
          for (final zeile in zeilen) await _db.into(_db.steuervorauszahlungen).insert(zeile),
        ];
      });

  /// Schreibt die [angaben] der Rate [id]; ein eingetragener Tag der Zahlung
  /// bleibt stehen.
  ///
  /// Wirft [VorauszahlungFehlt] und [AusgabeFehlt]; eine Ausgabe, die schon
  /// vorher zugeordnet war, darf inzwischen fehlen. Sonst wie [anlegen]; nach
  /// einer gleichen Rate wird aber nur gesucht, wenn sich Steuerjahr, Person
  /// oder Tag ändern – eine schon bestätigte braucht keine zweite Bestätigung.
  Future<void> aendern(int id, Ratenangaben angaben, {bool auchDoppelte = false}) =>
      _db.transaction(() async {
        final spalten = _spalten(angaben);
        final bisher = await _zeile(id);
        final ausgabe = angaben.ausgabeId;
        if (ausgabe != null && ausgabe != bisher.ausgabeId) await _pruefeAusgabe(ausgabe);
        if (!auchDoppelte && !_unverschoben(bisher, angaben)) {
          final doppelt = _gleiche(await _alle(), angaben, ausser: id);
          if (doppelt.isNotEmpty) throw RateVorhanden(doppelt);
        }
        await _schreibe([id], spalten);
      });

  /// Löscht die Rate [id]; fehlt sie schon, geschieht nichts.
  Future<void> loeschen(int id) => _db.transaction(() async {
        await (_db.delete(_db.steuervorauszahlungen)..where((r) => r.id.equals(id))).go();
      });

  /// Trägt [am] als Tag der Zahlung ein, auch über einen früheren hinweg. Wirft
  /// [VorauszahlungFehlt].
  Future<void> bezahltSetzen(int id, DateTime am) => _db.transaction(() async {
        await _zeile(id);
        await _schreibe([id], SteuervorauszahlungenCompanion(bezahltAm: Value(nurDatum(am))));
      });

  /// Macht die Rate [id] wieder offen und gibt den Tag der Zahlung von vorher
  /// zurück. Wirft [VorauszahlungFehlt].
  Future<DateTime?> bezahltZuruecknehmen(int id) => _db.transaction(() async {
        final vorher = (await _zeile(id)).bezahltAm;
        await _schreibe([id], const SteuervorauszahlungenCompanion(bezahltAm: Value(null)));
        return vorher;
      });

  /// Ordnet allen Raten [ids] die Ausgabe [ausgabeId] zu, mit `null` keine
  /// mehr. Wirft [VorauszahlungFehlt], wenn eine davon fehlt, und [AusgabeFehlt];
  /// dann ändert sich keine.
  Future<void> ausgabeZuordnen(List<int> ids, int? ausgabeId) => _db.transaction(() async {
        final zeilen = [for (final id in ids) await _zeile(id)];
        if (ausgabeId != null && zeilen.any((z) => z.ausgabeId != ausgabeId)) {
          await _pruefeAusgabe(ausgabeId);
        }
        await _schreibe(ids, SteuervorauszahlungenCompanion(ausgabeId: Value(ausgabeId)));
      });

  // Die Hilfen öffnen keinen eigenen Zug; sie laufen in dem der öffentlichen
  // Methode, die sie ruft.

  Future<SteuervorauszahlungZeile> _zeile(int id) async =>
      await (_db.select(_db.steuervorauszahlungen)..where((r) => r.id.equals(id)))
          .getSingleOrNull() ??
      (throw const VorauszahlungFehlt());

  /// Ob [angaben] Steuerjahr, Person und Tag der gespeicherten Rate lassen.
  bool _unverschoben(SteuervorauszahlungZeile bisher, Ratenangaben angaben) {
    final rate = vorauszahlungAus(bisher);
    return rate != null &&
        rate.steuerjahr == angaben.steuerjahr &&
        rate.person == angaben.person &&
        nurDatum(rate.faelligAm) == nurDatum(angaben.faelligAm);
  }

  Future<List<Vorauszahlung>> _alle() async => [
        for (final z in await _db.select(_db.steuervorauszahlungen).get()) ?vorauszahlungAus(z),
      ];

  Future<void> _pruefeAusgabe(int id) async {
    final ausgabe =
        await (_db.select(_db.ausgaben)..where((a) => a.id.equals(id))).getSingleOrNull();
    if (ausgabe == null) throw const AusgabeFehlt();
  }

  Future<void> _schreibe(List<int> ids, SteuervorauszahlungenCompanion werte) =>
      (_db.update(_db.steuervorauszahlungen)..where((r) => r.id.isIn(ids))).write(werte);

  static List<Vorauszahlung> _gleiche(
    Iterable<Vorauszahlung> raten,
    Ratenangaben angaben, {
    int? ausser,
  }) =>
      gleicheRaten(
        raten,
        steuerjahr: angaben.steuerjahr,
        person: angaben.person,
        faelligAm: angaben.faelligAm,
        ausser: ausser,
      );

  static Vorauszahlung _ungespeichert(NeueRate r) => Vorauszahlung(
        id: 0,
        steuerjahr: r.angaben.steuerjahr,
        person: r.angaben.person,
        faelligAm: nurDatum(r.angaben.faelligAm),
        betraege: r.angaben.betraege,
        bezahltAm: _tag(r.bezahltAm),
        ausgabeId: r.angaben.ausgabeId,
        notiz: r.angaben.notiz.trim(),
      );

  /// Alle Spalten außer dem Tag der Zahlung.
  static SteuervorauszahlungenCompanion _spalten(Ratenangaben a) => SteuervorauszahlungenCompanion(
        steuerjahr: Value(a.steuerjahr),
        person: Value(a.person.bezeichnung),
        faelligAm: Value(nurDatum(a.faelligAm)),
        einkommensteuer: Value(_betrag(a.betraege.einkommensteuer, 'einkommensteuer')),
        soli: Value(_betrag(a.betraege.soli, 'soli')),
        kirchensteuer: Value(_betrag(a.betraege.kirchensteuer, 'kirchensteuer')),
        ausgabeId: Value(a.ausgabeId),
        notiz: Value(a.notiz.trim()),
      );

  static double _betrag(double betrag, String name) {
    final cent = centbetrag(betrag, name);
    if (cent < 0) {
      throw ArgumentError.value(betrag, name, 'Der Betrag darf nicht negativ sein.');
    }
    return cent;
  }

  static DateTime? _tag(DateTime? tag) => tag == null ? null : nurDatum(tag);
}

/// Die Rate zu einer gespeicherten Zeile; `null` bei einer unbekannten Person –
/// so eine Zeile zählt wie keine.
Vorauszahlung? vorauszahlungAus(SteuervorauszahlungZeile z) {
  final person = personAusText(z.person);
  if (person == null) return null;
  return Vorauszahlung(
    id: z.id,
    steuerjahr: z.steuerjahr,
    person: person,
    faelligAm: z.faelligAm,
    betraege: (
      einkommensteuer: z.einkommensteuer,
      soli: z.soli,
      kirchensteuer: z.kirchensteuer,
    ),
    bezahltAm: z.bezahltAm,
    ausgabeId: z.ausgabeId,
    notiz: z.notiz,
  );
}
