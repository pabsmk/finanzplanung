import 'package:drift/drift.dart';

import 'belegverweise.dart';
import 'db/datenbank.dart';
import 'konten_repository.dart' show bestandskontoIdLesen;
import '../domain/haushaltsbuch/istsummen.dart' show Buchung;
import '../domain/konten/konten.dart' show kontoVon;
import '../domain/konten/kontostand.dart';

/// Werte von [Buchungen.typ]. Die feste Liste `buchungstypen` der Listenwerte
/// führt nur die beiden Typen der Mappe; die drei weiteren gibt es nur hier.
const buchungstypEinnahme = 'Einnahme';
const buchungstypAusgabe = 'Ausgabe';
const buchungstypErstattung = 'Erstattung';
const buchungstypUmbuchungAbgang = 'Umbuchung (Abgang)';
const buchungstypUmbuchungZugang = 'Umbuchung (Zugang)';

/// Die Typen, die die App kennt, in der Reihenfolge der Typauswahl.
const bekannteBuchungstypen = [
  buchungstypAusgabe,
  buchungstypEinnahme,
  buchungstypErstattung,
  buchungstypUmbuchungAbgang,
  buchungstypUmbuchungZugang,
];

/// Zusätzliche Kategorie für Ausgaben-Buchungen: In der Finanzmappe stehen
/// die Buchungskategorien als Ausgaben-Kategorien, „Kreditraten“ und
/// Einnahmen-Kategorien untereinander.
const buchungskategorieKreditraten = 'Kreditraten';

/// Feste Kategorie jeder Umbuchung – wie „Kreditraten“ in keiner Kategorienliste.
const buchungskategorieUmbuchung = 'Umbuchung';

/// Was eine Buchung in Einnahmen und Ausgaben bewirkt.
enum Buchungswirkung {
  /// „Einnahme“: zählt mit ihrem Betrag in den Einnahmen.
  einnahme,

  /// „Ausgabe“: zählt mit ihrem Betrag in den Ausgaben ihrer Kategorie.
  ausgabe,

  /// „Erstattung“: zählt mit minus ihrem Betrag in den Ausgaben ihrer Kategorie.
  erstattung,

  /// „Umbuchung (Abgang)“ und „Umbuchung (Zugang)“: zählt weder als Einnahme noch als Ausgabe.
  neutral,

  /// Jeder andere Text: zählt wie „Ausgabe“; „Daten prüfen“ meldet ihn.
  unbekannt;

  /// Faktor, mit dem der gespeicherte (positive) Betrag in die Ausgaben eingeht.
  int get ausgabenfaktor => switch (this) {
        Buchungswirkung.ausgabe || Buchungswirkung.unbekannt => 1,
        Buchungswirkung.erstattung => -1,
        Buchungswirkung.einnahme || Buchungswirkung.neutral => 0,
      };

  /// Zählt in den Ausgaben: ausgabe, erstattung, unbekannt („Ausgabenseite“).
  bool get zaehltInAusgaben => ausgabenfaktor != 0;
}

/// Die Wirkung des gespeicherten Typtexts [typ]. Verglichen wird genau
/// (Groß- und Kleinschreibung, Leerzeichen); alles außer den fünf Werten aus
/// [bekannteBuchungstypen] ist [Buchungswirkung.unbekannt].
Buchungswirkung buchungswirkung(String typ) => switch (typ) {
      buchungstypEinnahme => Buchungswirkung.einnahme,
      buchungstypAusgabe => Buchungswirkung.ausgabe,
      buchungstypErstattung => Buchungswirkung.erstattung,
      buchungstypUmbuchungAbgang || buchungstypUmbuchungZugang => Buchungswirkung.neutral,
      _ => Buchungswirkung.unbekannt,
    };

/// Vorzeichen einer Buchung auf ihrem Konto: +1 für 'Einnahme', 'Erstattung'
/// und 'Umbuchung (Zugang)', −1 für alles andere (auch unbekannte Typen).
/// Verglichen wird genau wie bei [buchungswirkung].
int kontovorzeichen(String typ) => switch (typ) {
      buchungstypEinnahme || buchungstypErstattung || buchungstypUmbuchungZugang => 1,
      _ => -1,
    };

/// Die Buchung als Bewegung auf ihrem Konto.
Kontobewegung kontobewegungAusBuchung(BuchungZeile b) =>
    (id: b.id, zahlung: false, datum: b.datum, betrag: b.betrag * kontovorzeichen(b.typ));

/// Die Buchung, wie sie in Ist-Einnahmen und Ist-Ausgaben eingeht; `null` bei
/// einer Umbuchung. Einnahme: (einnahme: true, betrag); Ausgabe und
/// unbekannt: (einnahme: false, betrag); Erstattung: (einnahme: false, −betrag).
Buchung? istbuchung(BuchungZeile b) => switch (buchungswirkung(b.typ)) {
      Buchungswirkung.einnahme => (datum: b.datum, einnahme: true, betrag: b.betrag),
      Buchungswirkung.neutral => null,
      final w => (datum: b.datum, einnahme: false, betrag: b.betrag * w.ausgabenfaktor),
    };

/// Lesen und Ändern der Ist-Buchungen des Haushaltsbuchs.
class BuchungenRepository {
  BuchungenRepository(this._db);

  final AppDatenbank _db;

  /// Alle Buchungen, neueste zuerst.
  Stream<List<BuchungZeile>> beobachteBuchungen() => (_db.select(_db.buchungen)
        ..orderBy([
          (b) => OrderingTerm(expression: b.datum, mode: OrderingMode.desc),
          (b) => OrderingTerm(expression: b.id, mode: OrderingMode.desc),
        ]))
      .watch();

