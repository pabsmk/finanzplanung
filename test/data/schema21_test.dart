import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/abrechnungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/umstellungspruefung.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _fehlerMit(String text) => throwsA(predicate((e) => '$e'.contains(text), text));

/// Die Spalten, die mit Stand 21 an vorhandene Tabellen kamen – als feste
/// Liste, damit eine vergessene Spalte auffällt, statt aus dem Aufbau der
/// Datei mitgelesen zu werden.
const _neueSpalten = <String, List<(String, String)>>{
  'termine': [('wiederholen_monate', 'INTEGER'), ('wiederholen_bis', 'TEXT'), ('notiz', 'TEXT')],
  'abrechnungen': [('bezahlt_am', 'TEXT'), ('ist_betrag', 'REAL')],
};

/// Name, Typ, NOT NULL und Vorgabe je Spalte der neuen Tabelle.
const _aufbauNeu = <String, List<(String, String, int, String?)>>{
  'erledigte_termine': [
    ('id', 'INTEGER', 1, null),
    ('art', 'TEXT', 1, null),
    ('kennung', 'TEXT', 1, "''"),
    ('anlass', 'TEXT', 1, "''"),
    ('erledigt_am', 'TEXT', 1, null),
    ('notiz', 'TEXT', 1, "''"),
    ('bezeichnung', 'TEXT', 1, null),
    ('bereich', 'TEXT', 1, null),
  ],
};

/// Die Altstände vor Stand 21 mit ihrem Stand.
final _altstaende = [
  for (final datei in Directory('test/fixtures/schema').listSync().whereType<File>())
    if (RegExp(r'finanzplanung-v(\d+)\.sqlite$').firstMatch(datei.path) case final m?)
      if (int.parse(m.group(1)!) < 21) (int.parse(m.group(1)!), datei),
]..sort((a, b) => a.$1.compareTo(b.$1));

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

Future<int> _anzahl(AppDatenbank db, String sql) async =>
    (await _roh(db, sql)).single['n']! as int;

