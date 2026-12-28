import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/umstellungspruefung.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _fehlerMit(String text) => throwsA(predicate((e) => '$e'.contains(text), text));

/// Die Spalten, die mit Stand 20 an vorhandene Tabellen kamen – als feste
/// Liste, damit eine vergessene Spalte auffällt, statt aus dem Aufbau der
/// Datei mitgelesen zu werden.
const _neueSpalten = <String, List<(String, String)>>{
  'ausgaben': [('zielkonto_id', 'INTEGER')],
  'vertraege': [('zielkonto_id', 'INTEGER')],
  'zahlungen': [('konto_id', 'INTEGER'), ('zufluss', 'INTEGER')],
  'buchungen': [
    ('konto_id', 'INTEGER'),
    ('gegenkonto_id', 'INTEGER'),
    ('vorher_typ', 'TEXT'),
    ('vorher_kategorie', 'TEXT'),
  ],
  'vermoegenspositionen': [('konto_id', 'INTEGER')],
  'jahre': [('kontostand_quelle', 'TEXT')],
  'stichworte': [
    ('gegenkonto_id', 'INTEGER'),
    ('nur_text', 'INTEGER'),
    ('kein_uebertrag', 'INTEGER'),
  ],
  'importzeilen': [
    ('konto_id', 'INTEGER'),
    ('gegenkonto_manuell', 'INTEGER'),
    ('importlauf_id', 'INTEGER'),
  ],
};

const _neueTabellen = ['konten', 'kontoabgleiche', 'importlaeufe', 'importverlauf'];

/// Name, Typ, NOT NULL und Vorgabe je Spalte der neuen Tabellen.
const _aufbauNeu = <String, List<(String, String, int, String?)>>{
  'konten': [
    ('id', 'INTEGER', 1, null),
    ('name', 'TEXT', 1, null),
    ('art', 'TEXT', 1, null),
    ('inhaber', 'TEXT', 1, "'Gemeinsam'"),
    ('anfangsstand', 'REAL', 0, null),
    ('anfangsstand_am', 'TEXT', 0, null),
    ('hauptkonto', 'INTEGER', 1, '0'),
    ('bestand', 'INTEGER', 1, '0'),
    ('geschlossen_am', 'TEXT', 0, null),
    ('position', 'INTEGER', 1, '0'),
    ('kennung', 'TEXT', 1, "''"),
    ('notiz', 'TEXT', 1, "''"),
  ],
  'kontoabgleiche': [
    ('id', 'INTEGER', 1, null),
    ('konto_id', 'INTEGER', 1, null),
    ('datum', 'TEXT', 1, null),
    ('kontostand', 'REAL', 1, null),
    ('notiz', 'TEXT', 1, "''"),
  ],
  'importlaeufe': [
    ('id', 'INTEGER', 1, null),
    ('konto_id', 'INTEGER', 1, null),
    ('dateiname', 'TEXT', 1, "''"),
    ('eingelesen_am', 'TEXT', 1, null),
    ('von', 'TEXT', 1, null),
    ('bis', 'TEXT', 1, null),
    ('gelesen', 'INTEGER', 1, '0'),
    ('neu', 'INTEGER', 1, '0'),
    ('uebersprungen', 'INTEGER', 1, '0'),
    ('vorgemerkt', 'INTEGER', 1, '0'),
    ('vor_anfang', 'INTEGER', 1, '0'),
    ('nach_schluss', 'INTEGER', 1, '0'),
    ('bekannt', 'INTEGER', 1, '0'),
    ('bankstand', 'REAL', 0, null),
    ('bankstand_am', 'TEXT', 0, null),
    ('importformat', 'TEXT', 1, "''"),
  ],
  'importverlauf': [
    ('id', 'INTEGER', 1, null),
    ('konto_id', 'INTEGER', 1, null),
    ('importlauf_id', 'INTEGER', 0, null),
    ('buchungstag', 'TEXT', 1, null),
    ('verwendungszweck', 'TEXT', 1, null),
    ('betrag', 'REAL', 1, null),
    ('status', 'TEXT', 1, null),
    ('buchung_id', 'INTEGER', 0, null),
    ('zahlung_id', 'INTEGER', 0, null),
    ('verarbeitet_am', 'TEXT', 1, null),
  ],
};