  /// Legt eine Buchung an oder ändert die mit [id].
  ///
  /// Das Konto der Zeile ist [kontoId]; ein Konto in [daten] zählt nicht. Ohne
  /// [kontoId] steht eine neue Buchung beim Konto aus der Umstellung, und eine
  /// geänderte behält ihr Konto – eine alte Zeile mit leerer Kontospalte
  /// bekommt dabei das Konto, zu dem sie ohnehin gehört. Gibt es kein Konto
  /// aus der Umstellung, bleibt die Kontospalte einer neuen Zeile leer. Gibt
  /// es die Zeile [id] nicht (mehr), ändert sich nichts.
  ///
  /// Mit [gegenbuchungAnlegen] entsteht auf dem Gegenkonto aus [daten] die
  /// Umbuchung der Gegenrichtung mit Datum, Beschreibung und Betrag der Zeile;
  /// ohne Gegenkonto in [daten] wirft das, bevor etwas gelesen wird. Hat die
  /// Zeile kein Konto oder ist das Gegenkonto ihr eigenes Konto, entsteht
  /// keine Gegenbuchung.
  ///
  /// [gegenbuchungUmstellen] ist die id der Gegenbuchung einer geänderten
  /// Zeile: Nennt sie noch das bisherige Konto der Zeile als Gegenkonto, nennt
  /// sie danach das neue. Ohne [id] wirft das.
  ///
  /// Ist die geänderte Zeile danach eine Umbuchung, löst sich ihr Steuerbeleg:
  /// Er bleibt und zählt weiter, nennt die Buchung aber nicht mehr.
  ///
  /// Alles läuft in einer Transaktion; scheitert ein Teil, bleibt nichts
  /// davon stehen.
  Future<void> speichern(
    BuchungenCompanion daten, {
    int? id,
    int? kontoId,
    bool gegenbuchungAnlegen = false,
    int? gegenbuchungUmstellen,
  }) async {
    final gegenkonto = daten.gegenkontoId.present ? daten.gegenkontoId.value : null;
    if (gegenbuchungAnlegen && (gegenkonto == null || gegenkonto <= 0)) {
      throw ArgumentError.value(
          gegenkonto, 'daten.gegenkontoId', 'Eine Gegenbuchung braucht ein Gegenkonto.');
    }
    if (gegenbuchungUmstellen != null && id == null) {
      throw ArgumentError.value(
          gegenbuchungUmstellen, 'gegenbuchungUmstellen', 'Nur beim Ändern einer Buchung.');
    }
    await _db.transaction(() async {
      final bestand = await bestandskontoIdLesen(_db);
      final int? konto;
      final int zeile;
      if (id == null) {
        konto = kontoId ?? bestand;
        zeile = await _db.into(_db.buchungen).insert(daten.copyWith(kontoId: Value(konto)));
      } else {
        final alt =
            await (_db.select(_db.buchungen)..where((b) => b.id.equals(id))).getSingleOrNull();
        if (alt == null) return;
        final bisher = bestand == null ? alt.kontoId : kontoVon(alt.kontoId, bestand);
        konto = kontoId ?? bisher;
        await (_db.update(_db.buchungen)..where((b) => b.id.equals(id)))
            .write(daten.copyWith(kontoId: Value(konto)));
        final typ = daten.typ.present ? daten.typ.value : alt.typ;
        if (buchungswirkung(typ) == Buchungswirkung.neutral) {
          await loeseBelegeIn(_db, buchungen: [id]);
        }
        if (gegenbuchungUmstellen != null && bisher != null && konto != null) {
          await (_db.update(_db.buchungen)
                ..where((b) =>
                    b.id.equals(gegenbuchungUmstellen) & b.gegenkontoId.equals(bisher)))
              .write(BuchungenCompanion(gegenkontoId: Value(konto)));
        }
        zeile = id;
      }
      // Eine Umbuchung auf das eigene Konto hat keine Gegenseite.
      if (!gegenbuchungAnlegen || konto == null || konto == gegenkonto) return;
      final b = await (_db.select(_db.buchungen)..where((b) => b.id.equals(zeile))).getSingle();
      await _db.into(_db.buchungen).insert(BuchungenCompanion.insert(
            datum: b.datum,
            beschreibung: b.beschreibung,
            kategorie: buchungskategorieUmbuchung,
            typ: kontovorzeichen(b.typ) == -1
                ? buchungstypUmbuchungZugang
                : buchungstypUmbuchungAbgang,
            betrag: b.betrag,
            kontoId: Value(gegenkonto),
            gegenkontoId: Value(konto),
          ));
    });
  }

  /// Löscht die Buchung [id], mit [gegenbuchungId] in derselben Transaktion
  /// auch diese; fehlt eine der beiden, verschwindet die andere trotzdem.
  ///
  /// Ein Steuerbeleg zur Buchung bleibt und zählt weiter, nur seine Verbindung
  /// löst sich; mit [mitBeleg] geht er mit. Der Beleg der Gegenbuchung bleibt
  /// immer – nach ihm hat niemand gefragt.
  Future<void> loeschen(int id, {int? gegenbuchungId, bool mitBeleg = false}) =>
      _db.transaction(() async {
        if (mitBeleg) {
          await loescheBelegeZuIn(_db, buchungen: [id]);
        } else {
          await loeseBelegeIn(_db, buchungen: [id]);
        }
        if (gegenbuchungId != null) await loeseBelegeIn(_db, buchungen: [gegenbuchungId]);
        await (_db.delete(_db.buchungen)..where((b) => b.id.equals(id))).go();
        if (gegenbuchungId != null) {
          await (_db.delete(_db.buchungen)..where((b) => b.id.equals(gegenbuchungId))).go();
        }
      });
}
