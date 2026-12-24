import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/steuer/abgabe.dart';
import '../domain/steuer/erklaerung.dart';
import '../domain/steuer/steuerposten.dart';
import '../domain/termine/termine.dart';
import 'db/datenbank.dart';
import 'steuer_repository.dart' show centbetrag;

/// So meldet das Repository einen Posten, den es nicht (mehr) gibt.
const _gibtEsNicht = 'Den einmaligen Posten gibt es nicht mehr.';

/// Lesen und Ändern der einmaligen Posten des Jahresplans. Ob ein Posten
/// bezahlt ist, steht nur hier am Posten – nie im Verlauf der erledigten
/// Termine. Erst wenn ein bezahlter Posten zu einem Steuerbescheid gelöscht
/// wird, hält der Verlauf die Zahlung fest, siehe [loeschen].
class AbrechnungenRepository {
  AbrechnungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle Abrechnungen nach Fälligkeit; solche ohne Datum zuerst.
  Stream<List<AbrechnungZeile>> beobachteAbrechnungen() => (_db.select(_db.abrechnungen)
        ..orderBy([
          (a) => OrderingTerm(expression: a.faelligAm),
          (a) => OrderingTerm(expression: a.id),
        ]))
      .watch();

  /// Legt eine Abrechnung an oder ändert die mit [id]; gibt ihre Nummer
  /// zurück.
  ///
  /// Ein tatsächlicher Betrag gehört zu einem Tag „bezahlt am“: Kommt er ohne
  /// diesen Tag, gibt es einen [ArgumentError]; wird der Tag geleert, fällt
  /// der Betrag mit. Auch ein Betrag, der keine endliche Zahl ist, ergibt einen
  /// [ArgumentError]. Was nicht mitkommt, bleibt stehen. Gibt es die
  /// Abrechnung [id] nicht (mehr), wirft es [StateError] und schreibt nichts.
  Future<int> speichern(AbrechnungenCompanion daten, {int? id}) async {
    daten = _geprueft(daten);
    if (id == null) return _db.into(_db.abrechnungen).insert(daten);
    final geaendert =
        await (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(daten);
    if (geaendert == 0) throw StateError(_gibtEsNicht);
    return id;
  }

  static AbrechnungenCompanion _geprueft(AbrechnungenCompanion daten) {
    if (daten.betrag.present) _pruefeEndlich(daten.betrag.value, 'betrag');
    final ist = daten.istBetrag;
    final bezahlt = daten.bezahltAm;
    if (ist.present && ist.value != null) {
      _pruefeEndlich(ist.value!, 'istBetrag');
      if (!bezahlt.present || bezahlt.value == null) {
        throw ArgumentError('Ein tatsächlicher Betrag braucht „bezahlt am“.');
      }
    }
    if (bezahlt.present && bezahlt.value == null) {
      return daten.copyWith(istBetrag: const Value(null));
    }
    return daten;
  }

  /// Prüft nur: Gespeichert wird der Betrag, wie er kommt, denn Prognosen
  /// tragen mehr als zwei Nachkommastellen.
  static void _pruefeEndlich(double betrag, String name) => centbetrag(betrag, name);

  /// Hält fest, dass der Posten [id] am [bezahltAm] bezahlt bzw.
  /// gutgeschrieben wurde, mit [istBetrag] als tatsächlichem Betrag; ohne ihn
  /// gilt der geplante, und ein früher festgehaltener fällt weg. Wirft
  /// [StateError], wenn es den Posten nicht gibt.
  Future<void> alsBezahltAbhaken(int id, {required DateTime bezahltAm, double? istBetrag}) async {
    if (istBetrag != null) _pruefeEndlich(istBetrag, 'istBetrag');
    final geaendert = await (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(
      AbrechnungenCompanion(
        bezahltAm: Value(nurDatum(bezahltAm)),
        istBetrag: Value(istBetrag),
      ),
    );
    if (geaendert == 0) throw StateError(_gibtEsNicht);
  }

  /// Nimmt „bezahlt am“ und den tatsächlichen Betrag am Posten [id] zurück und
  /// gibt die Zeile von vorher zurück; `null`, wenn es ihn nicht gibt.
  Future<AbrechnungZeile?> bezahltZuruecknehmen(int id) => _db.transaction(() async {
        final vorher = await (_db.select(_db.abrechnungen)..where((a) => a.id.equals(id)))
            .getSingleOrNull();
        if (vorher == null) return null;
        await (_db.update(_db.abrechnungen)..where((a) => a.id.equals(id))).write(
          const AbrechnungenCompanion(bezahltAm: Value(null), istBetrag: Value(null)),
        );
        return vorher;
      });

  /// Trägt [neue] in einem Zug ein; gelöscht oder geändert wird nichts.
  /// Scheitert eine Zeile, entsteht keine. Gibt die Zahl der eingetragenen
  /// Abrechnungen zurück. Übernommene Posten sind nie bezahlt: Eine Zeile mit
  /// „bezahlt am“ oder tatsächlichem Betrag ergibt einen [ArgumentError], ebenso
  /// ein Betrag, der keine endliche Zahl ist, und es wird nichts eingetragen.
  Future<int> uebernehmen(List<AbrechnungenCompanion> neue) async {
    for (final abrechnung in neue) {
      if ((abrechnung.bezahltAm.present && abrechnung.bezahltAm.value != null) ||
          (abrechnung.istBetrag.present && abrechnung.istBetrag.value != null)) {
        throw ArgumentError('Übernommene Posten sind nie bezahlt.');
      }
      if (abrechnung.betrag.present) _pruefeEndlich(abrechnung.betrag.value, 'betrag');
    }
    return _db.transaction(() async {
      for (final abrechnung in neue) {
        await _db.into(_db.abrechnungen).insert(abrechnung);
      }
      return neue.length;
    });
  }

  /// Löscht den Posten [id] und leert im selben Zug den Verweis der
  /// Steuererklärung, zu deren Bescheid er gehört; der Bescheid bleibt.
  ///
  /// War damit eine Nachzahlung bezahlt, hält ein Haken an ihrem Termin die
  /// Zahlung fest: Ohne den Posten wüsste die App nichts mehr davon und
  /// erinnerte an eine längst bezahlte Nachzahlung. Ein vorhandener Haken
  /// bleibt, wie er ist.
  Future<void> loeschen(int id) => _db.transaction(() async {
        final posten = await (_db.select(_db.abrechnungen)..where((a) => a.id.equals(id)))
            .getSingleOrNull();
        final erklaerungen =
            await (_db.select(_db.steuererklaerungen)..where((e) => e.abrechnungId.equals(id)))
                .get();
        if (posten != null) {
          for (final erklaerung in erklaerungen) {
            await _haltZahlungFest(posten, erklaerung);
          }
        }
        await (_db.update(_db.steuererklaerungen)..where((e) => e.abrechnungId.equals(id)))
            .write(const SteuererklaerungenCompanion(abrechnungId: Value(null)));
        await (_db.delete(_db.abrechnungen)..where((a) => a.id.equals(id))).go();
      });

  /// Trägt den Haken an der Steuernachzahlung ein, wenn der bezahlte [posten]
  /// die Nachzahlung laut Bescheid der [erklaerung] deckt. Für Jahre ohne
  /// Steuertermine entsteht keiner. Ohne eigenen Zug.
  Future<void> _haltZahlungFest(AbrechnungZeile posten, SteuererklaerungZeile erklaerung) async {
    final bezahltAm = posten.bezahltAm;
    final bescheidVom = erklaerung.bescheidVom;
    final ergebnis = erklaerung.bescheidErgebnis;
    final person = personAusText(erklaerung.person);
    if (bezahltAm == null ||
        bescheidVom == null ||
        ergebnis == null ||
        person == null ||
        erklaerung.steuerjahr < ersterSteuerjahrMitTerminen) {
      return;
    }
    // Mit einem solchen Betrag lässt sich nicht rechnen; löschen lässt sich der
    // Posten trotzdem.
    if (![ergebnis, posten.betrag, posten.istBetrag ?? 0.0].every((b) => (b * 100).isFinite)) {
      return;
    }
    final zahltag = zahlungsfrist(
      ergebnis: ergebnis,
      einspruchsende: einspruchsende(bekanntgabe(bescheidVom, zugangAm: erklaerung.zugangAm)),
      zahlbarBis: erklaerung.zahlbarBis,
    );
    if (zahltag == null ||
        !postenDecktNachzahlung(
          ergebnis: ergebnis,
          zahltag: zahltag,
          betrag: posten.betrag,
          istBetrag: posten.istBetrag,
          bezahltAm: bezahltAm,
          faelligAm: posten.faelligAm,
          beruecksichtigen: posten.beruecksichtigen,
          // Als früher erledigt gilt nur ein Posten ohne „bezahlt am“.
          frueher: false,
        )) {
      return;
    }
    final t = _db.erledigteTermine;
    await _db.into(t).insert(
          ErledigteTermineCompanion.insert(
            art: Terminart.steuernachzahlung.name,
            kennung: Value(erklaerungskennung((steuerjahr: erklaerung.steuerjahr, person: person))),
            anlass: Value(anlassText(bescheidVom)),
            erledigtAm: nurDatum(bezahltAm),
            bezeichnung: posten.name,
            bereich: Terminart.steuernachzahlung.quelle.bereich,
          ),
          onConflict: DoNothing(target: [t.art, t.kennung, t.anlass]),
        );
  }
}
