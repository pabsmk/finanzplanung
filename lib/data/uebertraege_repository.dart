import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/konten/konten.dart' show kontoVon;
import '../domain/kontoimport/kontoimport.dart';
import '../domain/kontoimport/stichwortkaestchen.dart';
import '../domain/kontoimport/uebertragswahl.dart';
import '../domain/kontoimport/zuordnung_konten.dart' show Knotenart;
import 'belegverweise.dart';
import 'buchungen_repository.dart';
import 'db/datenbank.dart';
import 'konten_repository.dart' show bestandskontoIdLesen;
import 'vertraege_repository.dart' show zahlungsartVertrag;
import 'zahlungen_repository.dart' show ZahlungFehlt;
import 'zahlungsziel.dart';

/// Eine anzulegende Gegenbuchung (Gegenbuchung anlegen, vor dem Anfangsstand,
/// Kästchen „Auch für …“).
typedef NeueGegenbuchung = ({int kontoId, int gegenkontoId, DateTime datum,
    String beschreibung, double betrag, String typ, String kategorie});

/// Schreiben der Überträge zwischen Konten: Gegenbuchungen, Änderungen an
/// vorhandenen Bewegungen und die Stichwort- und Vertragskästchen.
///
/// Jede Methode schreibt in einer Transaktion; läuft sie in der Transaktion
/// eines Aufrufers, gehört sie zu dessen Transaktion. Scheitert ein Schritt,
/// bleibt nichts davon stehen. Keine Methode legt eine Sicherung an – das tut,
/// wo nötig, der Aufrufer.
class UebertraegeRepository {
  UebertraegeRepository(this._db);

  final AppDatenbank _db;

  /// Legt je Eintrag von [neue] eine Buchung an, in der Reihenfolge der Liste.
  /// Die Spalten zum früheren Typ bleiben leer.
  Future<void> gegenbuchungenAnlegen(List<NeueGegenbuchung> neue) =>
      _db.transaction(() async {
        for (final n in neue) {
          await _db.into(_db.buchungen).insert(BuchungenCompanion.insert(
                datum: nurDatum(n.datum),
                beschreibung: n.beschreibung,
                kategorie: n.kategorie,
                typ: n.typ,
                betrag: n.betrag,
                kontoId: Value(n.kontoId),
                gegenkontoId: Value(n.gegenkontoId),
              ));
        }
      });

  /// Nimmt der Buchung [buchungId] das Gegenkonto; alles andere bleibt.
  Future<void> gegenkontoLeeren(int buchungId) => _db.transaction(() =>
      BuchungenRepository(_db).speichern(
          const BuchungenCompanion(gegenkontoId: Value(null)), id: buchungId));

  /// Verbindet eine Buchung mit einer vorhandenen Bewegung: erst die
  /// [aenderungen], dann jedes Kästchen aus [kaestchen] in der Reihenfolge
  /// der Liste. Wer zwei Kästchen übergibt, nennt das der Zugangsseite zuerst.
  Future<void> verbinden(List<Bewegungsaenderung> aenderungen,
          {List<Kaestchenangebot> kaestchen = const []}) =>
      _db.transaction(() async {
        await aenderungenSchreiben(aenderungen);
        for (final k in kaestchen) {
          await kaestchenSchreiben(k);
        }
      });

  /// Schreibt Änderungen an gebuchten Bewegungen: zuerst jede Zahlung, die zur
  /// Umbuchung wird, danach die übrigen, je in der Reihenfolge der Liste – so
  /// ist die Zahlung schon eine Buchung, wenn an den übrigen Seiten umgestellt
  /// wird.
  ///
  /// Änderungen an offenen Importzeilen schreibt der Kontoimport selbst; eine
  /// solche Änderung wirft hier [ArgumentError], bevor etwas geschrieben ist.
  /// Eine Änderung an einer Buchung, die es nicht mehr gibt, ändert nichts;
  /// fehlt eine Zahlung, die zur Umbuchung werden soll, wirft das
  /// [ZahlungFehlt].
  ///
  /// Ein Steuerbeleg zu einer Bewegung, die zur Umbuchung wird, bleibt und
  /// zählt weiter; nur seine Verbindung löst sich.
  Future<void> aenderungenSchreiben(List<Bewegungsaenderung> aenderungen) async {
    for (final a in aenderungen) {
      if (_zeilenarten.contains(a.art)) {
        throw ArgumentError.value(
            a.art, 'aenderungen', 'Änderungen an Importzeilen schreibt der Kontoimport.');
      }
      final erwartet =
          a.art == Aenderungsart.zahlungZuUmbuchung ? Knotenart.zahlung : Knotenart.buchung;
      if (a.seite.art != erwartet) {
        throw ArgumentError.value(a.seite, 'aenderungen', 'Die Seite passt nicht zur Änderung.');
      }
    }
    await _db.transaction(() async {
      for (final a in aenderungen) {
        if (a.art == Aenderungsart.zahlungZuUmbuchung) await _zahlungZuUmbuchung(a);
      }
      for (final a in aenderungen) {
        switch (a.art) {
          case Aenderungsart.nurGegenkonto:
            await (_db.update(_db.buchungen)..where((b) => b.id.equals(a.seite.id)))
                .write(BuchungenCompanion(gegenkontoId: Value(a.gegenkontoId)));
          case Aenderungsart.umstellen:
            await _umstellen(a);
          case Aenderungsart.zahlungZuUmbuchung ||
                Aenderungsart.zeileBuchen ||
                Aenderungsart.zeileAlsZahlung ||
                Aenderungsart.zeileKeinUebertrag:
            break;
        }
      }
    });
  }

