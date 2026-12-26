import 'package:drift/drift.dart';

import 'buchungen_repository.dart' show Buchungswirkung, buchungswirkung;
import 'db/datenbank.dart';
import 'nebenkosten_repository.dart' show belegherkunftNebenkosten;
import 'vertraege_repository.dart' show zahlungsartVertrag;

/// Werte von [Steuerbelege.herkunft] für Belege aus einer Buchung des
/// Haushaltsbuchs und aus einer Vertragszahlung.
const belegherkunftBuchung = 'buchung';
const belegherkunftZahlung = 'zahlung';

/// Ob der [beleg] heute zu seiner Buchung ([belegherkunftBuchung]) oder zu
/// seiner Zahlung ([belegherkunftZahlung]) gehört; `null` heißt „zu keiner“.
/// [buchung] und [zahlung] sind die Zeilen, die seine Nummern nennen, oder
/// `null`, wenn es sie nicht gibt.
///
/// Eine Buchung zählt, solange sie keine Umbuchung ist, eine Zahlung, solange
/// sie eine Vertragszahlung ist; sind beide da, gewinnt die Buchung. Jeder
/// andere Verweis geht ins Leere und bindet den Beleg nicht – er entsteht, wenn
/// etwas die Quelle löscht, ohne den Beleg zu kennen. Ein Beleg aus der
/// Nebenkostenabrechnung gehört nie zu einer Buchung oder Zahlung.
///
/// Was in der Spalte `herkunft` sonst steht, entscheidet nicht.
String? lebendeBelegherkunft(
  SteuerbelegZeile beleg, {
  required BuchungZeile? buchung,
  required ZahlungZeile? zahlung,
}) {
  if (beleg.herkunft == belegherkunftNebenkosten) return null;
  if (buchung != null && buchungswirkung(buchung.typ) != Buchungswirkung.neutral) {
    return belegherkunftBuchung;
  }
  if (zahlung != null && zahlung.zahlungsart == zahlungsartVertrag) return belegherkunftZahlung;
  return null;
}

/// So viele Nummern stehen höchstens in einer Abfrage; SQLite begrenzt die
/// Zahl der Werte je Anweisung.
const _blockgroesse = 500;

/// Löst die Verbindung aller Steuerbelege zu den genannten [buchungen] und
/// [zahlungen]; die Belege bleiben und zählen weiter. Liefert die Zahl der
/// betroffenen Belege.
///
/// Öffnet keine eigene Transaktion: Der Aufrufer ruft es in seiner auf, bevor
/// er die Quelle löscht oder umwandelt.
Future<int> loeseBelegeIn(
  AppDatenbank db, {
  Iterable<int> buchungen = const [],
  Iterable<int> zahlungen = const [],
}) async {
  final quellen = (buchungen: buchungen.toSet(), zahlungen: zahlungen.toSet());
  final belege = await _belegeZu(db, quellen);
  await _loese(db, belege, quellen);
  return belege.length;
}

/// Löscht die Steuerbelege zu den genannten [buchungen] und [zahlungen].
/// Belege aus der Nebenkostenabrechnung löscht es nie, es löst sie nur.
/// Liefert die Zahl der betroffenen Belege, gelöschte und gelöste.
///
/// Öffnet wie [loeseBelegeIn] keine eigene Transaktion.
Future<int> loescheBelegeZuIn(
  AppDatenbank db, {
  Iterable<int> buchungen = const [],
  Iterable<int> zahlungen = const [],
}) async {
  final quellen = (buchungen: buchungen.toSet(), zahlungen: zahlungen.toSet());
  final belege = await _belegeZu(db, quellen);
  final loeschbar = [
    for (final b in belege)
      if (b.herkunft != belegherkunftNebenkosten) b.id,
  ];
  for (final block in _bloecke(loeschbar)) {
    await (db.delete(db.steuerbelege)..where((b) => b.id.isIn(block))).go();
  }
  await _loese(db, belege.where((b) => b.herkunft == belegherkunftNebenkosten), quellen);
  return belege.length;
}

typedef _Quellen = ({Set<int> buchungen, Set<int> zahlungen});

/// Alle Belege, die eine der [quellen] nennen, jeder einmal.
Future<List<SteuerbelegZeile>> _belegeZu(AppDatenbank db, _Quellen quellen) async {
  final belege = <int, SteuerbelegZeile>{};
  Future<void> sammle(
    Set<int> nummern,
    GeneratedColumn<int> Function($SteuerbelegeTable b) spalte,
  ) async {
    for (final block in _bloecke(nummern.toList())) {
      final treffer =
          await (db.select(db.steuerbelege)..where((b) => spalte(b).isIn(block))).get();
      for (final b in treffer) {
        belege[b.id] = b;
      }
    }
  }

  await sammle(quellen.buchungen, (b) => b.buchungId);
  await sammle(quellen.zahlungen, (b) => b.zahlungId);
  return belege.values.toList();
}

/// Leert an allen [belege] die Nummern der [quellen]. Die Herkunft geht mit,
/// wenn sie Buchung oder Zahlung heißt und keine Nummer übrig bleibt; „aus der
/// Nebenkostenabrechnung“ bleibt immer stehen.
Future<void> _loese(
  AppDatenbank db,
  Iterable<SteuerbelegZeile> belege,
  _Quellen quellen,
) async {
  for (final b in belege) {
    final buchungId = quellen.buchungen.contains(b.buchungId) ? null : b.buchungId;
    final zahlungId = quellen.zahlungen.contains(b.zahlungId) ? null : b.zahlungId;
    final ausZahlung = b.herkunft == belegherkunftBuchung || b.herkunft == belegherkunftZahlung;
    final herkunftLeeren = ausZahlung && buchungId == null && zahlungId == null;
    await (db.update(db.steuerbelege)..where((x) => x.id.equals(b.id))).write(
      SteuerbelegeCompanion(
        buchungId: Value(buchungId),
        zahlungId: Value(zahlungId),
        herkunft: herkunftLeeren ? const Value(null) : const Value.absent(),
      ),
    );
  }
}

/// [nummern] in Stücken von höchstens [_blockgroesse].
Iterable<List<int>> _bloecke(List<int> nummern) sync* {
  for (var von = 0; von < nummern.length; von += _blockgroesse) {
    final bis = von + _blockgroesse;
    yield nummern.sublist(von, bis < nummern.length ? bis : nummern.length);
  }
}