/// Prüft, dass in [db] die neue Tabelle leer ist, keine neue Spalte einen Wert
/// hat und die neue Einstellung genau einmal leer dasteht.
Future<void> _erwarteLeer(AppDatenbank db) async {
  expect(await _roh(db, 'SELECT * FROM erledigte_termine'), isEmpty);
  for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
    for (final (spalte, _) in neu) {
      expect(
        await _anzahl(db, 'SELECT COUNT(*) AS n FROM $tabelle WHERE $spalte IS NOT NULL'),
        0,
        reason: '$tabelle.$spalte',
      );
    }
  }
  final schluessel = Einstellung.benachrichtigungJeGruppe.schluessel;
  expect(
    await _roh(db, "SELECT wert FROM einstellungen WHERE schluessel = '$schluessel'"),
    [
      {'wert': ''},
    ],
  );
}

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-schema21'));
  tearDown(() => ordner.deleteSync(recursive: true));

  File lege(File altstand) =>
      altstand.copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

  File altstand(int stand) => _altstaende.singleWhere((a) => a.$1 == stand).$2;

  test("eine neue Datenbank hat eine leere Tabelle erledigte_termine und die Einstellung "
      "benachrichtigung_je_gruppe mit ''", () async {
    final db = AppDatenbank(NativeDatabase.memory());
    addTearDown(db.close);

    expect(Einstellung.values, contains(Einstellung.benachrichtigungJeGruppe));
    expect(Einstellung.benachrichtigungJeGruppe.vorgabe, '');
    await _erwarteLeer(db);
    expect(await db.einstellung(Einstellung.benachrichtigungJeGruppe), '');
  });

  test('die Umstellung von v20 legt erledigte_termine leer an', () async {
    final datei = lege(altstand(20));
    late Map<String, int> zeilenVorher;
    late List<Object?> termineVorher, abrechnungenVorher;
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      final tabellen = roh.select("SELECT name FROM sqlite_master WHERE type = 'table'");
      expect([for (final t in tabellen) t['name']], isNot(contains('erledigte_termine')));
      zeilenVorher = {
        for (final t in ['termine', 'abrechnungen'])
          t: roh.select('SELECT COUNT(*) AS n FROM $t').single['n'] as int,
      };
      termineVorher = [
        for (final z in roh.select('SELECT id, datum, termin, bereich FROM termine ORDER BY id'))
          [z['id'], z['datum'], z['termin'], z['bereich']],
      ];
      abrechnungenVorher = [
        for (final z in roh.select('SELECT id, name, faellig_am, betrag, quelle, beruecksichtigen '
            'FROM abrechnungen ORDER BY id'))
          [z['id'], z['name'], z['faellig_am'], z['betrag'], z['quelle'], z['beruecksichtigen']],
      ];
    }));
    addTearDown(db.close);

    await _erwarteLeer(db);
    for (final MapEntry(key: t, value: n) in zeilenVorher.entries) {
      expect(await _anzahl(db, 'SELECT COUNT(*) AS n FROM $t'), n, reason: t);
    }
    expect(zeilenVorher.values, everyElement(greaterThan(0)));
    expect(
      [
        for (final z
            in await _roh(db, 'SELECT id, datum, termin, bereich FROM termine ORDER BY id'))
          [z['id'], z['datum'], z['termin'], z['bereich']],
      ],
      termineVorher,
    );
    expect(
      [
        for (final z in await _roh(
            db,
            'SELECT id, name, faellig_am, betrag, quelle, beruecksichtigen '
            'FROM abrechnungen ORDER BY id'))
          [z['id'], z['name'], z['faellig_am'], z['betrag'], z['quelle'], z['beruecksichtigen']],
      ],
      abrechnungenVorher,
    );

    final umstellung = db.umstellung!;
    expect((umstellung.von, umstellung.nach), (20, AppDatenbank.schema));
    expect(_stand(datei), AppDatenbank.schema);
    final kopien = [
      for (final f in ordner.listSync().whereType<File>())
        if (f.uri.pathSegments.last.startsWith('finanzplanung-vor-update-schema20-')) f,
    ];
    expect(kopien, hasLength(1));
    expect(_stand(kopien.single), 20);

    final ergebnis = await Umstellungspruefung(db).pruefe(umstellung, kopie: kopien.single.path);
    expect(ergebnis.verglichen, isTrue);
    expect(ergebnis.abweichungen, isEmpty);
    expect(ergebnis.inOrdnung, isTrue);
  });

  group('die neuen Spalten stehen beieinander, nullable, ohne Vorgabe, ohne Fremdschlüssel', () {
    Future<void> pruefe(AppDatenbank db) async {
      for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
        final spalten = await _roh(db, 'PRAGMA table_info("$tabelle")');
        // Dahinter dürfen Spalten späterer Stände kommen.
        final ab = spalten.indexWhere((s) => s['name'] == neu.first.$1);
        final eigene = spalten.sublist(ab, ab + neu.length);
        expect(
          [for (final s in eigene) (s['name'], s['type'])],
          neu,
          reason: tabelle,
        );
        for (final s in eigene) {
          expect((s['notnull'], s['dflt_value'], s['pk']), (0, null, 0),
              reason: '$tabelle.${s['name']}');
        }
        final verweise = await _roh(db, 'PRAGMA foreign_key_list("$tabelle")');
        final namen = {for (final (name, _) in neu) name};
        expect([for (final v in verweise) if (namen.contains(v['from'])) v['from']], isEmpty,
            reason: tabelle);
      }
    }

    test('in einer neuen Datenbank', () async {
      final db = AppDatenbank(NativeDatabase.memory());
      addTearDown(db.close);
      await pruefe(db);
    });

    test('nach der Umstellung von v20', () async {
      final db = AppDatenbank(NativeDatabase(lege(altstand(20))));
      addTearDown(db.close);
      await pruefe(db);
    });
  });

  group('neue Tabelle', () {
    late AppDatenbank db;

    setUp(() => db = AppDatenbank(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<int> haken({required String art, String? kennung, String? anlass}) =>
        db.customInsert(
          'INSERT INTO erledigte_termine (art, kennung, anlass, erledigt_am, bezeichnung, bereich) '
          "VALUES ('$art', '${kennung ?? ''}', '${anlass ?? ''}', '2026-12-03', 'Probe', 'Steuer')",
        );

    test('Spalten, NOT NULL und Vorgaben, ohne Fremdschlüssel', () async {
      for (final MapEntry(key: tabelle, value: aufbau) in _aufbauNeu.entries) {
        expect(
          [
            for (final s in await _roh(db, 'PRAGMA table_info("$tabelle")'))
              (s['name'], s['type'], s['notnull'], s['dflt_value']),
          ],
          aufbau,
          reason: tabelle,
        );
        expect(await _roh(db, 'PRAGMA foreign_key_list("$tabelle")'), isEmpty, reason: tabelle);
      }
    });

    test('die Tabelle ist über Art, Kennung und Anlass eindeutig', () async {
      final sql = (await _roh(db,
              "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'erledigte_termine'"))
          .single['sql']! as String;
      expect(sql.replaceAll('"', ''), contains('UNIQUE (art, kennung, anlass)'));
    });

    test('ein zweiter Haken mit derselben Art, Kennung und demselben Anlass scheitert', () async {
      await haken(art: 'eigener', kennung: '7', anlass: '2026-03-01');
      await expectLater(
        haken(art: 'eigener', kennung: '7', anlass: '2026-03-01'),
        _fehlerMit('UNIQUE constraint failed'),
      );
      // Ein anderer Anlass und eine andere Kennung gehen.
      await haken(art: 'eigener', kennung: '7', anlass: '2027-03-01');
      await haken(art: 'eigener', kennung: '8', anlass: '2026-03-01');
      expect(await db.select(db.erledigteTermine).get(), hasLength(3));
    });

    test("Kennung und Anlass ohne Angabe sind '' und nicht NULL", () async {
      await db.customInsert(
        'INSERT INTO erledigte_termine (art, erledigt_am, bezeichnung, bereich) '
        "VALUES ('steuererklaerung', '2026-07-20', 'Steuererklärung 2025', 'Steuer')",
      );
      expect(
        await _roh(db, 'SELECT kennung, anlass, notiz FROM erledigte_termine'),
        [
          {'kennung': '', 'anlass': '', 'notiz': ''},
        ],
      );
      // Zwei leere Schlüssel sind gleich – mit NULL wären sie es nicht.
      await expectLater(haken(art: 'steuererklaerung'), _fehlerMit('UNIQUE constraint failed'));
    });
  });

  test('Abbruch nach dem Schritt: weder Tabelle noch Spalten, der nächste Start legt alles an',
      () async {
    final datei = lege(altstand(20));
    // Das Merken des Berichts läuft nach dem Schritt auf Stand 21 im selben Zug.
    final schluessel = Einstellung.umstellungsbericht.schluessel;
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      roh.execute(
        'CREATE TRIGGER stoerung BEFORE INSERT ON einstellungen '
        "WHEN NEW.schluessel = '$schluessel' "
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      );
      roh.execute(
        'CREATE TRIGGER stoerung_aenderung BEFORE UPDATE ON einstellungen '
        "WHEN NEW.schluessel = '$schluessel' "
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      );
    }));
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), 20);

    late List<Object?> tabellenVorher, termineSpaltenVorher, abrechnungenSpaltenVorher;
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      tabellenVorher = [
        for (final t in roh.select("SELECT name FROM sqlite_master WHERE type = 'table'"))
          t['name'],
      ];
      termineSpaltenVorher = [
        for (final s in roh.select('PRAGMA table_info("termine")')) s['name'],
      ];
      abrechnungenSpaltenVorher = [
        for (final s in roh.select('PRAGMA table_info("abrechnungen")')) s['name'],
      ];
      roh.execute('DROP TRIGGER stoerung');
      roh.execute('DROP TRIGGER stoerung_aenderung');
    }));
    addTearDown(db.close);
    await _erwarteLeer(db);

    expect(tabellenVorher, isNot(contains('erledigte_termine')));
    for (final (spalte, _) in _neueSpalten['termine']!) {
      expect(termineSpaltenVorher, isNot(contains(spalte)), reason: spalte);
    }
    for (final (spalte, _) in _neueSpalten['abrechnungen']!) {
      expect(abrechnungenSpaltenVorher, isNot(contains(spalte)), reason: spalte);
    }
    final spalten = [for (final s in await _roh(db, 'PRAGMA table_info("termine")')) s['name']];
    expect(spalten, containsAll(['wiederholen_monate', 'wiederholen_bis', 'notiz']));
    expect(_stand(datei), AppDatenbank.schema);
  });

  test('die Umstellungsprüfung nennt die erledigten Termine und die einmaligen Posten beim '
      'Namen', () {
    expect(Umstellungspruefung.bezeichnungen['erledigte_termine'], 'Erledigte Termine');
    expect(Umstellungspruefung.bezeichnungen['abrechnungen'], 'Einmalige Posten');
  });

  test('Ändern eines einmaligen Postens lässt Zahltag und tatsächlichen Betrag stehen',
      () async {
    final db = AppDatenbank(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = AbrechnungenRepository(db);
    await repo.speichern(AbrechnungenCompanion.insert(
      name: 'Nebenkosten',
      betrag: -250,
      faelligAm: Value(DateTime.utc(2026, 11, 15)),
      bezahltAm: Value(DateTime.utc(2026, 11, 20)),
      istBetrag: const Value(-238.9),
    ));
    final id = (await repo.beobachteAbrechnungen().first).single.id;

    await repo.speichern(
      const AbrechnungenCompanion(name: Value('Nebenkosten Haus'), betrag: Value(-260)),
      id: id,
    );

    final a = (await repo.beobachteAbrechnungen().first).single;
    expect((a.name, a.betrag, a.bezahltAm, a.istBetrag),
        ('Nebenkosten Haus', -260.0, DateTime.utc(2026, 11, 20), -238.9));
  });

  test('es gibt Altstände vor Stand 21', () {
    expect(
      [for (final (stand, _) in _altstaende) stand],
      containsAll([14, 15, 16, 17, 18, 19, 20]),
    );
  });

  for (final (stand, datei) in _altstaende) {
    test("Stand $stand nach der Umstellung: neue Spalten leer, erledigte_termine leer, "
        "benachrichtigung_je_gruppe ''", () async {
      final db = AppDatenbank(NativeDatabase(lege(datei)));
      addTearDown(db.close);

      await _erwarteLeer(db);
      expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
    });
  }
}
