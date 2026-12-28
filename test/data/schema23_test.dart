import 'dart:io';

import 'package:drift/drift.dart'
    show
        GeneratedColumn,
        GeneratedColumnWithTypeConverter,
        Insertable,
        TableInfo,
        Value,
        Variable,
        driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/umstellungspruefung.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/mappe_daten.dart';
import 'erste_wohnung.dart';

Matcher _fehlerMit(String text) => throwsA(predicate((e) => '$e'.contains(text), text));

/// Die Spalten, die mit Stand 23 an vorhandene Tabellen kamen – als feste
/// Liste, damit eine vergessene oder vertauschte Spalte auffällt, statt aus dem
/// Aufbau der Datei mitgelesen zu werden.
const _neueSpalten = <String, List<(String, String)>>{
  'nebenkosteneckdaten': [
    ('objekt_id', 'INTEGER'),
    ('art', 'TEXT'),
    ('berichtigt_id', 'INTEGER'),
    ('abrechnung_vom', 'TEXT'),
    ('zahlungsziel', 'TEXT'),
    ('beglichen_am', 'TEXT'),
    ('beschluss_am', 'TEXT'),
    ('faellig_laut_beschluss', 'TEXT'),
    ('vorauszahlung_summe', 'REAL'),
    ('vorauszahlung_angerechnet', 'REAL'),
    ('vorauszahlung_ruecklage', 'REAL'),
    ('ergebnis_laut_abrechnung', 'REAL'),
    ('quote', 'REAL'),
    ('mit_quote', 'INTEGER'),
    ('mea_eigen', 'REAL'),
    ('mea_gesamt', 'REAL'),
    ('nutzung_von', 'TEXT'),
    ('nutzung_bis', 'TEXT'),
    ('zeitanteil_art', 'TEXT'),
    ('paragraf35a_getragen_haushaltsnah', 'REAL'),
    ('paragraf35a_getragen_handwerker', 'REAL'),
    ('einwendung_am', 'TEXT'),
    ('einwendung_notiz', 'TEXT'),
    ('erledigt_am', 'TEXT'),
    ('erledigt_notiz', 'TEXT'),
    ('einsicht_verlangt_am', 'TEXT'),
    ('einsicht_genommen_am', 'TEXT'),
    ('verbrauchsanteil_heizung', 'REAL'),
    ('verbrauchsanteil_warmwasser', 'REAL'),
    ('verbrauch_geschaetzt', 'INTEGER'),
    ('kuerzung_nicht_nach_verbrauch', 'INTEGER'),
    ('kuerzung_nicht_fernablesbar', 'INTEGER'),
    ('kuerzung_ohne_information', 'INTEGER'),
    ('co2_menge_kg', 'REAL'),
    ('co2_kosten', 'REAL'),
    ('co2_anteil_genannt', 'INTEGER'),
    ('co2_stufe_genannt', 'INTEGER'),
    ('co2_grundlagen_genannt', 'INTEGER'),
  ],
  'nebenkostenpositionen': [
    ('eckdaten_id', 'INTEGER'),
    ('katalog', 'TEXT'),
    ('eigener_wert', 'REAL'),
    ('gesamtwert', 'REAL'),
    ('mass_einheit', 'TEXT'),
    ('anteil_laut_abrechnung', 'REAL'),
    ('teil', 'TEXT'),
    ('zeitanteil', 'TEXT'),
    ('heizkosten', 'INTEGER'),
  ],
  'zaehler': [
    ('objekt_id', 'INTEGER'),
    ('abgeschlossen_am', 'TEXT'),
    ('ableseintervall_tage', 'INTEGER'),
    ('mit_quote', 'INTEGER'),
    ('verbrauchsprofil', 'TEXT'),
    ('anteil_gleichmaessig', 'REAL'),
    ('vertrag_id', 'INTEGER'),
    ('ausgabe_id', 'INTEGER'),
    ('vertragsart', 'TEXT'),
    ('co2_weitere_geraete', 'INTEGER'),
    ('co2_gewerblich', 'INTEGER'),
    ('einnahme_id', 'INTEGER'),
    ('richtung', 'TEXT'),
    ('anzahl_zaehlwerke', 'INTEGER'),
    ('zaehlwerk_name', 'TEXT'),
    ('zaehlwerk2_name', 'TEXT'),
    ('zaehlwerk3_name', 'TEXT'),
    ('stand_bei_beginn2', 'REAL'),
    ('stand_bei_beginn3', 'REAL'),
    ('hauptzaehler_id', 'INTEGER'),
    ('unterzaehler_art', 'TEXT'),
    ('eichjahr', 'INTEGER'),
    ('eichung_bis', 'TEXT'),
  ],
  'zaehlerstaende': [
    ('ablesart', 'TEXT'),
    ('stand2', 'REAL'),
    ('neuer_stand2', 'REAL'),
    ('stand3', 'REAL'),
    ('neuer_stand3', 'REAL'),
  ],
  'preisstaende': [
    ('abschlaege_jahr', 'INTEGER'),
    ('mitgeteilt_am', 'TEXT'),
  ],
  'preisbestandteile': [
    ('zaehlwerk', 'INTEGER'),
    ('ohne_abzugszaehler', 'INTEGER'),
  ],
  'lieferungen': [
    ('rechnung_am', 'TEXT'),
    ('co2_menge_kg', 'REAL'),
    ('co2_kosten', 'REAL'),
  ],
  'zaehlerabrechnungen': [
    ('quote', 'REAL'),
    ('rechnung_am', 'TEXT'),
    ('erhalten_am', 'TEXT'),
    ('zahlungsziel', 'TEXT'),
    ('guthaben_verwendung', 'TEXT'),
    ('co2_menge_kg', 'REAL'),
    ('co2_kosten', 'REAL'),
    ('anfangsstand2', 'REAL'),
    ('endstand2', 'REAL'),
    ('anfangsstand3', 'REAL'),
    ('endstand3', 'REAL'),
  ],
  'abrechnungen': [
    ('herkunft', 'TEXT'),
    ('herkunft_kennung', 'TEXT'),
    ('herkunft_betrag', 'REAL'),
    ('herkunft_faellig_am', 'TEXT'),
  ],
  'rentenangaben': [
    ('gesetzliche_einnahme_id', 'INTEGER'),
    ('betriebs_einnahme_id', 'INTEGER'),
    ('private_einnahme_id', 'INTEGER'),
  ],
  'ausgaben': [('objekt_id', 'INTEGER')],
  'vertraege': [('objekt_id', 'INTEGER')],
};

