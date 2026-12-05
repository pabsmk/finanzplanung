import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Datenbanken mit Beispieldaten, wie die App sie im jeweiligen Stand des
/// Schemas anlegt: `finanzplanung-v14.sqlite` stammt aus Version 1.0.0,
/// `finanzplanung-v15.sqlite` aus Version 1.1.0. Mit jedem neuen Stand kommt
/// eine Datei dazu (siehe README, „Umstellung der Datenbank“).
final _altstaende = Directory('test/fixtures/schema')
    .listSync()
    .whereType<File>()
    .where((datei) => datei.path.endsWith('.sqlite'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

typedef _Zeilen = List<Map<String, Object?>>;

String _name(File datei) => datei.uri.pathSegments.last;

File _altstand(int stand) =>
    _altstaende.singleWhere((datei) => _name(datei) == 'finanzplanung-v$stand.sqlite');

/// Stand des Schemas aus dem Dateikopf – ohne die Datei als Datenbank zu öffnen.
int _stand(File datei) {
  final kopf = datei.openSync();
  try {
    final bytes = kopf.readSync(100);
    return bytes[60] << 24 | bytes[61] << 16 | bytes[62] << 8 | bytes[63];
  } finally {
    kopf.closeSync();
  }
}

/// Was vor einer Umstellung in [ordner] entstanden ist: die Kopien – und, was
/// von einer angefangenen liegen geblieben wäre.
List<File> _kopien(Directory ordner) => ordner
    .listSync()
    .whereType<File>()
    .where((datei) => _name(datei).startsWith('finanzplanung-vor-update-'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

String _sql(String text) => text.replaceAll("'", "''");

/// Abfrage nach den Tabellen der Datenbank [schema] – ohne die von SQLite.
String _tabellen([String schema = 'main']) => 'SELECT name, sql FROM $schema.sqlite_master '
    "WHERE type = 'table' AND name NOT LIKE 'sqlite_%'";

/// Die Zeilen von [tabelle] in der Datenbank [schema] der offenen Verbindung.
Future<_Zeilen> _zeilen(AppDatenbank db, String tabelle, [String schema = 'main']) async => [
      for (final zeile
          in await db.customSelect('SELECT * FROM $schema."$tabelle" ORDER BY rowid').get())
        Map.of(zeile.data),
    ];

/// Aufbau der Datenbank: alles, was sie selbst anlegt, mit der Anweisung dazu
/// (dort stehen auch eindeutige Schlüssel, Verweise und Bedingungen), und je
/// Tabelle die Spalten mit Typ, Pflicht, Vorgabe und Schlüssel.
Future<Map<String, Object>> _aufbau(AppDatenbank db) async {
  final eintraege = await db
      .customSelect("SELECT type, name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'")
      .get();
  Future<Map<String, String>> spalten(Object? tabelle) async => {
        for (final s in await db.customSelect('PRAGMA table_info("$tabelle")').get())
          '${s.data['name']}':
              '${s.data['type']} ${s.data['notnull']} ${s.data['dflt_value']} ${s.data['pk']}',
      };
  return {
    for (final e in eintraege)
      '${e.data['type']} ${e.data['name']}': {
        'Anweisung': e.data['sql'],
        if (e.data['type'] == 'table') 'Spalten': await spalten(e.data['name']),
      },
  };
}

/// Eine Datenbank, bei der rund um das Schreiben der Kopie etwas
/// dazwischenkommt – so, wie wenn die App ein zweites Mal gestartet wurde.
class _MitZweitemStart extends AppDatenbank {
  _MitZweitemStart(super.e, {this.vorher, this.nachher});

  /// Anweisung, die unmittelbar vor der Kopie läuft.
  final String? vorher;

  /// Was geschieht, sobald die Kopie geschrieben ist.
  final void Function()? nachher;

  @override
  Future<void> customStatement(String statement, [List<dynamic>? args]) async {
    final kopie = statement.startsWith('VACUUM INTO');
    if (kopie && vorher != null) await super.customStatement(vorher!);
    await super.customStatement(statement, args);
    if (kopie) nachher?.call();
  }
}

/// Rückrufe für das Hintergrund-Isolate. Sie stehen hier oben, weil sie
/// dorthin geschickt werden und nichts aus einem Test mitnehmen dürfen.
void _fremdeTabelleAnlegen(dynamic roh) =>
    roh.execute('CREATE TABLE preisstaende (id INTEGER NOT NULL PRIMARY KEY)');

void _fremdeTabelleEntfernen(dynamic roh) => roh.execute('DROP TABLE preisstaende');

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-umstellung'));
  // Zuletzt angemeldet läuft zuerst: Die Tests schließen ihre Datenbank vorher.
  tearDown(() => ordner.deleteSync(recursive: true));

  /// Legt den Altstand [stand] als Datenbank der App in den Testordner.
  File lege(int stand) =>
      _altstand(stand).copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

  String ersteKopie(int stand) =>
      AppDatenbank.umstellungskopie(ordner.path, stand, DateTime.now())!;

  /// Der vorläufige Name, unter dem dieser Prozess [kopie] schreibt.
  String teil(String kopie) => '$kopie.$pid.teil';

  test('zu jedem Stand des Schemas seit Version 1.0.0 liegt ein Altstand vor', () {
    expect(_altstaende.map(_name), [
      for (var stand = 14; stand <= AppDatenbank.schema; stand++) 'finanzplanung-v$stand.sqlite',
    ]);
    for (final datei in _altstaende) {
      expect('finanzplanung-v${_stand(datei)}.sqlite', _name(datei));
      expect(AppDatenbank.standImKopf(datei.path), _stand(datei));
    }
  });

  for (final vorlage in _altstaende) {
    test('${_name(vorlage)} kommt ohne Verlust auf den heutigen Stand', () async {
      final stand = _stand(vorlage);
      final datei = lege(stand);
      final kopie = ersteKopie(stand);
      final vorher = <String, _Zeilen>{};
      final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
        for (final tabelle in roh.select(_tabellen())) {
          final name = tabelle['name'] as String;
          vorher[name] = [
            for (final zeile in roh.select('SELECT * FROM "$name" ORDER BY rowid')) Map.of(zeile),
          ];
        }
      }));
      addTearDown(db.close);

      // Die Datenbank öffnet sich – und stellt sich um – mit der ersten Abfrage.
      await db.customSelect('SELECT 1').get();
      expect(vorher, isNotEmpty);
      // Ab Stand 15 hat der Altstand in jeder Tabelle Zeilen – sonst prüfte
      // der Vergleich unten für diese Tabelle nichts.
      if (stand >= 15) {
        expect([for (final e in vorher.entries) if (e.value.isEmpty) e.key], isEmpty);
      }

      // Jede Zeile von vorher ist noch da, mit denselben Werten in allen
      // Spalten, die es vorher und nachher gibt.
      for (final tabelle in vorher.entries) {
        final nachher = await _zeilen(db, tabelle.key);
        expect(nachher, hasLength(tabelle.value.length), reason: tabelle.key);
        for (var i = 0; i < nachher.length; i++) {
          final alt = tabelle.value[i];
          final gemeinsam = alt.keys.where(nachher[i].containsKey);
          expect(gemeinsam, isNotEmpty, reason: tabelle.key);
          expect(
            {for (final spalte in gemeinsam) spalte: nachher[i][spalte]},
            {for (final spalte in gemeinsam) spalte: alt[spalte]},
            reason: '${tabelle.key}, Zeile ${i + 1}',
          );
        }
      }

      // Der Aufbau gleicht dem einer neu angelegten Datenbank, und die Datei
      // ist in Ordnung.
      final neu = AppDatenbank(NativeDatabase.memory());
      addTearDown(neu.close);
      expect(await _aufbau(db), await _aufbau(neu));
      expect(_stand(datei), AppDatenbank.schema);
      expect(
        (await db.customSelect('PRAGMA integrity_check').getSingle()).data.values.single,
        'ok',
      );
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);

      // Vor einer Umstellung entsteht genau eine Kopie – mit dem Inhalt von vorher.
      final kopien = _kopien(ordner);
      if (stand == AppDatenbank.schema) {
        expect(kopien, isEmpty);
      } else {
        expect(kopien.map((k) => k.path), [kopie]);
        expect(_stand(kopien.single), stand);
        await db.customStatement("ATTACH DATABASE '${_sql(kopie)}' AS kopie");
        final tabellen = await db.customSelect(_tabellen('kopie')).get();
        expect({for (final t in tabellen) t.data['name']}, vorher.keys.toSet());
        for (final tabelle in vorher.entries) {
          expect(await _zeilen(db, tabelle.key, 'kopie'), tabelle.value, reason: tabelle.key);
        }
        await db.customStatement('DETACH DATABASE kopie');
      }
    });
  }

  test('1.0.0: Die Preise der Zähler stehen danach im ersten Preisstand', () async {
    final db = AppDatenbank(NativeDatabase(lege(14)));
    addTearDown(db.close);
    final repo = ZaehlerRepository(db);

    final zaehler = await repo.beobachteZaehler().first;
    expect(zaehler.map((z) => (z.id, z.name, z.preisInCent)), [
      (1, 'Strom Haushalt', true),
      (2, 'Kaltwasser', false),
      (3, 'Gas Heizung', false),
    ]);
    final staende = (await repo.beobachtePreisstaende().first)
      ..sort((a, b) => a.zaehlerId.compareTo(b.zaehlerId));
    expect(staende.map((p) => (p.zaehlerId, p.gueltigAb, p.anbieter, p.abschlagMonat)), [
      (1, DateTime.utc(2026, 6, 1), 'Stadtwerke Musterstadt', 95.0),
      (2, DateTime.utc(2026, 1, 1), 'Wasserwerk Musterstadt', 35.0),
      (3, DateTime.utc(2026, 1, 1), 'Stadtwerke Musterstadt', 110.0),
    ]);
    final teile = await repo.beobachtePreisbestandteile().first;
    final jeZaehler = {
      for (final stand in staende)
        stand.zaehlerId: [
          for (final teil in teile)
            if (teil.preisstandId == stand.id) (teil.bezeichnung, teil.art, teil.betrag),
        ],
    };
    expect(jeZaehler, {
      1: [('Arbeitspreis', 'einheit', 0.32), ('Grundpreis', 'monat', 12.5)],
      2: [('Arbeitspreis', 'einheit', 4.2), ('Grundpreis', 'monat', 8.0)],
      3: [('Arbeitspreis', 'einheit', 1.15), ('Grundpreis', 'monat', 14.0)],
    });
  });

  test('bricht die Umstellung ab, bleibt die Datenbank im alten Stand', () async {
    final datei = lege(14);
    // Eine Tabelle „preisstaende“ in fremder Form lässt die Umstellung genau
    // dort scheitern, wo die alten Preisspalten des Zählers schon entfernt sind.
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: _fremdeTabelleAnlegen));
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), 14);

    // Beim nächsten Start ist alles wie vorher – die Preise stehen noch am Zähler.
    late List<String> spalten;
    late List<Object?> preise;
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      spalten = [for (final z in roh.select('PRAGMA table_info(zaehler)')) z['name'] as String];
      final zeilen = roh.select('SELECT arbeitspreis FROM zaehler ORDER BY id');
      preise = [for (final z in zeilen) z['arbeitspreis']];
      roh.execute('DROP TABLE preisstaende');
    }));
    addTearDown(db.close);
    final staende = await ZaehlerRepository(db).beobachtePreisstaende().first;
    expect(
      spalten,
      containsAll(['anbieter', 'arbeitspreis', 'grundpreis_monat', 'abschlag_monat']),
    );
    expect(preise, [0.32, 4.2, 1.15]);
    // Ohne die Störung läuft die Umstellung durch.
    expect(staende, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    // Beide Anläufe am selben Tag haben je eine Kopie im alten Stand hinterlassen.
    expect(_kopien(ordner).map(_stand), [14, 14]);
  });

  test('im Hintergrund-Isolate – so öffnet die App – gilt dasselbe', () async {
    final datei = lege(14);
    final gestoert = AppDatenbank(
      NativeDatabase.createInBackground(datei, setup: _fremdeTabelleAnlegen),
    );
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), 14);

    final db = AppDatenbank(
      NativeDatabase.createInBackground(datei, setup: _fremdeTabelleEntfernen),
    );
    addTearDown(db.close);
    // Die Preise haben den ersten Anlauf überstanden und stehen im Preisstand.
    final teile = await ZaehlerRepository(db).beobachtePreisbestandteile().first;
    expect(
      [for (final teil in teile) if (teil.bezeichnung == 'Arbeitspreis') teil.betrag],
      [0.32, 4.2, 1.15],
    );
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner).map(_stand), [14, 14]);
  });

  test('der neue Stand steht in der Datei, sobald die Umstellung bestätigt ist', () async {
    final datei = lege(14);
    // Das Ergänzen der Einstellungen läuft nach der Umstellung; hier scheitert es.
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      roh.execute(
        'CREATE TRIGGER stoerung BEFORE INSERT ON einstellungen '
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      );
    }));
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), AppDatenbank.schema);

    // Der nächste Start stellt nicht noch einmal um – und legt keine Kopie an,
    // die den alten Stand im Namen trüge, aber schon den neuen Inhalt hätte.
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      roh.execute('DROP TRIGGER stoerung');
    }));
    addTearDown(db.close);
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_kopien(ordner).map(_stand), [14]);
  });

  test('eine von 1.1.0 nur halb umgestellte Datenbank wird fertig umgestellt', () async {
    final datei = lege(14);
    final erste = AppDatenbank(NativeDatabase(datei));
    await erste.customSelect('SELECT 1').get();
    // So bleibt die Datei zurück, wenn Version 1.1.0 abbricht, nachdem die
    // Preisspalten entfernt, die Preisstände aber noch nicht geschrieben sind.
    await erste.customStatement('DELETE FROM preisbestandteile');
    await erste.customStatement('DELETE FROM preisstaende');
    await erste.customStatement('PRAGMA user_version = 14');
    await erste.close();
    expect(_stand(datei), 14);

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    final repo = ZaehlerRepository(db);
    // Die Zähler und ihre Ablesungen sind da; die Preise sind nicht mehr zu retten.
    expect((await repo.beobachteZaehler().first).map((z) => z.name), [
      'Strom Haushalt',
      'Kaltwasser',
      'Gas Heizung',
    ]);
    expect(await repo.beobachteStaende().first, hasLength(24));
    expect(await repo.beobachtePreisstaende().first, isEmpty);
    expect(_stand(datei), AppDatenbank.schema);
  });

  test('die Kopie bekommt Stand und Tag in den Namen, höchstens drei am Tag', () {
    final tag = DateTime(2027, 1, 5);
    String? naechste() {
      final pfad = AppDatenbank.umstellungskopie(ordner.path, 14, tag);
      if (pfad != null) File(pfad).writeAsStringSync('');
      return pfad?.substring(ordner.path.length + 1);
    }

    expect(naechste(), 'finanzplanung-vor-update-schema14-2027-01-05.sqlite');
    expect(naechste(), 'finanzplanung-vor-update-schema14-2027-01-05-2.sqlite');
    expect(naechste(), 'finanzplanung-vor-update-schema14-2027-01-05-3.sqlite');
    expect(naechste(), isNull);
    // Ein anderer Tag oder ein anderer Stand zählt für sich.
    expect(
      AppDatenbank.umstellungskopie(ordner.path, 14, DateTime(2027, 1, 6)),
      endsWith('finanzplanung-vor-update-schema14-2027-01-06.sqlite'),
    );
    expect(
      AppDatenbank.umstellungskopie(ordner.path, 15, tag),
      endsWith('finanzplanung-vor-update-schema15-2027-01-05.sqlite'),
    );
    // Auch ein Ordner dieses Namens gilt als vergeben.
    Directory(AppDatenbank.umstellungskopie(ordner.path, 15, tag)!).createSync();
    expect(
      AppDatenbank.umstellungskopie(ordner.path, 15, tag),
      endsWith('finanzplanung-vor-update-schema15-2027-01-05-2.sqlite'),
    );
  });

  test('scheitert die Kopie, läuft die Umstellung trotzdem', () async {
    final datei = lege(14);
    // Die Kopie entsteht unter vorläufigem Namen; ein Ordner dort versperrt ihn.
    Directory(teil(ersteKopie(14))).createSync();

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
  });

  test('bricht das Kopieren mittendrin ab, bleibt nichts davon liegen', () async {
    final datei = lege(14);
    // Eine zerstörte Seite – die erste der Tabelle „parameterwerte“, an der die
    // Umstellung nicht vorbeikommt, wohl aber die Kopie: Sie liest alles.
    const seite = 52, groesse = 4096;
    final griff = datei.openSync(mode: FileMode.append);
    try {
      griff.setPositionSync((seite - 1) * groesse);
      griff.writeFromSync(List.filled(groesse, 0));
    } finally {
      griff.closeSync();
    }

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
  });

  test('ein eigener Rest von früher stört nicht und verschwindet', () async {
    final datei = lege(14);
    final kopie = ersteKopie(14);
    File(teil(kopie)).writeAsStringSync('angefangen');
    File('${teil(kopie)}-journal').writeAsStringSync('angefangen');

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_kopien(ordner).map((k) => (k.path, _stand(k))), [(kopie, 14)]);
  });

  test('die angefangene Kopie eines anderen Starts bleibt unangetastet', () async {
    final datei = lege(14);
    final kopie = ersteKopie(14);
    // Die Nummer 0 trägt kein Prozess der App.
    final fremd = File('$kopie.0.teil')..writeAsStringSync('gehört einem anderen');

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_kopien(ordner).map((k) => k.path), [kopie, fremd.path]);
    expect(fremd.readAsStringSync(), 'gehört einem anderen');
    expect(_stand(File(kopie)), 14);
  });

  test('ist der Name der Kopie inzwischen vergeben, bekommt sie den nächsten', () async {
    final datei = lege(14);
    final kopie = ersteKopie(14);
    // Der andere Start war schneller: Seine Kopie liegt da, sobald diese fertig ist.
    final db = _MitZweitemStart(
      NativeDatabase(datei),
      nachher: () => File(kopie).writeAsStringSync('vom anderen Start'),
    );
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(File(kopie).readAsStringSync(), 'vom anderen Start');
    expect(
      _kopien(ordner).where((k) => k.path != kopie).map((k) => (k.path, _stand(k))),
      [(kopie.replaceFirst(RegExp(r'\.sqlite$'), '-2.sqlite'), 14)],
    );
  });

  test('eine Kopie, die schon den neuen Stand hätte, wird verworfen', () async {
    final datei = lege(14);
    // Der andere Start hat schon umgestellt – hier setzt er nur den Stand.
    final db = _MitZweitemStart(
      NativeDatabase(datei),
      vorher: 'PRAGMA user_version = ${AppDatenbank.schema}',
    );
    addTearDown(db.close);
    // Dieser Start stellt trotzdem um – seine Schritte erkennen, was schon getan ist.
    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
  });

  test('nach drei Kopien an einem Tag entsteht vor der Umstellung keine weitere', () async {
    final datei = lege(14);
    for (var nr = 0; nr < AppDatenbank.kopienJeTag; nr++) {
      File(ersteKopie(14)).writeAsStringSync('');
    }

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner).map((k) => k.lengthSync()), [0, 0, 0]);
  });

  test('ein Apostroph im Ordnernamen hindert die Kopie nicht', () async {
    final unter = Directory("${ordner.path}${Platform.pathSeparator}Petra's Daten")..createSync();
    final datei =
        _altstand(14).copySync('${unter.path}${Platform.pathSeparator}finanzplanung.sqlite');

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_kopien(unter).map(_stand), [14]);
  });

  test('eine neue Datenbank bekommt keine Kopie', () async {
    final datei = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect(_stand(datei), AppDatenbank.schema);
    expect(_kopien(ordner), isEmpty);
  });

  test('eine Datenbank im Arbeitsspeicher wird umgestellt, bekommt aber keine Kopie', () async {
    // Ohne Datei gäbe es keinen Ordner für die Kopie – sie landete im Arbeitsordner.
    final hier = Directory.current;
    final vorher = _kopien(hier).map(_name).toList();
    final vorlage = _altstand(14).path;
    final db = AppDatenbank(NativeDatabase.memory(setup: (roh) {
      roh.execute("ATTACH DATABASE '${_sql(vorlage)}' AS alt");
      for (final tabelle in roh.select(_tabellen('alt'))) {
        final name = tabelle['name'] as String;
        roh.execute(tabelle['sql'] as String);
        roh.execute('INSERT INTO main."$name" SELECT * FROM alt."$name"');
      }
      roh.execute('DETACH DATABASE alt');
      roh.execute('PRAGMA user_version = 14');
    }));
    addTearDown(db.close);

    expect(await ZaehlerRepository(db).beobachtePreisstaende().first, hasLength(3));
    expect(_kopien(hier).map(_name), vorher);
  });
}
