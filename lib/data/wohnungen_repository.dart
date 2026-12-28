import 'package:drift/drift.dart';

import '../core/excel/datum.dart';
import '../domain/nebenkosten/nebenkostenbegriffe.dart';
import '../domain/nebenkosten/wohnung.dart';
import 'db/datenbank.dart';
import 'nebenkosten_repository.dart';
import 'zaehler_repository.dart';

/// Die Wohnung, um die es geht, hat inzwischen jemand gelöscht.
class WohnungFehlt implements Exception {
  const WohnungFehlt();

  @override
  String toString() => 'Diese Wohnung gibt es nicht mehr.';
}

/// Eine andere Wohnung heißt schon so.
class WohnungsnameVergeben implements Exception {
  const WohnungsnameVergeben(this.name);

  final String name;

  @override
  String toString() => 'Diesen Namen gibt es schon.';
}

/// Die Angaben passen nicht zusammen; [grund] ist der Text für den Nutzer.
class WohnungUngueltig implements Exception {
  const WohnungUngueltig(this.grund);

  final String grund;

  @override
  String toString() => grund;
}

/// Die Wohnung lässt sich nicht löschen: Sie ist die [einzige], oder es hängt
/// noch etwas an ihr.
class WohnungGesperrt implements Exception {
  const WohnungGesperrt(this.verweise, {required this.einzige});

  final Wohnungsverweise verweise;
  final bool einzige;

  @override
  String toString() => einzige
      ? 'Die einzige Wohnung lässt sich nicht löschen.'
      : 'An der Wohnung hängen noch Einträge.';
}

/// Was zu einer Wohnung eingetragen ist und ihr Löschen sperrt.
class Wohnungsverweise {
  const Wohnungsverweise({
    this.zaehler = 0,
    this.vorraete = 0,
    this.abrechnungen = 0,
    this.positionenOhneAbrechnung = 0,
  });

  final int zaehler;
  final int vorraete;
  final int abrechnungen;

  /// Kostenarten, zu denen es keine Eckdaten gibt. Sie zählen zur zuerst
  /// angelegten Wohnung.
  final int positionenOhneAbrechnung;

  bool get leer =>
      zaehler == 0 && vorraete == 0 && abrechnungen == 0 && positionenOhneAbrechnung == 0;

  /// „2 Zähler · 1 Vorrat · 3 Abrechnungen“; ohne alles „nichts eingetragen“.
  String get text {
    final ohne = positionenOhneAbrechnung;
    final teile = [
      if (zaehler > 0) '$zaehler Zähler',
      if (vorraete > 0) vorraete == 1 ? '1 Vorrat' : '$vorraete Vorräte',
      if (abrechnungen > 0) abrechnungen == 1 ? '1 Abrechnung' : '$abrechnungen Abrechnungen',
      if (ohne > 0) '$ohne ${ohne == 1 ? 'Kostenart' : 'Kostenarten'} ohne Abrechnung',
    ];
    return teile.isEmpty ? 'nichts eingetragen' : teile.join(' · ');
  }
}

/// Eine gespeicherte Zeile in der Form, mit der gerechnet wird. Was sich nicht
/// brauchen lässt, etwa ein Anteil über 1, gilt als nicht angegeben.
Wohnung wohnungAus(ObjektZeile zeile) {
  DateTime? tag(DateTime? d) => d == null ? null : nurDatum(d);
  double? wennUeberNull(double? wert) =>
      wert != null && wert > 0 && wert.isFinite ? wert : null;
  final personen = zeile.personen;
  final quote = wennUeberNull(zeile.quote);
  final eigen = wennUeberNull(zeile.meaEigen);
  final gesamt = wennUeberNull(zeile.meaGesamt);
  final anteile = eigen != null && gesamt != null && eigen <= gesamt;
  return Wohnung(
    id: zeile.id,
    name: zeile.name,
    nutzung: Wohnform.von(zeile.wohnform),
    wohnflaeche: wennUeberNull(zeile.wohnflaeche),
    personen: personen != null && personen >= 1 ? personen : null,
    quote: quote != null && quote <= 1 ? quote : null,
    meaEigen: anteile ? eigen : null,
    meaGesamt: anteile ? gesamt : null,
    selbstBewohnt: zeile.selbstBewohnt ?? true,
    hauptsaechlich: zeile.hauptwohnung,
    pauschale: zeile.nebenkostenPauschale ?? false,
    eingezogenAm: tag(zeile.eingezogenAm),
    beendetAm: tag(zeile.beendetAm),
    position: zeile.position,
  );
}

Future<int?> _kleinsteId(AppDatenbank db) async {
  final kleinste = db.objekte.id.min();
  return (await (db.selectOnly(db.objekte)..addColumns([kleinste])).getSingle()).read(kleinste);
}

