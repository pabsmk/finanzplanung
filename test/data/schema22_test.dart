import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/umstellungspruefung.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _fehlerMit(String text) => throwsA(predicate((e) => '$e'.contains(text), text));

/// Die Spalten, die mit Stand 22 an vorhandene Tabellen kamen – als feste
/// Liste, damit eine vergessene oder vertauschte Spalte auffällt, statt aus dem
/// Aufbau der Datei mitgelesen zu werden.
const _neueSpalten = <String, List<(String, String)>>{
  'steuerangaben': [('vorlaeufig', 'INTEGER')],
  'steuerbelege': [
    ('herkunft', 'TEXT'),
    ('nebenkosten_nr', 'INTEGER'),
    ('zeitraum_von', 'TEXT'),
    ('zeitraum_bis', 'TEXT'),
    ('steuerjahr', 'INTEGER'),
    ('buchung_id', 'INTEGER'),
    ('zahlung_id', 'INTEGER'),
  ],
  'nebenkosteneckdaten': [
    ('abrechnung_nr', 'INTEGER'),
    ('paragraf35a_festgehalten_am', 'TEXT'),
  ],
  'personen': [('elterneigenschaft', 'INTEGER')],
};

/// Name, Typ, NOT NULL, Vorgabe und Platz im Schlüssel je Spalte der neuen
/// Tabellen.
const _aufbauNeu = <String, List<(String, String, int, String?, int)>>{
  'steuererklaerungen': [
    ('steuerjahr', 'INTEGER', 1, null, 1),
    ('person', 'TEXT', 1, null, 2),
    ('abgegeben_am', 'TEXT', 0, null, 0),
    ('keine_erklaerung_am', 'TEXT', 0, null, 0),
    ('beratung', 'INTEGER', 0, null, 0),
    ('abgabepflicht', 'TEXT', 0, null, 0),
    ('frist_abweichend', 'TEXT', 0, null, 0),
    ('bescheid_vom', 'TEXT', 0, null, 0),
    ('zugang_am', 'TEXT', 0, null, 0),
    ('bescheid_ergebnis', 'REAL', 0, null, 0),
    ('bescheid_zve', 'REAL', 0, null, 0),
    ('bescheid_einkommensteuer', 'REAL', 0, null, 0),
    ('bescheid_soli', 'REAL', 0, null, 0),
    ('bescheid_kirchensteuer', 'REAL', 0, null, 0),
    ('zahlbar_bis', 'TEXT', 0, null, 0),
    ('abrechnung_id', 'INTEGER', 0, null, 0),
    ('schaetzung_am', 'TEXT', 0, null, 0),
    ('schaetzung_ergebnis', 'REAL', 0, null, 0),
    ('schaetzung_zve', 'REAL', 0, null, 0),
    ('schaetzung_einkommensteuer', 'REAL', 0, null, 0),
    ('schaetzung_soli', 'REAL', 0, null, 0),
    ('schaetzung_kirchensteuer', 'REAL', 0, null, 0),
    ('schaetzung_abgeltungsteuer', 'REAL', 0, null, 0),
    ('schaetzung_bereits_gezahlt', 'REAL', 0, null, 0),
    ('schaetzung_vorlaeufig', 'INTEGER', 0, null, 0),
    ('notiz', 'TEXT', 1, "''", 0),
  ],
  'steuerhaushalte': [
    ('steuerjahr', 'INTEGER', 1, null, 1),
    ('form', 'TEXT', 1, null, 0),
    ('kinder', 'INTEGER', 1, null, 0),
    ('status1', 'TEXT', 1, null, 0),
    ('status2', 'TEXT', 1, null, 0),
    ('kirchensteuer1', 'INTEGER', 1, null, 0),
    ('kirchensteuer2', 'INTEGER', 1, null, 0),
    ('herkunft', 'TEXT', 1, null, 0),
    ('festgehalten_am', 'TEXT', 1, null, 0),
  ],
  'steuerpersonen': [
    ('steuerjahr', 'INTEGER', 1, null, 1),
    ('person', 'TEXT', 1, null, 2),
    ('steuerklasse', 'TEXT', 0, null, 0),
    ('lohnersatz', 'REAL', 0, null, 0),
    ('mehrere_arbeitgeber', 'INTEGER', 0, null, 0),
    ('freibetrag', 'INTEGER', 0, null, 0),
    ('kapitalertraege', 'REAL', 0, null, 0),
    ('kapitalertragsteuer', 'REAL', 0, null, 0),
  ],
  'steuervorauszahlungen': [
    ('id', 'INTEGER', 1, null, 1),
    ('steuerjahr', 'INTEGER', 1, null, 0),
    ('person', 'TEXT', 1, null, 0),
    ('faellig_am', 'TEXT', 1, null, 0),
    ('einkommensteuer', 'REAL', 1, '0.0', 0),
    ('soli', 'REAL', 1, '0.0', 0),
    ('kirchensteuer', 'REAL', 1, '0.0', 0),
    ('bezahlt_am', 'TEXT', 0, null, 0),
    ('ausgabe_id', 'INTEGER', 0, null, 0),
    ('notiz', 'TEXT', 1, "''", 0),
  ],
  'bewilligungen': [
    ('id', 'INTEGER', 1, null, 1),
    ('art', 'TEXT', 1, null, 0),
    ('von', 'TEXT', 0, null, 0),
    ('bis', 'TEXT', 0, null, 0),
    ('betrag_monat', 'REAL', 0, null, 0),
    ('beantragt_am', 'TEXT', 0, null, 0),
    ('bescheid_vom', 'TEXT', 0, null, 0),
    ('einnahme_id', 'INTEGER', 0, null, 0),
    ('notiz', 'TEXT', 1, "''", 0),
  ],
};

