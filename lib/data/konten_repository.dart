import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/konten/konten.dart';
import 'db/datenbank.dart';
import 'kredite_repository.dart'
    show gezahltVonGemeinsam, gezahltVonPerson1, gezahltVonPerson2;

/// Die Merkmale eines Kontos, mit denen lib/domain/konten/konten.dart rechnet.
extension KontoZeileKern on KontoZeile {
  Kontokern get kern => (
        id: id,
        bestand: bestand,
        hauptkonto: hauptkonto,
        geschlossenAm: geschlossenAm,
        position: position,
      );
}

/// Die id des Kontos aus der Umstellung, wie [bestandskontoId] sie bestimmt;
/// null, wenn es keines gibt. Eine Abfrage für die Schreiber, die eine neue
/// Zeile ohne ausdrücklich gewähltes Konto anlegen.
Future<int?> bestandskontoIdLesen(AppDatenbank db) async =>
    bestandskontoId([for (final k in await db.select(db.konten).get()) k.kern]);

/// Ein anderes Konto trägt diesen Namen – verglichen ohne Groß- und
/// Kleinschreibung und ohne Leerzeichen am Rand.
class KontonameVergeben implements Exception {
  const KontonameVergeben(this.name);
  final String name;

  @override
  String toString() => 'Ein Konto mit diesem Namen gibt es schon.';
}

/// Was auf einem Konto steht und was ein Löschen mitnähme.
class Kontoverweise {
  const Kontoverweise({
    required this.bestand,
    required this.hauptkonto,
    this.buchungen = 0,
    this.zahlungen = 0,
    this.abgleiche = 0,
    this.einlesevorgaenge = 0,
    this.offeneImportzeilen = 0,
    this.zielAusgaben = 0,
    this.zielVertraege = 0,
    this.vermoegenspositionen = 0,
    this.gegenkontoBuchungen = 0,
    this.gegenkontoStichworte = 0,
    this.gegenkontoImportzeilen = 0,
    this.importverlauf = 0,
  });

  final bool bestand, hauptkonto;

  /// Was auf dem Konto steht; jede dieser Gruppen sperrt das Löschen.
  final int buchungen, zahlungen, abgleiche, einlesevorgaenge, offeneImportzeilen;

  /// Verknüpfungen mit dem Konto; auch sie sperren das Löschen.
  final int zielAusgaben, zielVertraege, vermoegenspositionen;

  /// Was ein Löschen mitnimmt: Gegenkonten, die wegfallen, und der
  /// Importverlauf des Kontos.
  final int gegenkontoBuchungen, gegenkontoStichworte, gegenkontoImportzeilen, importverlauf;

  bool get gesperrt =>
      bestand ||
      hauptkonto ||
      buchungen +
              zahlungen +
              abgleiche +
              einlesevorgaenge +
              offeneImportzeilen +
              zielAusgaben +
              zielVertraege +
              vermoegenspositionen >
          0;
}

/// Das Konto lässt sich nicht löschen; [verweise] sagt, warum.
class KontoGesperrt implements Exception {
  const KontoGesperrt(this.verweise);
  final Kontoverweise verweise;
}

const _inhaber = {gezahltVonGemeinsam, gezahltVonPerson1, gezahltVonPerson2};

class KontenRepository {
  KontenRepository(this._db);
  final AppDatenbank _db;

  /// Alle Konten, offen und geschlossen, geordnet nach (position, id).
  Stream<List<KontoZeile>> beobachteKonten() => (_db.select(_db.konten)
        ..orderBy([
          (k) => OrderingTerm(expression: k.position),
          (k) => OrderingTerm(expression: k.id),
        ]))
      .watch();

  /// Legt ein Konto an und liefert seine id. Es kommt ans Ende der Liste und
  /// ist weder Hauptkonto noch Konto aus der Umstellung – außer mit
  /// [alsHauptkonto], dann wird es in derselben Transaktion Hauptkonto.
  Future<int> anlegen({
    required String name,
    required String art,
    String inhaber = gezahltVonGemeinsam,
    double? anfangsstand,
    DateTime? anfangsstandAm,
    String kennung = '',
    String notiz = '',
    bool alsHauptkonto = false,
  }) {
    return _db.transaction(() async {
      final konten = await _db.select(_db.konten).get();
      final getrimmt = _pruefe(
        konten: konten,
        id: null,
        name: name,
        art: art,
        inhaber: inhaber,
        anfangsstand: anfangsstand,
        anfangsstandAm: anfangsstandAm,
      );
      var position = 0;
      for (final k in konten) {
        if (k.position + 1 > position) position = k.position + 1;
      }
      final id = await _db.into(_db.konten).insert(KontenCompanion.insert(
            name: getrimmt,
            art: art,
            inhaber: Value(inhaber),
            anfangsstand: Value(anfangsstand),
            anfangsstandAm: Value(anfangsstandAm == null ? null : nurDatum(anfangsstandAm)),
            hauptkonto: const Value(false),
            bestand: const Value(false),
            position: Value(position),
            kennung: Value(kennung.trim()),
            notiz: Value(notiz.trim()),
          ));
      if (alsHauptkonto) await _hauptkontoSetzen(id);
      return id;
    });
  }