/// Die Altstände vor Stand 20 mit ihrem Stand.
final _altstaende = [
  for (final datei in Directory('test/fixtures/schema').listSync().whereType<File>())
    if (RegExp(r'finanzplanung-v(\d+)\.sqlite$').firstMatch(datei.path) case final m?)
      if (int.parse(m.group(1)!) < 20) (int.parse(m.group(1)!), datei),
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

Kontokern _kern(Map<String, Object?> z) => (
      id: z['id']! as int,
      bestand: z['bestand'] == 1,
      hauptkonto: z['hauptkonto'] == 1,
      geschlossenAm: z['geschlossen_am'] == null ? null : DateTime.parse('${z['geschlossen_am']}'),
      position: z['position']! as int,
    );

/// Prüft eine Zeile in konten auf das Konto, das Umstellung und neue
/// Datenbank anlegen.
void _erwarteBestandskonto(Map<String, Object?> z, {int? id}) {
  expect(
    {...z}..remove('id'),
    {
      'name': 'Girokonto',
      'art': 'Girokonto',
      'inhaber': 'Gemeinsam',
      'anfangsstand': null,
      'anfangsstand_am': null,
      'hauptkonto': 1,
      'bestand': 1,
      'geschlossen_am': null,
      'position': 1,
      'kennung': '',
      'notiz': '',
    },
  );
  if (id != null) expect(z['id'], id);
}

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-schema20'));
  tearDown(() => ordner.deleteSync(recursive: true));

  File lege(File altstand) =>
      altstand.copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

  File altstand(int stand) => _altstaende.singleWhere((a) => a.$1 == stand).$2;

  test('eine neue Datenbank hat genau ein Konto: Girokonto, Bestands- und Hauptkonto, id 1',
      () async {
    final db = AppDatenbank(NativeDatabase.memory());
    addTearDown(db.close);

    final konten = await _roh(db, 'SELECT * FROM konten');
    expect(konten, hasLength(1));
    expect(konten.single.keys, hasLength(12));
    _erwarteBestandskonto(konten.single, id: 1);
    for (final t in _neueTabellen.skip(1)) {
      expect(await _roh(db, 'SELECT * FROM $t'), isEmpty, reason: t);
    }
  });

  test('die Umstellung von v19 legt die vier Tabellen leer bis auf das Konto an', () async {
    final datei = lege(altstand(19));
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      final tabellen = roh.select("SELECT name FROM sqlite_master WHERE type = 'table'");
      expect([for (final t in tabellen) t['name']], isNot(contains('konten')));
    }));
    addTearDown(db.close);

    final konten = await _roh(db, 'SELECT * FROM konten');
    expect(db.umstellung, isNotNull);
    expect(konten, hasLength(1));
    _erwarteBestandskonto(konten.single, id: 1);
    for (final t in _neueTabellen.skip(1)) {
      expect(await _roh(db, 'SELECT * FROM $t'), isEmpty, reason: t);
    }
    expect(_stand(datei), AppDatenbank.schema);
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

    test('nach der Umstellung von v19', () async {
      final db = AppDatenbank(NativeDatabase(lege(altstand(19))));
      addTearDown(db.close);
      await pruefe(db);
    });
  });

  test('nach DELETE FROM konten legt die Abhilfe ein Konto mit einer id ungleich 1 an, und '
      'kontoVon ordnet ihm die alten Zeilen zu', () async {
    final db = AppDatenbank(NativeDatabase.memory());
    addTearDown(db.close);
    final buchung = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, 3, 2),
          beschreibung: 'Wochenmarkt',
          kategorie: 'Lebensmittel',
          typ: 'Ausgabe',
          betrag: 23.5,
        ));
    await db.customStatement('DELETE FROM konten');

    await db.bestandskontoAnlegen();

    final konten = await _roh(db, 'SELECT * FROM konten');
    expect(konten, hasLength(1));
    _erwarteBestandskonto(konten.single);
    final neueId = konten.single['id']! as int;
    expect(neueId, isNot(1));
    final bestand = bestandskontoId([for (final k in konten) _kern(k)]);
    expect(bestand, neueId);
    final zeile =
        await (db.select(db.buchungen)..where((b) => b.id.equals(buchung))).getSingle();
    expect(zeile.kontoId, isNull);
    expect(kontoVon(zeile.kontoId, bestand!), neueId);
  });

  group('neue Tabellen', () {
    late AppDatenbank db;

    setUp(() => db = AppDatenbank(NativeDatabase.memory()));
    tearDown(() => db.close());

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

    test('der Status im Importverlauf hat keine feste Werteliste', () async {
      await db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
            kontoId: 1,
            buchungstag: DateTime.utc(2026, 7, 31),
            verwendungszweck: 'Zinsgutschrift',
            betrag: 1.25,
            status: 'etwas anderes',
            verarbeitetAm: DateTime.utc(2026, 8, 2),
          ));
      expect(await db.select(db.importverlauf).get(), hasLength(1));
    });

    test('ein zweiter Abgleich desselben Kontos am selben Tag scheitert', () async {
      Future<int> abgleich(int konto, DateTime datum, double stand) =>
          db.into(db.kontoabgleiche).insert(
              KontoabgleicheCompanion.insert(kontoId: konto, datum: datum, kontostand: stand));
      await abgleich(1, DateTime.utc(2026, 7, 31), 1200);
      await expectLater(
        abgleich(1, DateTime.utc(2026, 7, 31), 1300),
        _fehlerMit('UNIQUE constraint failed'),
      );
      // Ein anderer Tag und ein anderes Konto am selben Tag gehen.
      await abgleich(1, DateTime.utc(2026, 8, 31), 1300);
      await abgleich(2, DateTime.utc(2026, 7, 31), -40);
      expect(await db.select(db.kontoabgleiche).get(), hasLength(3));
    });

    test('ein doppelter Kontoname scheitert, der Vergleich achtet auf Groß- und Kleinschreibung',
        () async {
      await expectLater(
        db.into(db.konten).insert(KontenCompanion.insert(name: 'Girokonto', art: 'Kreditkarte')),
        _fehlerMit('UNIQUE constraint failed'),
      );
      await db.into(db.konten).insert(KontenCompanion.insert(name: 'girokonto', art: 'Girokonto'));
      expect(await db.select(db.konten).get(), hasLength(2));
    });
  });

  group('bestandskontoAnlegen tut nichts, wenn es ein Konto gibt', () {
    late AppDatenbank db;

    setUp(() => db = AppDatenbank(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('neben dem Konto aus der Umstellung', () async {
      final vorher = await _roh(db, 'SELECT * FROM konten');
      await db.bestandskontoAnlegen();
      expect(await _roh(db, 'SELECT * FROM konten'), vorher);
    });

    test('auch wenn das einzige Konto kein Bestandskonto ist', () async {
      await db.customStatement('DELETE FROM konten');
      await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld',
            art: kontoartTagesgeld,
            hauptkonto: const Value(true),
          ));
      final vorher = await _roh(db, 'SELECT * FROM konten');

      await db.bestandskontoAnlegen();

      final nachher = await _roh(db, 'SELECT * FROM konten');
      expect(nachher, vorher);
      expect(nachher.single['bestand'], 0);
    });
  });

  test('ein leeres konten bleibt beim Öffnen leer', () async {
    final datei = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
    final erste = AppDatenbank(NativeDatabase(datei));
    expect(await _roh(erste, 'SELECT id FROM konten'), hasLength(1));
    await erste.customStatement('DELETE FROM konten');
    await erste.close();
    expect(_stand(datei), AppDatenbank.schema);

    final db = AppDatenbank(NativeDatabase(datei));
    addTearDown(db.close);
    expect(await _roh(db, 'SELECT id FROM konten'), isEmpty);
    expect(db.umstellung, isNull);
  });

  test('Abbruch nach dem Bestandskonto: weder Tabelle noch Zeile, der nächste Start legt '
      'beides an', () async {
    final datei = lege(altstand(19));
    // Das Merken des Berichts läuft nach dem Schritt auf Stand 20 im selben Zug.
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      roh.execute(
        'CREATE TRIGGER stoerung BEFORE INSERT ON einstellungen '
        "WHEN NEW.schluessel = '${Einstellung.umstellungsbericht.schluessel}' "
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      );
    }));
    await expectLater(gestoert.customSelect('SELECT 1').get(), throwsA(anything));
    await gestoert.close();
    expect(_stand(datei), 19);

    late List<Object?> tabellenVorher;
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      tabellenVorher = [
        for (final t in roh.select("SELECT name FROM sqlite_master WHERE type = 'table'"))
          t['name'],
      ];
      roh.execute('DROP TRIGGER stoerung');
    }));
    addTearDown(db.close);
    final konten = await _roh(db, 'SELECT * FROM konten');

    for (final t in _neueTabellen) {
      expect(tabellenVorher, isNot(contains(t)), reason: t);
    }
    expect(konten, hasLength(1));
    _erwarteBestandskonto(konten.single, id: 1);
    expect(_stand(datei), AppDatenbank.schema);
  });

  test('die Umstellungsprüfung nennt die Einlesevorgänge beim Namen', () {
    expect(Umstellungspruefung.bezeichnungen['importlaeufe'], 'Einlesevorgänge des Kontoimports');
    expect(Umstellungspruefung.bezeichnungen['konten'], 'Konten');
    expect(Umstellungspruefung.bezeichnungen['kontoabgleiche'], 'Kontoabgleiche');
    expect(Umstellungspruefung.bezeichnungen['importverlauf'], 'Importverlauf des Kontoimports');
  });

  test('es gibt Altstände vor Stand 20', () {
    expect([for (final (stand, _) in _altstaende) stand], containsAll([14, 15, 16, 17, 18, 19]));
  });

  for (final (stand, datei) in _altstaende) {
    test('Stand $stand nach der Umstellung: genau ein offenes Bestands- und Hauptkonto, alle '
        'neuen Spalten leer, die übrigen neuen Tabellen leer', () async {
      final db = AppDatenbank(NativeDatabase(lege(datei)));
      addTearDown(db.close);

      final konten = await _roh(db, 'SELECT * FROM konten');
      expect(konten, hasLength(1));
      _erwarteBestandskonto(konten.single);
      final kerne = [for (final k in konten) _kern(k)];
      expect(bestandskontoId(kerne), konten.single['id']);
      expect(hauptkontoId(kerne), konten.single['id']);

      for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
        final gesamt = (await _roh(db, 'SELECT COUNT(*) AS n FROM $tabelle')).single['n'];
        for (final (spalte, _) in neu) {
          final gefuellt =
              await _roh(db, 'SELECT COUNT(*) AS n FROM $tabelle WHERE $spalte IS NOT NULL');
          expect(gefuellt.single['n'], 0, reason: '$tabelle.$spalte ($gesamt Zeilen)');
        }
      }
      for (final t in _neueTabellen.skip(1)) {
        expect(await _roh(db, 'SELECT * FROM $t'), isEmpty, reason: t);
      }
      expect(_stand(File((await db.dateipfad())!)), AppDatenbank.schema);
    });
  }
}