/// Die Altstände vor Stand 22 mit ihrem Stand.
final _altstaende = [
  for (final datei in Directory('test/fixtures/schema').listSync().whereType<File>())
    if (RegExp(r'finanzplanung-v(\d+)\.sqlite$').firstMatch(datei.path) case final m?)
      if (int.parse(m.group(1)!) < 22) (int.parse(m.group(1)!), datei),
]..sort((a, b) => a.$1.compareTo(b.$1));

DateTime _uhr() => DateTime(2027, 3, 15, 10);

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Stand des Schemas aus dem Dateikopf.
int _stand(File datei) {
  final kopf = datei.openSync();
  try {
    final bytes = kopf.readSync(100);
    return bytes[60] << 24 | bytes[61] << 16 | bytes[62] << 8 | bytes[63];
  } finally {
    kopf.closeSync();
  }
}

Future<List<Map<String, Object?>>> _roh(AppDatenbank db, String sql) async =>
    [for (final z in await db.customSelect(sql).get()) z.data];

Future<Set<String>> _tabellen(AppDatenbank db, [String schema = 'main']) async => {
      for (final z in await _roh(
          db,
          "SELECT name FROM $schema.sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%'"))
        z['name']! as String,
    };

/// Prüft, dass in [db] die neuen Tabellen leer sind, keine neue Spalte einen
/// Wert hat und die neue Einstellung genau einmal leer dasteht.
Future<void> _erwarteLeer(AppDatenbank db) async {
  for (final tabelle in _aufbauNeu.keys) {
    expect(await _roh(db, 'SELECT * FROM $tabelle'), isEmpty, reason: tabelle);
  }
  for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
    for (final (spalte, _) in neu) {
      expect(
        await _roh(db, 'SELECT $spalte FROM $tabelle WHERE $spalte IS NOT NULL'),
        isEmpty,
        reason: '$tabelle.$spalte',
      );
    }
  }
  expect(
    await _roh(db, "SELECT wert FROM einstellungen WHERE schluessel = 'haushaltsform'"),
    [
      {'wert': ''},
    ],
  );
}