  /// Ändert die Angaben eines Kontos. Buchungen, Zahlungen und deren
  /// „gezahlt von“ bleiben, wie sie sind. `alsHauptkonto: false` nimmt dem
  /// Hauptkonto die Rolle nicht – die wechselt nur, wenn ein anderes Konto sie
  /// bekommt.
  Future<void> aendern(
    int id, {
    required String name,
    required String art,
    required String inhaber,
    double? anfangsstand,
    DateTime? anfangsstandAm,
    required String kennung,
    required String notiz,
    bool alsHauptkonto = false,
  }) {
    return _db.transaction(() async {
      final konten = await _db.select(_db.konten).get();
      final konto = _gesucht(konten, id);
      final getrimmt = _pruefe(
        konten: konten,
        id: id,
        bisher: konto,
        name: name,
        art: art,
        inhaber: inhaber,
        anfangsstand: anfangsstand,
        anfangsstandAm: anfangsstandAm,
      );
      final geschlossen = konto.geschlossenAm;
      if (geschlossen != null && alsHauptkonto) {
        throw StateError('Ein geschlossenes Konto kann nicht Hauptkonto sein.');
      }
      if (geschlossen != null &&
          anfangsstandAm != null &&
          nurDatum(anfangsstandAm).isAfter(nurDatum(geschlossen))) {
        throw StateError('Das Anfangsdatum liegt nach dem Tag der Schließung.');
      }
      await (_db.update(_db.konten)..where((k) => k.id.equals(id))).write(KontenCompanion(
        name: Value(getrimmt),
        art: Value(art),
        inhaber: Value(inhaber),
        anfangsstand: Value(anfangsstand),
        anfangsstandAm: Value(anfangsstandAm == null ? null : nurDatum(anfangsstandAm)),
        kennung: Value(kennung.trim()),
        notiz: Value(notiz.trim()),
      ));
      if (alsHauptkonto) await _hauptkontoSetzen(id);
    });
  }

  /// Macht [id] zum einzigen Hauptkonto.
  Future<void> hauptkontoSetzen(int id) => _db.transaction(() => _hauptkontoSetzen(id));

  Future<void> _hauptkontoSetzen(int id) async {
    final konto = await (_db.select(_db.konten)..where((k) => k.id.equals(id))).getSingleOrNull();
    if (konto == null) throw StateError('Das Konto gibt es nicht.');
    if (konto.geschlossenAm != null) {
      throw StateError('Ein geschlossenes Konto kann nicht Hauptkonto sein.');
    }
    await _db.customUpdate(
      'UPDATE konten SET hauptkonto = (id = ?)',
      variables: [Variable.withInt(id)],
      updates: {_db.konten},
    );
  }

  /// Schließt das Konto am Tag [am]. Dass [am] nicht nach dem Stichtag liegt,
  /// prüft der Dialog; nur er kennt den Stichtag.
  Future<void> schliessen(int id, DateTime am) {
    return _db.transaction(() async {
      final konto = _gesucht(await _db.select(_db.konten).get(), id);
      if (konto.hauptkonto) throw StateError('Das Hauptkonto lässt sich nicht schließen.');
      if (konto.geschlossenAm != null) throw StateError('Das Konto ist schon geschlossen.');
      final anfang = konto.anfangsstandAm;
      if (anfang != null && nurDatum(am).isBefore(nurDatum(anfang))) {
        throw StateError('Der Tag der Schließung liegt vor dem Anfangsdatum.');
      }
      await (_db.update(_db.konten)..where((k) => k.id.equals(id)))
          .write(KontenCompanion(geschlossenAm: Value(nurDatum(am))));
    });
  }

  /// Öffnet ein geschlossenes Konto wieder; an einem offenen geschieht nichts.
  Future<void> wiederOeffnen(int id) async {
    await (_db.update(_db.konten)..where((k) => k.id.equals(id) & k.geschlossenAm.isNotNull()))
        .write(const KontenCompanion(geschlossenAm: Value(null)));
  }

  /// Was auf dem Konto steht und was ein Löschen mitnähme. Beim Konto aus der
  /// Umstellung zählen Buchungen, Zahlungen und Importzeilen ohne Konto mit.
  Future<Kontoverweise> verweise(int id) => _db.transaction(() => _verweise(id));