  static const _zeilenarten = {
    Aenderungsart.zeileBuchen,
    Aenderungsart.zeileAlsZahlung,
    Aenderungsart.zeileKeinUebertrag,
  };

  Future<void> _umstellen(Bewegungsaenderung a) async {
    final alt = await (_db.select(_db.buchungen)..where((b) => b.id.equals(a.seite.id)))
        .getSingleOrNull();
    if (alt == null) return;
    if (buchungswirkung(a.typ ?? alt.typ) == Buchungswirkung.neutral) {
      await loeseBelegeIn(_db, buchungen: [alt.id]);
    }
    // Der Typ vor dem ersten Umstellen bleibt; ein zweites Umstellen
    // überschreibt ihn nicht.
    final vorher = a.vorherSchreiben && (alt.vorherTyp ?? '').isEmpty;
    await (_db.update(_db.buchungen)..where((b) => b.id.equals(alt.id))).write(BuchungenCompanion(
      typ: a.typ == null ? const Value.absent() : Value(a.typ!),
      kategorie: a.kategorie == null ? const Value.absent() : Value(a.kategorie!),
      gegenkontoId: Value(a.gegenkontoId),
      vorherTyp: vorher ? Value(alt.typ) : const Value.absent(),
      vorherKategorie: vorher ? Value(alt.kategorie) : const Value.absent(),
    ));
  }

  /// Die Zahlung wird eine „Umbuchung (Abgang)“ auf ihrem Konto; ihr Verlauf
  /// hängt danach an der neuen Buchung, ihr Steuerbeleg nicht. Der Vertrag
  /// bleibt.
  Future<void> _zahlungZuUmbuchung(Bewegungsaenderung a) async {
    final z = await (_db.select(_db.zahlungen)..where((z) => z.id.equals(a.seite.id)))
        .getSingleOrNull();
    if (z == null) throw ZahlungFehlt(a.seite.id);
    final bestand = await bestandskontoIdLesen(_db);
    final neu = await _db.into(_db.buchungen).insert(BuchungenCompanion.insert(
          datum: z.datum,
          beschreibung: z.notiz,
          kategorie: buchungskategorieUmbuchung,
          typ: buchungstypUmbuchungAbgang,
          betrag: z.betrag,
          kontoId: Value(bestand == null ? z.kontoId : kontoVon(z.kontoId, bestand)),
          gegenkontoId: Value(a.gegenkontoId),
        ));
    await (_db.update(_db.importverlauf)..where((v) => v.zahlungId.equals(z.id)))
        .write(ImportverlaufCompanion(buchungId: Value(neu), zahlungId: const Value(null)));
    await loeseBelegeIn(_db, zahlungen: [z.id]);
    await (_db.delete(_db.zahlungen)..where((t) => t.id.equals(z.id))).go();
  }

  /// Schreibt, was das angehakte Kästchen [k] sagt: ein neues oder
  /// umgeschriebenes Stichwort, und bzw. oder das Zielkonto eines Vertrags.
  ///
  /// Nennt [k] einen Vertrag, den es nicht gibt, wirft das
  /// [ZahlungszielFehlt], bevor etwas geschrieben ist.
  Future<void> kaestchenSchreiben(Kaestchenangebot k) => _db.transaction(() async {
        final vertrag = k.vertrag;
        if (vertrag != null) {
          await pruefeZahlungsziel(_db, kredit: false, name: vertrag.vertrag);
        }
        final stichwort = k.stichwort;
        if (stichwort != null) await _stichwortSchreiben(stichwort);
        if (vertrag != null) {
          await (_db.update(_db.vertraege)..where((v) => v.name.equals(vertrag.vertrag)))
              .write(VertraegeCompanion(zielkontoId: Value(vertrag.zielkontoId)));
        }
      });