/// Die Wohnung mit der kleinsten id; legt ohne jede Zeile „Wohnung“ an. Ohne
/// eigene Transaktion. Nur aufzurufen, wenn die Wohnungen gelesen sind und es
/// keine gibt – nie als Ersatz für eine unbekannte Wahl.
Future<int> ersteWohnungSichernIn(AppDatenbank db) async {
  final vorhanden = await _kleinsteId(db);
  if (vorhanden != null) return vorhanden;
  await db.ersteWohnungAnlegen();
  // Reines SQL meldet seine Änderung nicht von selbst.
  db.markTablesUpdated({db.objekte});
  return (await _kleinsteId(db))!;
}

/// Lesen und Schreiben der Wohnungen und Häuser. Jeder Vorgang schreibt ganz
/// oder gar nicht.
class WohnungenRepository {
  WohnungenRepository(this._db);

  final AppDatenbank _db;

  Selectable<ObjektZeile> get _geordnet => _db.select(_db.objekte)
    ..orderBy([
      (o) => OrderingTerm(expression: o.position),
      (o) => OrderingTerm(expression: o.id),
    ]);

  Future<List<Wohnung>> _alle() async => [for (final z in await _geordnet.get()) wohnungAus(z)];

  /// Alle Wohnungen nach Position, auch beendete.
  Stream<List<Wohnung>> beobachte() =>
      _geordnet.watch().map((zeilen) => [for (final z in zeilen) wohnungAus(z)]);

  /// Was an den Wohnungen hängt, je id.
  Stream<Map<int, Wohnungsverweise>> beobachteVerweise() =>
      _verweisabfrage.watch().map((zeilen) => Map.fromEntries(zeilen));

  Selectable<MapEntry<int, Wohnungsverweise>> get _verweisabfrage => _db.customSelect(
        'SELECT o.id AS id, '
        '(SELECT COUNT(*) FROM zaehler z WHERE z.objekt_id = o.id AND z.ist_vorrat = 0) '
        'AS zaehler, '
        '(SELECT COUNT(*) FROM zaehler z WHERE z.objekt_id = o.id AND z.ist_vorrat = 1) '
        'AS vorraete, '
        '(SELECT COUNT(*) FROM nebenkosteneckdaten e WHERE e.objekt_id = o.id) AS abrechnungen, '
        'CASE WHEN o.id = (SELECT MIN(id) FROM objekte) THEN '
        '(SELECT COUNT(*) FROM nebenkostenpositionen p WHERE NOT EXISTS '
        '(SELECT 1 FROM nebenkosteneckdaten e WHERE e.id = p.eckdaten_id)) '
        'ELSE 0 END AS positionen '
        'FROM objekte o',
        readsFrom: {
          _db.objekte, _db.zaehler, _db.nebenkosteneckdaten, _db.nebenkostenpositionen,
        },
      ).map((z) => MapEntry(
            z.read<int>('id'),
            Wohnungsverweise(
              zaehler: z.read<int>('zaehler'),
              vorraete: z.read<int>('vorraete'),
              abrechnungen: z.read<int>('abrechnungen'),
              positionenOhneAbrechnung: z.read<int>('positionen'),
            ),
          ));

  /// Legt eine Wohnung am Ende der Reihenfolge an und gibt ihre id zurück.
  ///
  /// Wirft [WohnungUngueltig] oder [WohnungsnameVergeben].
  Future<int> anlegen(Wohnungseingabe angaben) => _db.transaction(() async {
        final neu = angaben.bereinigt();
        final alle = await _alle();
        _pruefe(neu, alle);
        // Kosten ohne Eckdaten gehören zur ersten Wohnung. Das muss feststehen,
        // bevor es eine zweite gibt, zu der sie gehören könnten.
        if (await _kleinsteId(_db) case final erste?) {
          await sichereEckdatenIn(_db, wohnungId: erste);
        }
        if (neu.hauptsaechlich) await _keineHauptsaechlich();
        final letzte = alle.isEmpty ? 0 : alle.last.position;
        return _db.into(_db.objekte).insert(
              _angaben(neu).copyWith(position: Value(letzte + 1)),
            );
      });