/// Die Spalten davon und von den Wohnungen, in denen ein Tag steht.
const _datumsspalten = <String, List<String>>{
  'nebenkosteneckdaten': [
    'abrechnung_vom',
    'zahlungsziel',
    'beglichen_am',
    'beschluss_am',
    'faellig_laut_beschluss',
    'nutzung_von',
    'nutzung_bis',
    'einwendung_am',
    'erledigt_am',
    'einsicht_verlangt_am',
    'einsicht_genommen_am',
  ],
  'zaehler': ['abgeschlossen_am', 'eichung_bis'],
  'preisstaende': ['mitgeteilt_am'],
  'lieferungen': ['rechnung_am'],
  'zaehlerabrechnungen': ['rechnung_am', 'erhalten_am', 'zahlungsziel'],
  'abrechnungen': ['herkunft_faellig_am'],
  'objekte': ['eingezogen_am', 'beendet_am'],
};

/// Name, Typ, NOT NULL, Vorgabe und Platz im Schlüssel je Spalte der Tabelle
/// der Wohnungen.
const _aufbauObjekte = <(String, String, int, String?, int)>[
  ('id', 'INTEGER', 1, null, 1),
  ('name', 'TEXT', 1, null, 0),
  ('wohnform', 'TEXT', 1, "'Miete'", 0),
  ('wohnflaeche', 'REAL', 0, null, 0),
  ('personen', 'INTEGER', 0, null, 0),
  ('quote', 'REAL', 0, null, 0),
  ('mea_eigen', 'REAL', 0, null, 0),
  ('mea_gesamt', 'REAL', 0, null, 0),
  ('selbst_bewohnt', 'INTEGER', 0, null, 0),
  ('hauptwohnung', 'INTEGER', 1, '0', 0),
  ('nebenkosten_pauschale', 'INTEGER', 0, null, 0),
  ('eingezogen_am', 'TEXT', 0, null, 0),
  ('beendet_am', 'TEXT', 0, null, 0),
  ('position', 'INTEGER', 1, '0', 0),
  ('zahlung_vertrag_id', 'INTEGER', 0, null, 0),
  ('zahlung_ausgabe_id', 'INTEGER', 0, null, 0),
];

/// Die neuen Einstellungen mit ihrer Vorgabe.
const _neueEinstellungen = {
  'nebenkosten_hoechste_nr': '0',
  'zaehler_objekt': '',
  'heizung_monatsanteile': '',
  'vorschlaege_ausgeblendet': '',
};

/// Einstellungen, die das Öffnen selbst schreibt.
const _schreibtDasOeffnen = {'umstellungsbericht', 'parameter_lieferung'};

/// Spalten des Zählers, die vor Stand 15 den Preis trugen; danach steht er im
/// Preisstand.
const _alteZaehlerpreise = {'anbieter', 'arbeitspreis', 'grundpreis_monat', 'abschlag_monat'};

/// Die Altstände vor Stand 23 mit ihrem Stand.
final _altstaende = [
  for (final datei in Directory('test/fixtures/schema').listSync().whereType<File>())
    if (RegExp(r'finanzplanung-v(\d+)\.sqlite$').firstMatch(datei.path) case final m?)
      if (int.parse(m.group(1)!) < 23) (int.parse(m.group(1)!), datei),
]..sort((a, b) => a.$1.compareTo(b.$1));

typedef _Zeilen = List<Map<String, Object?>>;

DateTime _uhr() => DateTime(2027, 3, 15, 10);

Future<_Zeilen> _roh(AppDatenbank db, String sql) async =>
    [for (final z in await db.customSelect(sql).get()) z.data];