  /// Ein neues Stichwort kommt direkt vor `vorId` (ohne sie oder wenn es sie
  /// nicht mehr gibt, an Position 1). Ein ersetztes Stichwort T bekommt die
  /// neuen Werte; steht es hinter `vorId`, rückt es direkt davor – sonst bliebe
  /// das Stichwort `vorId` das erste passende, und das Kästchen wirkte nicht.
  Future<void> _stichwortSchreiben(Stichwortaenderung a) async {
    final reihenfolge = [
      for (final s in await (_db.select(_db.stichworte)
            ..orderBy([
              (s) => OrderingTerm(expression: s.position),
              (s) => OrderingTerm(expression: s.id),
            ]))
          .get())
        s.id,
    ];
    // Zahlungsart und Zuordnung stehen immer gemeinsam. Übernimmt das
    // Stichwort die Zuordnung eines anderen, gilt dessen ganz – auch Kredit
    // oder automatisch. Sonst behält ein ersetztes Stichwort mit Ziel
    // „Zahlungen“ ohne Vertrag (Kredit oder automatisch) beide.
    final vonId = a.zuordnungVonId;
    final von = vonId == null
        ? null
        : await (_db.select(_db.stichworte)..where((s) => s.id.equals(vonId)))
            .getSingleOrNull();
    final behaeltZuordnung = von == null &&
        a.ersetztId != null &&
        a.ziel == Importziel.zahlungen &&
        a.vertrag == null;
    final Value<String?> zahlungsart;
    final Value<String?> zuordnung;
    if (von != null) {
      zahlungsart = Value(von.zahlungsart);
      zuordnung = Value(von.zuordnung);
    } else if (behaeltZuordnung) {
      zahlungsart = const Value.absent();
      zuordnung = const Value.absent();
    } else {
      zahlungsart = Value(a.vertrag == null ? null : zahlungsartVertrag);
      zuordnung = Value(a.vertrag);
    }
    // „Aus“ heißt bei beiden Merkmalen NULL, nie false.
    final nurText = Value(a.nurText ? true : null);
    final keinUebertrag = Value(a.keinUebertrag ? true : null);

    final vor = reihenfolge.indexOf(a.vorId ?? -1);
    final ersetzt = a.ersetztId;
    if (ersetzt == null) {
      final neu = await _db.into(_db.stichworte).insert(StichworteCompanion(
            position: Value(reihenfolge.length + 1),
            stichwort: Value(a.stichwort),
            kategorie: Value(a.kategorie),
            ziel: Value(a.ziel.bezeichnung),
            zahlungsart: zahlungsart,
            zuordnung: zuordnung,
            gegenkontoId: Value(a.gegenkontoId),
            nurText: nurText,
            keinUebertrag: keinUebertrag,
          ));
      reihenfolge.insert(vor < 0 ? 0 : vor, neu);
    } else {
      await (_db.update(_db.stichworte)..where((s) => s.id.equals(ersetzt))).write(
        StichworteCompanion(
          stichwort: Value(a.stichwort),
          kategorie: Value(a.kategorie),
          ziel: Value(a.ziel.bezeichnung),
          zahlungsart: zahlungsart,
          zuordnung: zuordnung,
          gegenkontoId: Value(a.gegenkontoId),
          nurText: nurText,
          keinUebertrag: keinUebertrag,
        ),
      );
      final bisher = reihenfolge.indexOf(ersetzt);
      if (bisher >= 0 && vor >= 0 && bisher > vor) {
        reihenfolge
          ..removeAt(bisher)
          ..insert(vor, ersetzt);
      }
    }
    await _nummeriere(reihenfolge);
  }

  /// Schreibt die Positionen 1, 2, 3 … in der Reihenfolge der [ids].
  Future<void> _nummeriere(List<int> ids) async {
    for (final (i, id) in ids.indexed) {
      await (_db.update(_db.stichworte)..where((s) => s.id.equals(id)))
          .write(StichworteCompanion(position: Value(i + 1)));
    }
  }

  /// Speichert eine Buchung wie [BuchungenRepository.speichern] (gleiche
  /// Parameter) und in derselben Transaktion das angehakte [kaestchen] und,
  /// mit [stichwortMerkt], das neue Gegenkonto eines Stichworts – dort nur
  /// diese eine Spalte, das Stichwort bleibt an seiner Stelle.
  Future<void> buchungSpeichern(BuchungenCompanion daten,
          {int? id,
          int? kontoId,
          bool gegenbuchungAnlegen = false,
          int? gegenbuchungUmstellen,
          Kaestchenangebot? kaestchen,
          ({int stichwortId, int gegenkontoId})? stichwortMerkt}) =>
      _db.transaction(() async {
        await BuchungenRepository(_db).speichern(daten,
            id: id,
            kontoId: kontoId,
            gegenbuchungAnlegen: gegenbuchungAnlegen,
            gegenbuchungUmstellen: gegenbuchungUmstellen);
        if (kaestchen != null) await kaestchenSchreiben(kaestchen);
        if (stichwortMerkt != null) {
          await (_db.update(_db.stichworte)
                ..where((s) => s.id.equals(stichwortMerkt.stichwortId)))
              .write(StichworteCompanion(gegenkontoId: Value(stichwortMerkt.gegenkontoId)));
        }
      });
}