  Future<Kontoverweise> _verweise(int id) async {
    final konto = _gesucht(await _db.select(_db.konten).get(), id);
    final eigene = konto.bestand ? '(konto_id = ? OR konto_id IS NULL)' : 'konto_id = ?';
    Future<int> zaehle(String tabelle, String bedingung) async {
      final zeile = await _db.customSelect(
        'SELECT COUNT(*) AS n FROM $tabelle WHERE $bedingung',
        variables: [Variable.withInt(id)],
      ).getSingle();
      return zeile.read<int>('n');
    }

    return Kontoverweise(
      bestand: konto.bestand,
      hauptkonto: konto.hauptkonto,
      buchungen: await zaehle('buchungen', eigene),
      zahlungen: await zaehle('zahlungen', eigene),
      abgleiche: await zaehle('kontoabgleiche', 'konto_id = ?'),
      einlesevorgaenge: await zaehle('importlaeufe', 'konto_id = ?'),
      offeneImportzeilen: await zaehle('importzeilen', eigene),
      zielAusgaben: await zaehle('ausgaben', 'zielkonto_id = ?'),
      zielVertraege: await zaehle('vertraege', 'zielkonto_id = ?'),
      vermoegenspositionen: await zaehle('vermoegenspositionen', 'konto_id = ?'),
      gegenkontoBuchungen: await zaehle('buchungen', 'gegenkonto_id = ?'),
      gegenkontoStichworte: await zaehle('stichworte', 'gegenkonto_id = ?'),
      gegenkontoImportzeilen: await zaehle('importzeilen', 'gegenkonto_manuell = ?'),
      importverlauf: await zaehle('importverlauf', 'konto_id = ?'),
    );
  }

  /// Löscht ein Konto, auf dem nichts mehr steht. Wo es Gegenkonto ist, fällt
  /// das Gegenkonto weg; sein Importverlauf geht mit. Steht noch etwas
  /// darauf, folgt [KontoGesperrt], und nichts ändert sich.
  Future<void> loeschen(int id) {
    return _db.transaction(() async {
      final verweise = await _verweise(id);
      if (verweise.gesperrt) throw KontoGesperrt(verweise);
      await (_db.update(_db.buchungen)..where((b) => b.gegenkontoId.equals(id)))
          .write(const BuchungenCompanion(gegenkontoId: Value(null)));
      await (_db.update(_db.stichworte)..where((s) => s.gegenkontoId.equals(id)))
          .write(const StichworteCompanion(gegenkontoId: Value(null)));
      await (_db.update(_db.importzeilen)..where((z) => z.gegenkontoManuell.equals(id)))
          .write(const ImportzeilenCompanion(gegenkontoManuell: Value(null)));
      await (_db.delete(_db.importverlauf)..where((v) => v.kontoId.equals(id))).go();
      await (_db.delete(_db.konten)..where((k) => k.id.equals(id))).go();
    });
  }

  /// Tauscht das Konto mit seinem Nachbarn oben bzw. unten; am Rand geschieht
  /// nichts.
  Future<void> verschieben(int id, {required bool nachOben}) {
    return _db.transaction(() async {
      final konten = await (_db.select(_db.konten)
            ..orderBy([
              (k) => OrderingTerm(expression: k.position),
              (k) => OrderingTerm(expression: k.id),
            ]))
          .get();
      final i = konten.indexWhere((k) => k.id == id);
      final j = nachOben ? i - 1 : i + 1;
      if (i < 0 || j < 0 || j >= konten.length) return;
      var positionen = [for (final k in konten) k.position];
      // Mit gleicher Position änderte ein Tausch nichts; dann gilt erst die
      // Reihenfolge der Liste.
      if (positionen[i] == positionen[j]) {
        positionen = [for (var n = 0; n < konten.length; n++) n];
      }
      final neu = [...positionen];
      neu[i] = positionen[j];
      neu[j] = positionen[i];
      for (var n = 0; n < konten.length; n++) {
        if (neu[n] == konten[n].position) continue;
        await (_db.update(_db.konten)..where((k) => k.id.equals(konten[n].id)))
            .write(KontenCompanion(position: Value(neu[n])));
      }
    });
  }

  KontoZeile _gesucht(List<KontoZeile> konten, int id) {
    for (final k in konten) {
      if (k.id == id) return k;
    }
    throw StateError('Das Konto gibt es nicht.');
  }

  /// Prüft die Angaben eines Kontos und liefert den getrimmten Namen. [id] ist
  /// das Konto selbst beim Ändern; seinen eigenen Namen darf es behalten,
  /// ebenso eine gespeicherte Art oder einen gespeicherten Inhaber, den die
  /// Auswahl nicht anbietet ([bisher]) – sonst scheiterte jedes Ändern daran.
  String _pruefe({
    required List<KontoZeile> konten,
    required int? id,
    KontoZeile? bisher,
    required String name,
    required String art,
    required String inhaber,
    required double? anfangsstand,
    required DateTime? anfangsstandAm,
  }) {
    final getrimmt = name.trim();
    if (getrimmt.isEmpty) throw ArgumentError.value(name, 'name', 'Pflichtfeld');
    final klein = getrimmt.toLowerCase();
    for (final k in konten) {
      if (k.id != id && k.name.trim().toLowerCase() == klein) {
        throw KontonameVergeben(getrimmt);
      }
    }
    if (!kontoarten.contains(art) && art != bisher?.art) {
      throw ArgumentError.value(art, 'art');
    }
    if (!_inhaber.contains(inhaber) && inhaber != bisher?.inhaber) {
      throw ArgumentError.value(inhaber, 'inhaber');
    }
    if ((anfangsstand == null) != (anfangsstandAm == null)) {
      throw ArgumentError('Anfangsstand und Anfangsdatum gehören zusammen.');
    }
    return getrimmt;
  }
}