/// Prüft Aufbau und Reihenfolge der neuen Tabellen und Spalten.
Future<void> _erwarteAufbau(AppDatenbank db) async {
  for (final MapEntry(key: tabelle, value: aufbau) in _aufbauNeu.entries) {
    expect(
      [
        for (final s in await _roh(db, 'PRAGMA table_info("$tabelle")'))
          (s['name'], s['type'], s['notnull'], s['dflt_value'], s['pk']),
      ],
      aufbau,
      reason: tabelle,
    );
    expect(await _roh(db, 'PRAGMA foreign_key_list("$tabelle")'), isEmpty, reason: tabelle);
  }
  for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
    final spalten = await _roh(db, 'PRAGMA table_info("$tabelle")');
    // Dahinter dürfen Spalten späterer Stände kommen.
    final ab = spalten.indexWhere((s) => s['name'] == neu.first.$1);
    final eigene = spalten.sublist(ab, ab + neu.length);
    expect([for (final s in eigene) (s['name'], s['type'])], neu, reason: tabelle);
    for (final s in eigene) {
      expect((s['notnull'], s['dflt_value'], s['pk']), (0, null, 0),
          reason: '$tabelle.${s['name']}');
    }
    final namen = {for (final (name, _) in neu) name};
    final verweise = await _roh(db, 'PRAGMA foreign_key_list("$tabelle")');
    expect([for (final v in verweise) if (namen.contains(v['from'])) v['from']], isEmpty,
        reason: tabelle);
  }
}