  /// Ändert die Wohnung [id]: Geschrieben werden alle Angaben des Dialogs, was
  /// dort leer ist, ist danach leer. Mit [auchAbrechnungen] übernehmen diese
  /// Abrechnungen, was sich gegenüber dem gespeicherten Stand geändert hat.
  ///
  /// Wirft [WohnungFehlt], [WohnungUngueltig], [WohnungsnameVergeben] oder
  /// [AbrechnungFehlt].
  Future<void> aendern(
    int id,
    Wohnungseingabe angaben, {
    List<int> auchAbrechnungen = const [],
  }) =>
      _db.transaction(() async {
        final alle = await _alle();
        final bisher = _gesucht(alle, id);
        final neu = angaben.bereinigt();
        _pruefe(neu, alle, bisher: bisher);
        if (neu.hauptsaechlich) await _keineHauptsaechlich(ausser: id);
        await _schreibe(id, _angaben(neu));
        if (auchAbrechnungen.isNotEmpty) {
          await uebernehmeWohnungsaenderungIn(
            _db,
            auchAbrechnungen,
            wohnungsaenderung(bisher, neu),
          );
        }
      });

  /// Macht [id] zur einzigen hauptsächlich bewohnten Wohnung.
  Future<void> hauptsaechlichSetzen(int id) => _db.transaction(() async {
        if (!_kannHauptsaechlichSein(_gesucht(await _alle(), id))) {
          throw const WohnungUngueltig('Nur eine laufende Wohnung, in der ihr selbst wohnt, '
              'kann hauptsächlich bewohnt sein.');
        }
        await _hauptsaechlichSetzen(id);
      });

  /// Tauscht die Wohnung mit ihrer Nachbarin oben bzw. unten; am Rand geschieht
  /// nichts. Laufende und beendete stehen in getrennten Listen, deshalb zählt
  /// als Nachbarin nur eine derselben Art.
  Future<void> verschieben(int id, {required bool nachOben}) => _db.transaction(() async {
        final alle = await _alle();
        final i = alle.indexWhere((w) => w.id == id);
        if (i < 0) return;
        final schritt = nachOben ? -1 : 1;
        var j = i + schritt;
        while (j >= 0 && j < alle.length && alle[j].istBeendet != alle[i].istBeendet) {
          j += schritt;
        }
        if (j < 0 || j >= alle.length) return;
        // Mit gleicher Position änderte ein Tausch nichts; dann gilt erst die
        // Reihenfolge der Liste.
        final positionen = alle[i].position == alle[j].position
            ? [for (var n = 0; n < alle.length; n++) n + 1]
            : [for (final w in alle) w.position];
        final gemerkt = positionen[i];
        positionen[i] = positionen[j];
        positionen[j] = gemerkt;
        for (final (n, w) in alle.indexed) {
          if (positionen[n] == w.position) continue;
          await _schreibe(w.id, ObjekteCompanion(position: Value(positionen[n])));
        }
      });

  /// Beendet die Wohnung mit dem letzten Tag [am] und schließt am selben Tag
  /// die Zähler und Vorräte [zaehlerAbschliessen] ab. Sonst bleibt alles
  /// Eingetragene, wie es ist. Zähler, die inzwischen zu einer anderen Wohnung
  /// gehören, laufen weiter. Dass [am] nicht nach heute liegt, prüft der Dialog;
  /// nur er kennt den Stichtag.
  ///
  /// War es die hauptsächlich bewohnte, wird es [hauptsaechlichDanach]; ohne
  /// Angabe keine. Wirft [WohnungFehlt], [WohnungUngueltig] oder für den ersten
  /// Zähler, bei dem der Tag nicht geht, [ZaehlerAbschlussUngueltig].
  Future<void> beenden(
    int id, {
    required DateTime am,
    int? hauptsaechlichDanach,
    List<int> zaehlerAbschliessen = const [],
  }) =>
      _db.transaction(() async {
        final alle = await _alle();
        final w = _gesucht(alle, id);
        final letzterTag = nurDatum(am);
        if (w.istBeendet) throw const WohnungUngueltig('Die Wohnung ist schon beendet.');
        if (w.eingezogenAm case final einzug? when letzterTag.isBefore(einzug)) {
          throw const WohnungUngueltig('Der letzte Tag liegt vor dem Einzug.');
        }
        final danach = _nachfolgerin(alle, w, hauptsaechlichDanach);
        await _schreibe(
          id,
          ObjekteCompanion(beendetAm: Value(letzterTag), hauptwohnung: const Value(false)),
        );
        final fremde = {
          for (final z in await (_db.select(_db.zaehler)
                ..where((z) => z.objektId.equals(id).not() | z.objektId.isNull()))
              .get())
            z.id,
        };
        await ZaehlerRepository(_db).schliesseZaehlerMitWohnung(
          zaehlerAbschliessen.where((z) => !fremde.contains(z)),
          letzterTag,
        );
        if (danach != null) await _hauptsaechlichSetzen(danach);
      });