Future<List<String>> _tabellen(AppDatenbank db) async => [
      for (final z in await _roh(
          db,
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"))
        z['name']! as String,
    ];

/// Aufbau aller Tabellen, Spalte für Spalte in ihrer Reihenfolge.
Future<Map<String, _Zeilen>> _aufbau(AppDatenbank db) async => {
      for (final t in (await _tabellen(db))..sort()) t: await _roh(db, 'PRAGMA table_info("$t")'),
    };

/// Der ganze Inhalt einer Datei, wie ihn der Rückruf beim Öffnen sieht – also
/// vor der Umstellung.
Map<String, _Zeilen> _inhaltVorher(dynamic roh) => {
      for (final t in roh.select("SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%'"))
        t['name'] as String: [
          for (final z in roh.select('SELECT * FROM "${t['name']}" ORDER BY rowid'))
            <String, Object?>{...z as Map<String, dynamic>},
        ],
    };

/// Prüft Aufbau und Reihenfolge der neuen Tabelle und der neuen Spalten.
Future<void> _erwarteAufbau(AppDatenbank db) async {
  expect(
    [
      for (final s in await _roh(db, 'PRAGMA table_info("objekte")'))
        (s['name'], s['type'], s['notnull'], s['dflt_value'], s['pk']),
    ],
    _aufbauObjekte,
  );
  expect(await _roh(db, 'PRAGMA foreign_key_list("objekte")'), isEmpty);
  for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
    final spalten = await _roh(db, 'PRAGMA table_info("$tabelle")');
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

/// Prüft nach der Umstellung, dass jede Zeile aus [vorher] noch da ist, mit
/// denselben Werten, und dass von den neuen Spalten nur die Zuordnungen gefüllt
/// sind: mit der Nummer der einzigen Wohnung und mit der Abrechnung 1.
Future<void> _erwarteNurZugeordnet(AppDatenbank db, Map<String, _Zeilen> vorher) async {
  final wohnung = await ersteWohnung(db);
  for (final MapEntry(key: tabelle, value: alt) in vorher.entries) {
    final nachher = await _roh(db, 'SELECT * FROM "$tabelle" ORDER BY rowid');
    if (tabelle == 'einstellungen' || tabelle == 'parameterwerte') {
      expect(nachher.length, greaterThanOrEqualTo(alt.length), reason: tabelle);
    } else {
      expect(nachher, hasLength(alt.length), reason: tabelle);
    }
    for (final (i, zeile) in alt.indexed) {
      if (_schreibtDasOeffnen.contains(zeile['schluessel'])) continue;
      final weg = {
        for (final s in zeile.keys)
          if (!nachher[i].containsKey(s)) s,
      };
      expect(weg, tabelle == 'zaehler' && weg.isNotEmpty ? _alteZaehlerpreise : isEmpty,
          reason: tabelle);
      expect(
        {for (final s in zeile.keys) if (!weg.contains(s)) s: nachher[i][s]},
        {for (final s in zeile.keys) if (!weg.contains(s)) s: zeile[s]},
        reason: '$tabelle, Zeile ${i + 1}',
      );
    }
    final zuordnung = zugeordneteSpalten[tabelle];
    for (final zeile in nachher) {
      expect(
        {for (final (s, _) in _neueSpalten[tabelle] ?? const <(String, String)>[]) s: zeile[s]},
        {
          for (final (s, _) in _neueSpalten[tabelle] ?? const <(String, String)>[])
            s: s != zuordnung ? null : (tabelle == 'nebenkostenpositionen' ? 1 : wohnung),
        },
        reason: tabelle,
      );
    }
  }
}

/// Die erste Wohnung mit dem, was die Umstellung aus den Eckdaten übernimmt;
/// alles Übrige muss leer sein.
Map<String, Object?> _wohnung({
  String name = 'Wohnung',
  String wohnform = 'Miete',
  double? flaeche,
  int? personen,
}) =>
    {
      for (final (spalte, _, _, _, _) in _aufbauObjekte) spalte: null,
      'id': 1,
      'name': name,
      'wohnform': wohnform,
      'wohnflaeche': flaeche,
      'personen': personen,
      'hauptwohnung': 1,
      'position': 1,
    };

void main() {
  // Mehrere Tests öffnen dieselbe Datei nacheinander mit einer neuen Datenbank.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory ordner;

  setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-schema23'));
  tearDown(() => ordner.deleteSync(recursive: true));

  File altstand(int stand) => _altstaende.singleWhere((a) => a.$1 == stand).$2;

  File lege(int stand) => altstand(stand)
      .copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');

  List<File> kopien() => [
        for (final f in ordner.listSync().whereType<File>())
          if (f.uri.pathSegments.last.startsWith('finanzplanung-vor-update-')) f,
      ];

  /// Öffnet eine Kopie des Altstands [stand], in der vorher [anweisungen]
  /// gelaufen sind; dazu der Inhalt vor der Umstellung.
  Future<(AppDatenbank, Map<String, _Zeilen>)> stelleUm(
    int stand, [
    List<String> anweisungen = const [],
  ]) async {
    late Map<String, _Zeilen> vorher;
    final db = AppDatenbank(NativeDatabase(lege(stand), setup: (roh) {
      anweisungen.forEach(roh.execute);
      vorher = _inhaltVorher(roh);
    }), uhr: _uhr);
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    expect((db.umstellung!.von, db.umstellung!.nach), (stand, 23));
    return (db, vorher);
  }

  test('Stand 14 kommt mit jedem Zähler auf den heutigen Stand', () async {
    final (db, vorher) = await stelleUm(14);
    final alt = vorher['zaehler']!;
    expect([for (final z in alt) z['name']], ['Strom Haushalt', 'Kaltwasser', 'Gas Heizung']);

    final zaehler = await _roh(db, 'SELECT * FROM zaehler ORDER BY id');
    expect([for (final z in zaehler) z['id']], [for (final z in alt) z['id']]);
    final wohnung = await ersteWohnung(db);
    for (final z in zaehler) {
      expect(
        {for (final (s, _) in _neueSpalten['zaehler']!) s: z[s]},
        {
          for (final (s, _) in _neueSpalten['zaehler']!) s: null,
          'objekt_id': wohnung,
        },
        reason: '${z['name']}',
      );
    }
    // Die Preise stehen wie vorher da, jetzt im Preisstand.
    expect(
      [
        for (final z in await _roh(
            db,
            'SELECT p.zaehler_id, p.anbieter, p.abschlag_monat, '
            "(SELECT betrag FROM preisbestandteile WHERE preisstand_id = p.id AND art = 'einheit') "
            'AS arbeitspreis, '
            "(SELECT betrag FROM preisbestandteile WHERE preisstand_id = p.id AND art = 'monat') "
            'AS grundpreis FROM preisstaende p ORDER BY p.zaehler_id'))
          (z['zaehler_id'], z['anbieter'], z['abschlag_monat'], z['arbeitspreis'], z['grundpreis']),
      ],
      [
        for (final z in alt)
          (z['id'], z['anbieter'], z['abschlag_monat'], z['arbeitspreis'], z['grundpreis_monat']),
      ],
    );
  });

  test('der Neubau der Zählertabelle nennt jede Spalte, die die alte nicht hat', () async {
    late Set<Object?> alt;
    final db = AppDatenbank(NativeDatabase(lege(14), setup: (roh) {
      alt = {for (final s in roh.select('PRAGMA table_info(zaehler)')) s['name']};
    }), uhr: _uhr);
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    final neu = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
    addTearDown(neu.close);

    final heute = {for (final s in await _roh(neu, 'PRAGMA table_info(zaehler)')) s['name']};
    expect(
      {for (final s in neu.neueZaehlerspaltenBeimNeubau) s.name},
      heute.difference(alt),
    );
    expect(
      [for (final s in neu.zaehlerspaltenAusStand23) s.name],
      [for (final (name, _) in _neueSpalten['zaehler']!) name],
    );
  });

  group('eine neue Datenbank', () {
    test('hat Stand 23, genau eine Wohnung und weder Abrechnung noch Kostenart', () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
      addTearDown(db.close);

      expect(AppDatenbank.schema, 23);
      expect((await _roh(db, 'PRAGMA user_version')).single.values.single, 23);
      expect(await _roh(db, 'SELECT * FROM objekte'), [_wohnung()]);
      expect(await _roh(db, 'SELECT * FROM nebenkosteneckdaten'), isEmpty);
      expect(await _roh(db, 'SELECT * FROM nebenkostenpositionen'), isEmpty);
      final einstellungen = {
        for (final z in await _roh(db, 'SELECT * FROM einstellungen')) z['schluessel']: z['wert'],
      };
      for (final MapEntry(key: schluessel, value: vorgabe) in _neueEinstellungen.entries) {
        expect(einstellungen[schluessel], vorgabe, reason: schluessel);
      }
    });

    test('hat die neuen Spalten in fester Reihenfolge, ohne Pflicht, Vorgabe und Fremdschlüssel',
        () async {
      expect(_neueSpalten.map((t, s) => MapEntry(t, s.length)), {
        'nebenkosteneckdaten': 38,
        'nebenkostenpositionen': 9,
        'zaehler': 23,
        'zaehlerstaende': 5,
        'preisstaende': 2,
        'preisbestandteile': 2,
        'lieferungen': 3,
        'zaehlerabrechnungen': 11,
        'abrechnungen': 4,
        'rentenangaben': 3,
        'ausgaben': 1,
        'vertraege': 1,
      });
      expect(_neueSpalten.values.fold(0, (n, spalten) => n + spalten.length), 102);
      expect(_aufbauObjekte, hasLength(16));
      final db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
      addTearDown(db.close);
      await _erwarteAufbau(db);
    });

    test('bekommt keine zweite Wohnung, wenn schon eine da ist', () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
      addTearDown(db.close);
      await db.ersteWohnungAnlegen();
      expect(await _roh(db, 'SELECT * FROM objekte'), [_wohnung()]);
    });
  });

  test('es gibt jeden Altstand vor Stand 23', () {
    expect(
      [for (final (stand, _) in _altstaende) stand],
      [14, 15, 16, 17, 18, 19, 20, 21, 22],
    );
  });

  for (final (stand, _) in _altstaende) {
    test('Stand $stand: jede Zeile bleibt, wie sie ist; neu ist nur die Zuordnung zur ersten '
        'Wohnung und zur Abrechnung 1', () async {
      final (db, vorher) = await stelleUm(stand);

      for (final tabelle in [..._neueSpalten.keys.where(vorher.containsKey)]) {
        // Preisstände, Lieferungen und Jahresabrechnungen kennt Stand 14 nicht.
        expect(vorher[tabelle], isNotEmpty, reason: tabelle);
      }
      expect(vorher.keys, isNot(contains('objekte')));
      await _erwarteNurZugeordnet(db, vorher);
      expect(await _roh(db, 'SELECT * FROM objekte'), [_wohnung(flaeche: 85, personen: 3)]);

      final neu = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
      addTearDown(neu.close);
      await _erwarteAufbau(db);
      final aufbau = await _aufbau(db);
      expect(aufbau, await _aufbau(neu));
      if (stand == 22) {
        // Dazugekommen ist genau, was die festen Listen nennen, nicht mehr.
        expect(aufbau.keys.toSet().difference(vorher.keys.toSet()), {'objekte'});
        for (final MapEntry(key: tabelle, value: zeilen) in vorher.entries) {
          if (zeilen.isEmpty) continue;
          expect(
            [
              for (final s in aufbau[tabelle]!)
                if (!zeilen.first.containsKey(s['name'])) s['name'],
            ],
            [for (final (name, _) in _neueSpalten[tabelle] ?? const <(String, String)>[]) name],
            reason: tabelle,
          );
        }
      }

      expect(AppDatenbank.standImKopf((await db.dateipfad())!), 23);
      final kopie = kopien().single;
      expect(db.umstellung!.kopie, kopie.uri.pathSegments.last);
      expect(AppDatenbank.standImKopf(kopie.path), stand);
      final ergebnis =
          await Umstellungspruefung(db).pruefe(db.umstellung!, kopie: kopie.path);
      expect(ergebnis.verglichen, isTrue);
      expect(ergebnis.abweichungen, isEmpty);
      expect(ergebnis.inOrdnung, isTrue);
    });
  }

  for (final (fall, anweisung) in [
    ('ohne Wohnung', 'DELETE FROM objekte'),
    ('mit zwei Wohnungen', "INSERT INTO objekte (name) VALUES ('Ferienhaus')"),
  ]) {
    test('$fall lassen sich die Beispieldaten nicht laden', () async {
      final db = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
      addTearDown(db.close);
      await db.customStatement(anweisung);
      await expectLater(ladeMappe(db), throwsStateError);
      for (final tabelle in zugeordneteSpalten.keys) {
        expect(await _roh(db, 'SELECT * FROM $tabelle'), isEmpty, reason: tabelle);
      }
    });
  }

  group('die erste Wohnung aus Stand 22', () {
    test('ohne Eckdaten, aber mit Kostenarten: Es entsteht keine Abrechnung', () async {
      final (db, vorher) = await stelleUm(22, ['DELETE FROM nebenkosteneckdaten']);
      expect(await _roh(db, 'SELECT * FROM objekte'), [_wohnung()]);
      expect(await _roh(db, 'SELECT * FROM nebenkosteneckdaten'), isEmpty);
      expect(
        [for (final p in await _roh(db, 'SELECT * FROM nebenkostenpositionen')) p['eckdaten_id']],
        List.filled(16, 1),
      );
      await _erwarteNurZugeordnet(db, vorher);
    });

    test('ohne Eckdaten und ohne Kostenarten entsteht nur die Wohnung', () async {
      final (db, vorher) = await stelleUm(
        22,
        ['DELETE FROM nebenkosteneckdaten', 'DELETE FROM nebenkostenpositionen'],
      );
      expect(await _roh(db, 'SELECT * FROM objekte'), [_wohnung()]);
      expect(await _roh(db, 'SELECT * FROM nebenkosteneckdaten'), isEmpty);
      expect(await _roh(db, 'SELECT * FROM nebenkostenpositionen'), isEmpty);
      await _erwarteNurZugeordnet(db, vorher);
    });

    for (final (fall, anweisung, wohnung) in [
      (
        'Miete mit eigenen Zahlen',
        "UPDATE nebenkosteneckdaten SET wohnflaeche = 78.5, personen = 2",
        _wohnung(flaeche: 78.5, personen: 2),
      ),
      (
        'Eigenheim ohne Fläche',
        "UPDATE nebenkosteneckdaten SET wohnform = 'Eigenheim', wohnflaeche = 0",
        _wohnung(name: 'Haus', wohnform: 'Eigenheim', personen: 3),
      ),
      (
        'Wohnfläche 0',
        'UPDATE nebenkosteneckdaten SET wohnflaeche = 0',
        _wohnung(personen: 3),
      ),
      (
        'unbekannte Wohnform',
        "UPDATE nebenkosteneckdaten SET wohnform = 'Hausboot'",
        _wohnung(wohnform: 'Hausboot', flaeche: 85, personen: 3),
      ),
      (
        'ohne Zeitraum',
        'UPDATE nebenkosteneckdaten SET von = NULL, bis = NULL',
        _wohnung(flaeche: 85, personen: 3),
      ),
    ]) {
      test(fall, () async {
        final (db, vorher) = await stelleUm(22, [anweisung]);
        expect(await _roh(db, 'SELECT * FROM objekte'), [wohnung]);
        await _erwarteNurZugeordnet(db, vorher);
      });
    }

    test('dritte Abrechnung mit Belegen aus allen dreien: Nummer und Belege bleiben', () async {
      final (db, vorher) = await stelleUm(22, [
        'UPDATE nebenkosteneckdaten SET abrechnung_nr = 3',
        "DELETE FROM steuerbelege WHERE herkunft = 'nebenkosten'",
        for (final nr in [1, 2, 3])
          'INSERT INTO steuerbelege (datum, beschreibung, steuerkategorie, betrag, herkunft, '
              "nebenkosten_nr) VALUES ('2026-0$nr-15', 'Beleg $nr', 'Handwerker', $nr, "
              "'nebenkosten', $nr)",
      ]);
      expect((await db.select(db.nebenkosteneckdaten).getSingle()).abrechnungNr, 3);
      expect(
        [
          for (final b in await db.select(db.steuerbelege).get())
            if (b.herkunft == 'nebenkosten') b.nebenkostenNr,
        ],
        [1, 2, 3],
      );
      await _erwarteNurZugeordnet(db, vorher);
    });

    test('ein Haken an der Einwendungsfrist bleibt', () async {
      final (db, vorher) = await stelleUm(22, [
        'INSERT INTO erledigte_termine (art, kennung, anlass, erledigt_am, bezeichnung, bereich) '
            "VALUES ('einwendungsfrist', '', '2027-10-15', '2026-11-25', "
            "'Einwendungsfrist Nebenkostenabrechnung', 'Nebenkosten')",
      ]);
      final haken = (await db.select(db.erledigteTermine).get()).last;
      expect(
        (haken.art, haken.kennung, haken.anlass, haken.erledigtAm),
        ('einwendungsfrist', '', '2027-10-15', DateTime.utc(2026, 11, 25)),
      );
      await _erwarteNurZugeordnet(db, vorher);
    });

    test('auch ein Vorrat gehört danach zur Wohnung', () async {
      final (db, _) = await stelleUm(22);
      final wohnung = await ersteWohnung(db);
      final vorraete = [
        for (final z in await db.select(db.zaehler).get())
          if (z.istVorrat) z,
      ];
      expect(vorraete, isNotEmpty);
      expect({for (final z in vorraete) z.objektId}, {wohnung});
    });
  });

  test('ein zweiter Durchlauf legt keine Wohnung an und ändert keine Zuordnung, ergänzt aber '
      'eine fehlende', () async {
    final (erste, _) = await stelleUm(22);
    await erste.customStatement("INSERT INTO objekte (id, name) VALUES (2, 'Ferienhaus')");
    await erste.customStatement("INSERT INTO zaehler (name, medium, objekt_id) "
        "VALUES ('Strom Ferienhaus', 'Strom', 2), ('Ohne Wohnung', 'Strom', NULL)");
    await erste.customStatement(
        'INSERT INTO nebenkosteneckdaten (id, objekt_id) VALUES (2, 2), (3, NULL)');
    await erste.customStatement('INSERT INTO nebenkostenpositionen '
        "(kostenart, schluessel, eckdaten_id) VALUES ('Dach', 'Einheiten', 2), "
        "('Ohne Abrechnung', 'Einheiten', NULL)");
    Future<Map<String, _Zeilen>> inhalt(AppDatenbank db) async => {
          for (final t in await _tabellen(db))
            t: [
              for (final z in await _roh(db, 'SELECT * FROM "$t" ORDER BY rowid'))
                if (z['schluessel'] != 'umstellungsbericht') {...z},
            ],
        };
    final vorher = await inhalt(erste);
    await erste.customStatement('PRAGMA user_version = 22');
    await erste.close();

    final zweite = AppDatenbank(
      NativeDatabase(File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite')),
      uhr: _uhr,
    );
    addTearDown(zweite.close);
    final nachher = await inhalt(zweite);
    expect((zweite.umstellung!.von, zweite.umstellung!.nach), (22, 23));

    expect(nachher['objekte'], hasLength(2));
    vorher['zaehler']!.singleWhere((z) => z['name'] == 'Ohne Wohnung')['objekt_id'] = 1;
    vorher['nebenkosteneckdaten']!.singleWhere((z) => z['id'] == 3)['objekt_id'] = 1;
    vorher['nebenkostenpositionen']!
        .singleWhere((z) => z['kostenart'] == 'Ohne Abrechnung')['eckdaten_id'] = 1;
    expect(nachher.keys, vorher.keys);
    for (final t in vorher.keys) {
      expect(nachher[t], vorher[t], reason: t);
    }
  });

  test('sind Tabelle und Spalten schon teilweise da, ergänzt die Umstellung den Rest; eine '
      'vorhandene Wohnung bleibt die einzige', () async {
    final vorlage = AppDatenbank(NativeDatabase.memory(), uhr: _uhr);
    addTearDown(vorlage.close);
    final anlegen = (await _roh(vorlage, "SELECT sql FROM sqlite_master WHERE name = 'objekte'"))
        .single['sql']! as String;
    final (db, _) = await stelleUm(22, [
      anlegen,
      'INSERT INTO objekte (id, name, wohnform, personen) '
          "VALUES (7, 'Wohnung Lindenstraße', 'Miete', 4)",
      'ALTER TABLE zaehler ADD COLUMN objekt_id INTEGER NULL',
      'ALTER TABLE zaehler ADD COLUMN abgeschlossen_am TEXT NULL',
      "UPDATE zaehler SET abgeschlossen_am = '2026-11-30' WHERE id = 1",
      'ALTER TABLE nebenkosteneckdaten ADD COLUMN objekt_id INTEGER NULL',
      'ALTER TABLE nebenkostenpositionen ADD COLUMN eckdaten_id INTEGER NULL',
      'ALTER TABLE zaehlerstaende ADD COLUMN ablesart TEXT NULL',
    ]);

    await _erwarteAufbau(db);
    final wohnung = await db.select(db.objekte).getSingle();
    expect((wohnung.id, wohnung.name, wohnung.personen, wohnung.hauptwohnung),
        (7, 'Wohnung Lindenstraße', 4, false));
    final zaehler = await db.select(db.zaehler).get();
    expect({for (final z in zaehler) z.objektId}, {7});
    expect(
      [for (final z in zaehler) if (z.abgeschlossenAm != null) (z.id, z.abgeschlossenAm)],
      [(1, DateTime.utc(2026, 11, 30))],
    );
    expect((await db.select(db.nebenkosteneckdaten).getSingle()).objektId, 7);
    expect(
      {for (final p in await db.select(db.nebenkostenpositionen).get()) p.eckdatenId},
      {1},
    );
  });

  test('Abbruch nach dem Schritt: weder Tabelle noch Spalten, der nächste Start legt alles und '
      'genau eine Wohnung an', () async {
    final datei = lege(22);
    // Das Merken des Berichts läuft nach dem Schritt im selben Zug.
    final gestoert = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      for (final (name, wann) in [('stoerung', 'INSERT'), ('stoerung_aenderung', 'UPDATE')]) {
        roh.execute(
          'CREATE TRIGGER $name BEFORE $wann ON einstellungen '
          "WHEN NEW.schluessel = 'umstellungsbericht' "
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
        );
      }
    }), uhr: _uhr);
    await expectLater(gestoert.customSelect('SELECT 1').get(), _fehlerMit('gestört'));
    await gestoert.close();
    expect(AppDatenbank.standImKopf(datei.path), 22);

    late Map<String, _Zeilen> dazwischen;
    final spalten = <String, Set<Object?>>{};
    final db = AppDatenbank(NativeDatabase(datei, setup: (roh) {
      dazwischen = _inhaltVorher(roh);
      for (final t in _neueSpalten.keys) {
        spalten[t] = {for (final s in roh.select('PRAGMA table_info("$t")')) s['name']};
      }
      roh.execute('DROP TRIGGER stoerung');
      roh.execute('DROP TRIGGER stoerung_aenderung');
    }), uhr: _uhr);
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();

    expect(dazwischen.keys, isNot(contains('objekte')));
    for (final MapEntry(key: tabelle, value: neu) in _neueSpalten.entries) {
      expect(spalten[tabelle]!.intersection({for (final (s, _) in neu) s}), isEmpty,
          reason: tabelle);
    }
    await _erwarteAufbau(db);
    await _erwarteNurZugeordnet(db, dazwischen);
    expect(await _roh(db, 'SELECT * FROM objekte'), [_wohnung(flaeche: 85, personen: 3)]);
    expect(AppDatenbank.standImKopf(datei.path), 23);
    // Jeder der beiden Starts hat vorher eine Kopie angelegt.
    expect(kopien(), hasLength(2));
  });

  test('beim zweiten Öffnen gibt es weder Umstellung noch zweite Kopie, und ohne Wohnung '
      'entsteht keine', () async {
    final (erste, _) = await stelleUm(22);
    final datei = File((await erste.dateipfad())!);
    await erste.merkeUmstellungsbericht(null);
    await erste.close();

    final zweite = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    expect(await _roh(zweite, 'SELECT * FROM objekte'), hasLength(1));
    expect(zweite.umstellung, isNull);
    expect(await zweite.umstellungsbericht(), isNull);
    expect(kopien(), hasLength(1));
    await zweite.customStatement('DELETE FROM objekte');
    await zweite.close();

    final dritte = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
    addTearDown(dritte.close);
    expect(await _roh(dritte, 'SELECT * FROM objekte'), isEmpty);
    expect(dritte.umstellung, isNull);
  });

  /// Die Tabellen mit neuen Spalten, dazu die der Wohnungen: je Tabelle die
  /// Spalten, die leer sein dürfen.
  List<(TableInfo, List<GeneratedColumn>)> leerErlaubt(AppDatenbank db) {
    TableInfo tabelle(String name) =>
        db.allTables.singleWhere((t) => t.actualTableName == name);
    return [
      for (final MapEntry(key: name, value: spalten) in _neueSpalten.entries)
        (
          tabelle(name),
          [for (final (s, _) in spalten) tabelle(name).columnsByName[s]!],
        ),
      (
        db.objekte,
        [
          for (final (s, _, pflicht, _, _) in _aufbauObjekte)
            if (pflicht == 0) db.objekte.columnsByName[s]!,
        ],
      ),
    ];
  }

  /// Schreibt [werte] in jede Zeile von [tabelle].
  Future<void> setze(AppDatenbank db, String tabelle, Map<String, Object?> werte) =>
      db.customUpdate(
        'UPDATE $tabelle SET ${[for (final s in werte.keys) '$s = ?'].join(', ')}',
        variables: [for (final w in werte.values) Variable(w)],
      );

  test('leer ist etwas anderes als 0 und als nein – auch nach Schließen und Öffnen', () async {
    final (erste, _) = await stelleUm(22);
    final datei = File((await erste.dateipfad())!);
    await erste.close();

    /// Schreibt in jede Zahl- und jede Ja/Nein-Spalte, was [wert] ihr gibt, und
    /// liest nach dem erneuten Öffnen über die Klasse der Tabelle.
    Future<int> rundreise(
      String fall,
      Object? Function(GeneratedColumn spalte, int platz) wert,
    ) async {
      final db = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
      final erwartet = <String, Map<String, Object?>>{};
      try {
        for (final (tabelle, spalten) in leerErlaubt(db)) {
          final werte = {
            for (final (i, s) in spalten.indexed)
              if (s is! GeneratedColumn<String>) s.name: wert(s, i + 1),
          };
          erwartet[tabelle.actualTableName] = werte;
          await setze(db, tabelle.actualTableName, werte);
        }
      } finally {
        await db.close();
      }
      final wieder = AppDatenbank(NativeDatabase(datei), uhr: _uhr);
      try {
        for (final (tabelle, _) in leerErlaubt(wieder)) {
          final werte = erwartet[tabelle.actualTableName]!;
          final zeilen = await wieder.select(tabelle).get();
          expect(zeilen, isNotEmpty, reason: tabelle.actualTableName);
          for (final zeile in zeilen) {
            final spalten = (zeile as Insertable).toColumns(false);
            expect(
              {for (final s in werte.keys) s: (spalten[s]! as Variable).value},
              werte,
              reason: '$fall: ${tabelle.actualTableName}',
            );
            // Auch über die Klasse geschrieben bleibt die Zeile, wie sie ist.
            await wieder.update(tabelle).replace(zeile);
          }
          expect(await wieder.select(tabelle).get(), zeilen, reason: tabelle.actualTableName);
        }
      } finally {
        await wieder.close();
      }
      return erwartet.values.fold<int>(0, (n, w) => n + w.length);
    }

    Object? leer(GeneratedColumn _, int _) => null;
    Object? nichts(GeneratedColumn s, int _) =>
        s is GeneratedColumn<bool> ? false : (s is GeneratedColumn<int> ? 0 : 0.0);
    Object? gefuellt(GeneratedColumn s, int platz) =>
        s is GeneratedColumn<bool> ? true : (s is GeneratedColumn<int> ? platz : platz + 0.5);
    // Alle Spalten außer Texten und Tagen.
    final zahlen = _neueSpalten.values.expand((s) => s).where((s) => s.$2 != 'TEXT').length +
        _aufbauObjekte.where((s) => s.$2 != 'TEXT' && s.$3 == 0).length;
    expect(await rundreise('gefüllt', gefuellt), zahlen);
    expect(await rundreise('0 und nein', nichts), zahlen);
    expect(await rundreise('leer', leer), zahlen);
  });

  test('Datumsspalten stehen als Tag ohne Uhrzeit in der Datei', () async {
    final (db, _) = await stelleUm(22);
    var anzahl = 0;
    for (final (tabelle, spalten) in leerErlaubt(db)) {
      final name = tabelle.actualTableName;
      final tage = {
        for (final s in spalten)
          if (s is GeneratedColumnWithTypeConverter<Object?, Object>) s.name: s,
      };
      expect(tage.keys, _datumsspalten[name] ?? isEmpty, reason: name);
      if (tage.isEmpty) continue;
      anzahl += tage.length;
      await setze(db, name, {
        for (final (i, s) in tage.values.indexed)
          s.name: s.converter.toSql(DateTime(2027, 1, i + 1, 23, 45)),
      });
      final erwartet = {
        for (final (i, s) in tage.keys.indexed) s: '2027-01-${'${i + 1}'.padLeft(2, '0')}',
      };
      for (final zeile in await _roh(db, 'SELECT * FROM $name')) {
        expect({for (final s in tage.keys) s: zeile[s]}, erwartet, reason: name);
      }
      // Über die Klasse kommt derselbe Tag zurück.
      for (final zeile in await db.select(tabelle).get()) {
        final gelesen = (zeile as Insertable).toColumns(false);
        expect({for (final s in tage.keys) s: (gelesen[s]! as Variable).value}, erwartet,
            reason: name);
      }
    }
    expect(anzahl, 21);

    await db.into(db.objekte).insert(ObjekteCompanion.insert(
          name: 'Frühere Wohnung',
          eingezogenAm: Value(DateTime.utc(2015, 3, 1)),
          beendetAm: Value(DateTime.utc(2020, 2, 29)),
        ));
    expect(
      await _roh(db, "SELECT eingezogen_am, beendet_am, wohnform, hauptwohnung, position "
          "FROM objekte WHERE name = 'Frühere Wohnung'"),
      [
        {
          'eingezogen_am': '2015-03-01',
          'beendet_am': '2020-02-29',
          'wohnform': 'Miete',
          'hauptwohnung': 0,
          'position': 0,
        },
      ],
    );
  });

  test('ein Befund nennt Wohnungen und Abrechnungen beim Namen', () async {
    expect(Umstellungspruefung.bezeichnungen['objekte'], 'Wohnungen und Häuser');
    expect(
      Umstellungspruefung.bezeichnungen['nebenkosteneckdaten'],
      'Abrechnungen der Nebenkosten',
    );
    final (db, _) = await stelleUm(22);
    await db.customStatement('DELETE FROM nebenkosteneckdaten');
    final ergebnis =
        await Umstellungspruefung(db).pruefe(db.umstellung!, kopie: kopien().single.path);
    expect(ergebnis.abweichungen, ['Abrechnungen der Nebenkosten: 0 Einträge statt 1']);
  });
}