SteuerhaushalteCompanion _haushalt(int jahr) => SteuerhaushalteCompanion.insert(
      steuerjahr: Value(jahr),
      form: 'zusammen',
      kinder: 1,
      status1: 'Arbeitnehmer',
      status2: 'Rentner',
      kirchensteuer1: true,
      kirchensteuer2: false,
      herkunft: 'abgabe',
      festgehaltenAm: _tag(jahr + 1, 6, 14),
    );

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-schema22'));
  tearDown(() => ordner.deleteSync(recursive: true));

  File lege(File altstand) =>
      altstand.copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

  File altstand(int stand) => _altstaende.singleWhere((a) => a.$1 == stand).$2;

  List<File> kopien() => [
        for (final f in ordner.listSync().whereType<File>())
          if (f.uri.pathSegments.last.startsWith('finanzplanung-vor-update-')) f,
      ];

  group('eine neue Datenbank', () {
    test('hat die fünf Tabellen leer und die Einstellung haushaltsform leer', () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
      addTearDown(db.close);

      expect((await _roh(db, 'PRAGMA user_version')).single.values.single, AppDatenbank.schema);
      expect(await _tabellen(db), containsAll(_aufbauNeu.keys));
      await _erwarteLeer(db);
      expect(Einstellung.haushaltsform.vorgabe, '');
      expect(await db.einstellung(Einstellung.haushaltsform), '');
      expect(await db.einstellung(Einstellung.zusammenveranlagung), 'ja');
    });

    test('hat die neuen Tabellen und Spalten in fester Reihenfolge, ohne Fremdschlüssel',
        () async {
      expect([for (final aufbau in _aufbauNeu.values) aufbau.length], [26, 9, 8, 10, 9]);
      expect(_neueSpalten.values.fold(0, (n, spalten) => n + spalten.length), 11);
      final db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
      addTearDown(db.close);
      await _erwarteAufbau(db);
    });
  });

  test('die Umstellung von v21 hat denselben Aufbau wie eine neue Datenbank', () async {
    final db = AppDatenbank(NativeDatabase(lege(altstand(21))), uhr: _uhr);
    addTearDown(db.close);
    await _erwarteAufbau(db);
  });

  test('die Umstellung von v21 lässt jede vorhandene Zeile, wie sie ist, und nennt sich im '
      'Bericht', () async {
    final datei = lege(altstand(21));
    final vorher = <String, List<Map<String, Object?>>>{};
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      final tabellen = [
        for (final t in roh.select("SELECT name FROM sqlite_master WHERE type = 'table'"))
          t['name'],
      ];
      for (final neu in _aufbauNeu.keys) {
        expect(tabellen, isNot(contains(neu)));
      }
      for (final t in [..._neueSpalten.keys, 'erledigte_termine']) {
        vorher[t] = [
          for (final z in roh.select('SELECT * FROM $t ORDER BY rowid')) Map.of(z),
        ];
      }
    }), uhr: _uhr);
    addTearDown(db.close);

    await _erwarteLeer(db);
    for (final MapEntry(key: tabelle, value: alt) in vorher.entries) {
      expect(alt, isNotEmpty, reason: tabelle);
      final nachher = await _roh(db, 'SELECT * FROM $tabelle ORDER BY rowid');
      final leer = {for (final (spalte, _) in _neueSpalten[tabelle] ?? const []) spalte: null};
      // Spalten späterer Stände gehören nicht hierher.
      final erwartet = [for (final z in alt) {...z, ...leer}];
      expect(
        [
          for (final z in nachher) {for (final s in erwartet.first.keys) s: z[s]},
        ],
        erwartet,
        reason: tabelle,
      );
    }

    // Der Haken an der Steuererklärung bleibt, wo er ist; eine Zeile bei den
    // Erklärungen entsteht daraus nicht.
    expect(
      [
        for (final z in vorher['erledigte_termine']!)
          if (z['art'] == 'steuererklaerung') z['kennung'],
      ],
      ['2025'],
    );

    final umstellung = db.umstellung!;
    expect((umstellung.von, umstellung.nach), (21, AppDatenbank.schema));
    expect(_stand(datei), AppDatenbank.schema);
    final kopie = kopien().single;
    final name = kopie.uri.pathSegments.last;
    expect(
      name,
      matches(RegExp(r'^finanzplanung-vor-update-schema21-\d{4}-\d\d-\d\d\.sqlite$')),
    );
    expect(umstellung.kopie, name);
    expect(umstellung.ohneKopie, isNull);
    expect(_stand(kopie), 21);
    final inKopie = await db.mitAngehaengter(kopie.path, (schema) => _tabellen(db, schema));
    expect(inKopie, contains('steuerbelege'));
    expect(inKopie.intersection(_aufbauNeu.keys.toSet()), isEmpty);

    final ergebnis = await Umstellungspruefung(db).pruefe(umstellung, kopie: kopie.path);
    expect(ergebnis.verglichen, isTrue);
    expect(ergebnis.abweichungen, isEmpty);
    expect(ergebnis.inOrdnung, isTrue);
  });

  test('beim zweiten Öffnen gibt es keine Umstellung und keine zweite Kopie', () async {
    final datei = lege(altstand(21));
    final erste = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    await erste.customSelect('SELECT 1').get();
    expect(erste.umstellung, isNotNull);
    await erste.merkeUmstellungsbericht(null);
    await erste.close();
    expect(kopien(), hasLength(1));

    final zweite = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(zweite.close);
    await _erwarteLeer(zweite);
    expect(zweite.umstellung, isNull);
    expect(await zweite.umstellungsbericht(), isNull);
    expect(kopien(), hasLength(1));
  });

  test('ein gespeicherter Wert von haushaltsform bleibt beim Öffnen', () async {
    final datei = lege(altstand(21));
    final erste = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    expect(await erste.einstellung(Einstellung.haushaltsform), '');
    await erste.setzeEinstellung(Einstellung.haushaltsform, 'einzeln');
    await erste.close();

    final zweite = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(zweite.close);
    expect(await zweite.einstellung(Einstellung.haushaltsform), 'einzeln');
  });

  test('sind Tabellen und Spalten schon teilweise da, ergänzt die Umstellung den Rest', () async {
    final vorlage = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
    addTearDown(vorlage.close);
    final anweisungen = {
      for (final z in await _roh(vorlage, "SELECT name, sql FROM sqlite_master"))
        z['name']: z['sql'],
    };
    final db = AppDatenbank(NativeDatabase(lege(altstand(21)), setup: (roh) {
      roh.execute(anweisungen['steuererklaerungen']! as String);
      roh.execute(anweisungen['steuerpersonen']! as String);
      roh.execute("INSERT INTO steuerpersonen (steuerjahr, person, steuerklasse) "
          "VALUES (2026, 'Person 2', 'IV')");
      roh.execute('ALTER TABLE steuerbelege ADD COLUMN herkunft TEXT NULL');
      roh.execute('ALTER TABLE steuerbelege ADD COLUMN nebenkosten_nr INTEGER NULL');
      roh.execute('ALTER TABLE nebenkosteneckdaten ADD COLUMN abrechnung_nr INTEGER NULL');
    }), uhr: _uhr);
    addTearDown(db.close);

    await _erwarteAufbau(db);
    // Was schon da war, bleibt samt Inhalt.
    final person = await db.select(db.steuerpersonen).getSingle();
    expect((person.steuerjahr, person.person, person.steuerklasse), (2026, 'Person 2', 'IV'));
    expect(db.umstellung!.von, 21);
  });

  test('Abbruch nach dem Schritt: weder Tabellen noch Spalten, der nächste Start legt alles an',
      () async {
    final datei = lege(altstand(21));
    // Das Merken des Berichts läuft nach dem Schritt auf Stand 22 im selben Zug.
    final schluessel = Einstellung.umstellungsbericht.schluessel;
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      for (final (name, wann) in [('stoerung', 'INSERT'), ('stoerung_aenderung', 'UPDATE')]) {
        roh.execute(
          'CREATE TRIGGER $name BEFORE $wann ON einstellungen '
          "WHEN NEW.schluessel = '$schluessel' "
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
        );
      }
    }), uhr: _uhr);
    await expectLater(gestoert.customSelect('SELECT 1').get(), _fehlerMit('gestört'));
    await gestoert.close();
    expect(_stand(datei), 21);

    late List<Object?> tabellenVorher;
    final spaltenVorher = <String, List<Object?>>{};
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      tabellenVorher = [
        for (final t in roh.select("SELECT name FROM sqlite_master WHERE type = 'table'"))
          t['name'],
      ];
      for (final t in _neueSpalten.keys) {
        spaltenVorher[t] = [for (final s in roh.select('PRAGMA table_info("$t")')) s['name']];
      }
      roh.execute('DROP TRIGGER stoerung');
      roh.execute('DROP TRIGGER stoerung_aenderung');
    }), uhr: _uhr);
    addTearDown(db.close);
    await _erwarteLeer(db);

    for (final tabelle in _aufbauNeu.keys) {
      expect(tabellenVorher, isNot(contains(tabelle)));
    }
    for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
      for (final (spalte, _) in neu) {
        expect(spaltenVorher[tabelle], isNot(contains(spalte)), reason: '$tabelle.$spalte');
      }
    }
    await _erwarteAufbau(db);
    expect(_stand(datei), AppDatenbank.schema);
  });

  group('Schlüssel und Pflichtangaben', () {
    late AppDatenbank db;

    setUp(() => db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr));
    tearDown(() => db.close());

    Future<int> erklaerung(int jahr, String person) => db
        .into(db.steuererklaerungen)
        .insert(SteuererklaerungenCompanion.insert(steuerjahr: jahr, person: person));

    Future<int> person(int jahr, String person) => db
        .into(db.steuerpersonen)
        .insert(SteuerpersonenCompanion.insert(steuerjahr: jahr, person: person));

    test('je Steuerjahr und Person gibt es höchstens eine Erklärung', () async {
      await erklaerung(2026, 'Gemeinsam');
      await expectLater(erklaerung(2026, 'Gemeinsam'), _fehlerMit('UNIQUE constraint failed'));
      await erklaerung(2026, 'Person 1');
      await erklaerung(2026, 'Person 2');
      await erklaerung(2027, 'Gemeinsam');
      expect(await db.select(db.steuererklaerungen).get(), hasLength(4));
    });

    test('je Steuerjahr und Person gibt es höchstens eine Zeile mit Angaben', () async {
      await person(2026, 'Person 1');
      await expectLater(person(2026, 'Person 1'), _fehlerMit('UNIQUE constraint failed'));
      await person(2026, 'Person 2');
      await person(2027, 'Person 1');
      expect(await db.select(db.steuerpersonen).get(), hasLength(3));
    });

    test('je Steuerjahr gibt es höchstens eine Zeile des Haushalts', () async {
      await db.into(db.steuerhaushalte).insert(_haushalt(2026));
      await expectLater(
        db.into(db.steuerhaushalte).insert(_haushalt(2026)),
        _fehlerMit('UNIQUE constraint failed'),
      );
      await db.into(db.steuerhaushalte).insert(_haushalt(2027));
      expect(await db.select(db.steuerhaushalte).get(), hasLength(2));
    });

    // Das Steuerjahr fehlt in dieser Liste: Als einzige ganzzahlige
    // Schlüsselspalte vergibt SQLite es sonst selbst, statt zu scheitern.
    test('eine Zeile des Haushalts ohne eine der übrigen Angaben scheitert', () async {
      const werte = {
        'steuerjahr': '2026',
        'form': "'allein'",
        'kinder': '0',
        'status1': "'Arbeitnehmer'",
        'status2': "'Rentner'",
        'kirchensteuer1': '1',
        'kirchensteuer2': '0',
        'herkunft': "'bewusst'",
        'festgehalten_am': "'2026-11-30'",
      };
      Future<int> ohne(String? fehlt) {
        final da = {...werte}..remove(fehlt);
        return db.customInsert('INSERT INTO steuerhaushalte (${da.keys.join(', ')}) '
            'VALUES (${da.values.join(', ')})');
      }

      for (final spalte in werte.keys.where((s) => s != 'steuerjahr')) {
        await expectLater(
          ohne(spalte),
          _fehlerMit('NOT NULL constraint failed: steuerhaushalte.$spalte'),
          reason: spalte,
        );
      }
      await ohne(null);
      expect((await db.select(db.steuerhaushalte).getSingle()).form, 'allein');
    });

    test('zwei Vorauszahlungen derselben Person am selben Tag gehen', () async {
      for (final betrag in [250.0, 50.0]) {
        await db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
              steuerjahr: 2027,
              person: 'Person 1',
              faelligAm: _tag(2027, 3, 10),
              einkommensteuer: Value(betrag),
            ));
      }
      final zeilen = await db.select(db.steuervorauszahlungen).get();
      expect(
        [for (final v in zeilen) (v.einkommensteuer, v.soli, v.kirchensteuer, v.bezahltAm)],
        [(250.0, 0.0, 0.0, null), (50.0, 0.0, 0.0, null)],
      );
      expect(zeilen.fold(0.0, (summe, v) => summe + v.einkommensteuer), 300);
    });

    test('Datumsspalten stehen als Tag ohne Uhrzeit in der Datei', () async {
      await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
            steuerjahr: 2026,
            person: 'Gemeinsam',
            abgegebenAm: Value(_tag(2027, 6, 14)),
          ));
      expect(await _roh(db, 'SELECT abgegeben_am FROM steuererklaerungen'), [
        {'abgegeben_am': '2027-06-14'},
      ]);
    });
  });

  test('„nicht angegeben“ bleibt von 0 und von „nein“ unterscheidbar, auch nach dem Schließen',
      () async {
    final datei = File('${ordner.path}${Platform.pathSeparator}neu.sqlite');
    final erste = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    const faelle = [(2024, null, null), (2025, 0.0, false), (2026, 1860.0, true)];
    for (final (jahr, lohnersatz, ja) in faelle) {
      await erste.into(erste.steuerpersonen).insert(SteuerpersonenCompanion.insert(
            steuerjahr: jahr,
            person: 'Person 1',
            lohnersatz: Value(lohnersatz),
            mehrereArbeitgeber: Value(ja),
            freibetrag: Value(ja),
          ));
      await erste.into(erste.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
            steuerjahr: jahr,
            person: 'Person 1',
            beratung: Value(ja),
            schaetzungVorlaeufig: Value(ja),
          ));
    }
    await erste.close();

    final zweite = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(zweite.close);
    expect(
      [
        for (final p in await zweite.select(zweite.steuerpersonen).get())
          (p.steuerjahr, p.lohnersatz, p.mehrereArbeitgeber, p.freibetrag),
      ],
      [for (final (jahr, lohnersatz, ja) in faelle) (jahr, lohnersatz, ja, ja)],
    );
    expect(
      [
        for (final e in await zweite.select(zweite.steuererklaerungen).get())
          (e.steuerjahr, e.beratung, e.schaetzungVorlaeufig),
      ],
      [for (final (jahr, _, ja) in faelle) (jahr, ja, ja)],
    );
  });

  test('ein gelöschter einmaliger Posten leert den Verweis der Erklärung, sonst ändert sich '
      'nichts', () async {
    final datei = lege(File('test/fixtures/schema/finanzplanung-v22.sqlite'));
    const uebrige = ['steuerhaushalte', 'steuerpersonen', 'steuervorauszahlungen', 'bewilligungen'];
    final erste = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    final posten = await (erste.select(erste.abrechnungen)
          ..where((a) => a.name.equals('Steuernachzahlung 2026')))
        .getSingle();
    final vorher = await erste.select(erste.steuererklaerungen).get();
    expect([for (final e in vorher) if (e.abrechnungId == posten.id) e.steuerjahr], [2026]);
    final daneben = {
      for (final t in [...uebrige, 'erledigte_termine'])
        t: await _roh(erste, 'SELECT * FROM $t ORDER BY rowid'),
    };

    await AbrechnungenRepository(erste).loeschen(posten.id);
    await erste.close();

    final zweite = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(zweite.close);
    expect(
      await zweite.select(zweite.steuererklaerungen).get(),
      [for (final e in vorher) e.copyWith(abrechnungId: const Value(null))],
    );
    expect(zweite.umstellung, isNull);
    expect(
      [for (final a in await zweite.select(zweite.abrechnungen).get()) a.id],
      isNot(contains(posten.id)),
    );
    expect(await DatenpruefungRepository(zweite).pruefe(), isEmpty);
    for (final MapEntry(key: tabelle, value: zeilen) in daneben.entries) {
      expect(await _roh(zweite, 'SELECT * FROM $tabelle ORDER BY rowid'), zeilen, reason: tabelle);
    }
  });

  test('die Umstellungsprüfung nennt die neuen Tabellen beim Namen', () {
    expect(
      {for (final t in _aufbauNeu.keys) t: Umstellungspruefung.bezeichnungen[t]},
      {
        'steuererklaerungen': 'Steuererklärungen',
        'steuerhaushalte': 'Angaben des Haushalts je Steuerjahr',
        'steuerpersonen': 'Steuerangaben je Person',
        'steuervorauszahlungen': 'Vorauszahlungen ans Finanzamt',
        'bewilligungen': 'Bewilligungen',
      },
    );
  });

  test('es gibt Altstände vor Stand 22', () {
    expect(
      [for (final (stand, _) in _altstaende) stand],
      containsAll([14, 15, 16, 17, 18, 19, 20, 21]),
    );
  });

  for (final (stand, datei) in _altstaende) {
    test("Stand $stand nach der Umstellung: neue Tabellen und Spalten leer, haushaltsform ''",
        () async {
      final db = AppDatenbank(NativeDatabase(lege(datei)), uhr: _uhr);
      addTearDown(db.close);

      await _erwarteLeer(db);
      expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
    });
  }
}