  /// Leert den letzten Tag; an einer laufenden geschieht nichts. Zähler bleiben
  /// abgeschlossen, und „hauptsächlich bewohnt“ kommt nicht zurück.
  Future<void> wiederOeffnen(int id) => _db.transaction(() async {
        if (!_gesucht(await _alle(), id).istBeendet) return;
        await _schreibe(id, const ObjekteCompanion(beendetAm: Value(null)));
      });

  /// Löscht eine Wohnung, an der nichts eingetragen ist. Verträge und Ausgaben
  /// bleiben und gehören danach zu keiner. [hauptsaechlichDanach] wie bei
  /// [beenden].
  ///
  /// Wirft [WohnungFehlt], [WohnungGesperrt] oder [WohnungUngueltig].
  Future<void> loeschen(int id, {int? hauptsaechlichDanach}) => _db.transaction(() async {
        final alle = await _alle();
        final w = _gesucht(alle, id);
        final verweise = Map.fromEntries(await _verweisabfrage.get())[id]!;
        if (alle.length == 1 || !verweise.leer) {
          throw WohnungGesperrt(verweise, einzige: alle.length == 1);
        }
        final danach = _nachfolgerin(alle, w, hauptsaechlichDanach);
        await (_db.update(_db.vertraege)..where((v) => v.objektId.equals(id)))
            .write(const VertraegeCompanion(objektId: Value(null)));
        await (_db.update(_db.ausgaben)..where((a) => a.objektId.equals(id)))
            .write(const AusgabenCompanion(objektId: Value(null)));
        await (_db.delete(_db.objekte)..where((o) => o.id.equals(id))).go();
        if (danach != null) await _hauptsaechlichSetzen(danach);
      });

  Future<void> _schreibe(int id, ObjekteCompanion daten) =>
      (_db.update(_db.objekte)..where((o) => o.id.equals(id))).write(daten);

  Future<void> _keineHauptsaechlich({int? ausser}) => (_db.update(_db.objekte)
        ..where((o) => o.hauptwohnung.equals(true) & o.id.equals(ausser ?? -1).not()))
      .write(const ObjekteCompanion(hauptwohnung: Value(false)));

  Future<void> _hauptsaechlichSetzen(int id) => _db.customUpdate(
        'UPDATE objekte SET hauptwohnung = (id = ?)',
        variables: [Variable.withInt(id)],
        updates: {_db.objekte},
      );

  static bool _kannHauptsaechlichSein(Wohnung w) => !w.istBeendet && w.selbstBewohnt;

  /// Wer nach [bisherige] hauptsächlich bewohnt ist; `null`: Es ändert sich
  /// nichts, oder es ist noch offen.
  static int? _nachfolgerin(List<Wohnung> alle, Wohnung bisherige, int? id) {
    if (id == null || hauptsaechlicheWohnung(alle)?.id != bisherige.id) return null;
    final passt =
        alle.any((w) => w.id == id && w.id != bisherige.id && _kannHauptsaechlichSein(w));
    if (passt) return id;
    throw const WohnungUngueltig('Dort könnt ihr nicht hauptsächlich wohnen: Die Wohnung ist '
        'beendet, gelöscht oder nicht selbst bewohnt.');
  }

  static Wohnung _gesucht(List<Wohnung> alle, int id) =>
      alle.where((w) => w.id == id).firstOrNull ?? (throw const WohnungFehlt());

  static void _pruefe(Wohnungseingabe neu, List<Wohnung> alle, {Wohnung? bisher}) {
    final fehler = wohnungsfehler(neu, beendetAm: bisher?.beendetAm);
    if (fehler != null) throw WohnungUngueltig(fehler);
    if (neu.hauptsaechlich && (bisher?.istBeendet ?? false)) {
      throw const WohnungUngueltig('Nur eine laufende Wohnung kann hauptsächlich bewohnt sein.');
    }
    if (nameVergeben(neu.name, alle, ausser: bisher?.id) != null) {
      throw WohnungsnameVergeben(neu.name);
    }
  }

  /// Die Spalten, die der Dialog kennt. Reihenfolge, letzter Tag und die
  /// verbundene Zahlung gehören nicht dazu und bleiben stehen.
  static ObjekteCompanion _angaben(Wohnungseingabe a) => ObjekteCompanion(
        name: Value(a.name),
        wohnform: Value(a.nutzung.bezeichnung),
        wohnflaeche: Value(a.wohnflaeche),
        personen: Value(a.personen),
        quote: Value(a.quote),
        meaEigen: Value(a.meaEigen),
        meaGesamt: Value(a.meaGesamt),
        selbstBewohnt: Value(a.selbstBewohnt ? null : false),
        hauptwohnung: Value(a.hauptsaechlich),
        nebenkostenPauschale: Value(a.pauschale ? true : null),
        eingezogenAm: Value(a.eingezogenAm),
      );
}
