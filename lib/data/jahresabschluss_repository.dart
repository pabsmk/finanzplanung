import 'dart:io';

import 'package:drift/drift.dart';

import 'db/datenbank.dart';

/// Für das Jahr gibt es in der Mehrjahresübersicht schon eine Zeile.
class JahrVergeben implements Exception {
  const JahrVergeben(this.jahr);

  final int jahr;

  @override
  String toString() => 'Das Jahr $jahr steht schon in der Mehrjahresübersicht.';
}

/// Was ein Jahresabschluss bewirkt hat.
class Abschlussergebnis {
  const Abschlussergebnis({required this.jahr, required this.neuesPlanjahr, this.archivdatei});

  /// Das abgeschlossene Jahr.
  final int jahr;
  final int neuesPlanjahr;

  /// Pfad der Archivkopie; `null`, wenn die Datenbank nicht in einer Datei
  /// liegt (Tests).
  final String? archivdatei;
}

/// Archivierte Jahre, Checkliste und der Jahreswechsel.
class JahresabschlussRepository {
  /// [archivkopie] ersetzt in Tests das Anlegen der Archivdatei.
  JahresabschlussRepository(this._db, {Future<String?> Function(int jahr)? archivkopie})
      : _archivkopieErsatz = archivkopie;

  final AppDatenbank _db;
  final Future<String?> Function(int jahr)? _archivkopieErsatz;

  /// Die archivierten Jahre, ältestes zuerst.
  Stream<List<JahrZeile>> beobachteJahre() =>
      (_db.select(_db.jahre)..orderBy([(j) => OrderingTerm(expression: j.jahr)])).watch();

  /// Legt ein Jahr an oder ändert es. [bisherigesJahr] ist das Jahr der Zeile
  /// vor der Änderung; fehlt es, entsteht eine neue Zeile. Steht das Jahr
  /// schon in einer anderen Zeile, gibt es [JahrVergeben].
  Future<void> speichereJahr(JahreCompanion daten, {int? bisherigesJahr}) =>
      _db.transaction(() async {
        final jahr = daten.jahr.value;
        if (jahr != bisherigesJahr) {
          final vorhanden =
              await (_db.select(_db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull();
          if (vorhanden != null) throw JahrVergeben(jahr);
          if (bisherigesJahr != null) await loescheJahr(bisherigesJahr);
        }
        await _db.into(_db.jahre).insertOnConflictUpdate(daten);
      });

  Future<void> loescheJahr(int jahr) =>
      (_db.delete(_db.jahre)..where((j) => j.jahr.equals(jahr))).go();

  /// Schlüssel der abgehakten Aufgaben.
  Stream<Set<String>> beobachteErledigt() => _db
      .select(_db.erledigteAufgaben)
      .watch()
      .map((zeilen) => {for (final z in zeilen) z.schluessel});

  Future<void> setzeErledigt(String schluessel, bool erledigt) => erledigt
      ? _db.into(_db.erledigteAufgaben).insert(
            ErledigteAufgabenCompanion.insert(schluessel: schluessel),
            mode: InsertMode.insertOrIgnore,
          )
      : (_db.delete(_db.erledigteAufgaben)..where((a) => a.schluessel.equals(schluessel))).go();

  /// Entfernt alle Haken; die Liste gehört danach wieder zum Planjahr.
  Future<void> checklisteZuruecksetzen() => _db.transaction(() async {
        await _db.delete(_db.erledigteAufgaben).go();
        await _db.setzeEinstellung(Einstellung.checklisteJahr, '');
      });

  /// Schließt das Jahr aus [werte] ab: Die Jahreswerte gehen in die
  /// Mehrjahresübersicht, eine Kopie der Datenbank wird neben ihr abgelegt,
  /// das Planjahr rückt eins weiter und startet mit [anfangssaldo]. Es werden
  /// keine Daten gelöscht.
  ///
  /// Schlägt die Archivkopie fehl, bleibt alles, wie es war.
  Future<Abschlussergebnis> jahrAbschliessen({
    required JahreCompanion werte,
    required double anfangssaldo,
  }) async {
    final jahr = werte.jahr.value;
    final bisher =
        await (_db.select(_db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull();
    await _db.into(_db.jahre).insertOnConflictUpdate(werte);

    final String? archivdatei;
    try {
      archivdatei = await (_archivkopieErsatz ?? _archivkopie)(jahr);
    } catch (_) {
      // Ohne Archiv kein Jahreswechsel: die Zeile des Jahres zurücknehmen.
      if (bisher == null) {
        await loescheJahr(jahr);
      } else {
        await _db.into(_db.jahre).insertOnConflictUpdate(bisher);
      }
      rethrow;
    }

    await _db.transaction(() async {
      // Eine Liste, die noch von einem früheren Jahreswechsel stammt, beginnt neu.
      final listenjahr = await _db.einstellung(Einstellung.checklisteJahr);
      if (listenjahr.isNotEmpty && listenjahr != '$jahr') {
        await _db.delete(_db.erledigteAufgaben).go();
      }
      await _db.setzeEinstellung(Einstellung.checklisteJahr, '$jahr');
      await _db.setzeEinstellung(Einstellung.planjahr, '${jahr + 1}');
      await _db.setzeEinstellung(Einstellung.anfangssaldo, '$anfangssaldo');
      // Die Steuerschätzung bleibt beim abgeschlossenen Jahr, bis dessen
      // Erklärung abgegeben ist – weitergeblättert wird im Modul Steuer.
      if ((await _db.einstellung(Einstellung.steuerjahr)).isEmpty) {
        await _db.setzeEinstellung(Einstellung.steuerjahr, '$jahr');
      }
    });
    return Abschlussergebnis(jahr: jahr, neuesPlanjahr: jahr + 1, archivdatei: archivdatei);
  }

  /// Legt neben der Datenbankdatei eine vollständige Kopie ab und gibt ihren
  /// Pfad zurück – `null` bei einer Datenbank im Arbeitsspeicher.
  Future<String?> _archivkopie(int jahr) async {
    final dateien = await _db.customSelect('PRAGMA database_list').get();
    final pfad = dateien
        .where((d) => d.read<String>('name') == 'main')
        .map((d) => d.readNullable<String>('file') ?? '')
        .firstOrNull;
    if (pfad == null || pfad.isEmpty) return null;

    final quelle = File(pfad);
    final name = quelle.uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), '');
    // Ein früherer Abschluss desselben Jahres bleibt erhalten.
    var ziel = File('${quelle.parent.path}${Platform.pathSeparator}$name-archiv-$jahr.sqlite');
    for (var nr = 2; ziel.existsSync(); nr++) {
      ziel = File('${quelle.parent.path}${Platform.pathSeparator}$name-archiv-$jahr-$nr.sqlite');
    }
    await _db.customStatement("VACUUM INTO '${ziel.path.replaceAll("'", "''")}'");
    return ziel.path;
  }
}
